#include <rtc/rtc.h>

#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef struct Peer Peer;
typedef struct {
    Peer *peer;
    int id;
    unsigned index;
} Channel;

struct Peer {
    int id;
    unsigned index;
    Peer *other;
    Channel channels[2];
};

static atomic_bool failed;
static atomic_bool stopping;
static atomic_uint opened;
static atomic_uint received;
static const char *const labels[] = {"unordered", "reliable"};

static bool check(int result, const char *operation) {
    if (result >= 0)
        return true;
    fprintf(stderr, "%s failed: %d\n", operation, result);
    atomic_store(&failed, true);
    return false;
}

static void fail(const char *reason) {
    fprintf(stderr, "%s\n", reason);
    atomic_store(&failed, true);
}

static void deadline_expired(int signal_number) {
    (void)signal_number;
    static const char message[] = "FAIL: smoke test exceeded 45 seconds\n";
    (void)write(STDERR_FILENO, message, sizeof(message) - 1);
    _Exit(EXIT_FAILURE);
}

static double monotonic_seconds(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) {
        perror("clock_gettime");
        exit(EXIT_FAILURE);
    }
    return (double)now.tv_sec + (double)now.tv_nsec / 1e9;
}

static bool wait_for(atomic_uint *mask, double deadline, const char *phase) {
    while (!atomic_load(&failed)) {
        if (atomic_load(mask) == 0x0f)
            return true;
        if (monotonic_seconds() >= deadline) {
            fprintf(stderr, "Timed out waiting for %s (mask 0x%x)\n", phase, atomic_load(mask));
            atomic_store(&failed, true);
            break;
        }
        const struct timespec pause = {.tv_sec = 0, .tv_nsec = 10000000};
        nanosleep(&pause, NULL);
    }
    return false;
}

// Includes embedded NUL and non-UTF-8 bytes, plus sender and stream identifiers.
static void payload(unsigned sender, unsigned stream, unsigned char bytes[12]) {
    const unsigned char prefix[10] = {0x00, 0x43, 0x2b, 0x80, 0xff, 1, 2, 3, 0x10, 0x20};
    memcpy(bytes, prefix, sizeof(prefix));
    bytes[10] = (unsigned char)sender;
    bytes[11] = (unsigned char)stream;
}

static void RTC_API on_description(int id, const char *sdp, const char *type, void *ptr) {
    (void)id;
    Peer *peer = ptr;
    if (atomic_load(&stopping))
        return;
    printf("Signal %c -> %c: %s\n", 'A' + peer->index, 'A' + peer->other->index, type);
    if (!check(rtcSetRemoteDescription(peer->other->id, sdp, type), "set remote description"))
        return;
    if (strcmp(type, "offer") == 0)
        check(rtcSetLocalDescription(peer->other->id, "answer"), "create answer");
    else if (strcmp(type, "answer") != 0)
        fail("Unexpected SDP type");
}

static void RTC_API on_candidate(int id, const char *candidate, const char *mid, void *ptr) {
    (void)id;
    Peer *peer = ptr;
    if (atomic_load(&stopping))
        return;
    if (!strstr(candidate, " typ host")) {
        fail("Expected only host candidates");
        return;
    }
    check(rtcAddRemoteCandidate(peer->other->id, candidate, mid), "add remote candidate");
}

static void RTC_API on_state(int id, rtcState state, void *ptr) {
    (void)id;
    (void)ptr;
    if (!atomic_load(&stopping) &&
        (state == RTC_FAILED || state == RTC_CLOSED || state == RTC_DISCONNECTED))
        fail("Peer connection failed or closed before the test completed");
}

static void RTC_API on_open(int id, void *ptr) {
    Channel *channel = ptr;
    if (id != channel->id || !rtcIsOpen(id)) {
        fail("Open callback reported an invalid channel");
        return;
    }
    atomic_fetch_or(&opened, 1u << (channel->peer->index * 2 + channel->index));
}

static void RTC_API on_error(int id, const char *error, void *ptr) {
    (void)id;
    (void)ptr;
    if (!atomic_load(&stopping))
        fail(error);
}

static void RTC_API on_message(int id, const char *message, int size, void *ptr) {
    Channel *channel = ptr;
    unsigned char expected[12];
    payload(channel->peer->other->index, channel->index, expected);
    // A negative size denotes text in this API; require an exact binary payload.
    if (id != channel->id || size != (int)sizeof(expected) ||
        memcmp(message, expected, sizeof(expected)) != 0) {
        fail("Received an incorrect binary payload");
        return;
    }
    unsigned bit = 1u << (channel->peer->index * 2 + channel->index);
    if (atomic_fetch_or(&received, bit) & bit)
        fail("Received a duplicate message");
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGALRM, deadline_expired);
    alarm(45); // Also bounds setup and teardown if the library ever deadlocks.
    rtcInitLogger(RTC_LOG_WARNING, NULL);
    printf("libdatachannel %s; no ICE servers; host candidates only\n", RTC_VERSION);

    Peer peers[2] = {0};
    for (unsigned p = 0; p < 2; ++p) {
        peers[p].id = -1;
        peers[p].index = p;
        peers[p].other = &peers[1 - p];
        for (unsigned c = 0; c < 2; ++c)
            peers[p].channels[c] = (Channel){.peer = &peers[p], .id = -1, .index = c};
    }
    bool success = false;
    rtcConfiguration config = {0}; // No STUN/TURN server or external signalling.
    config.disableAutoNegotiation = true;
    for (unsigned p = 0; p < 2; ++p) {
        Peer *peer = &peers[p];
        peer->id = rtcCreatePeerConnection(&config);
        if (!check(peer->id, "create peer"))
            goto cleanup;
        rtcSetUserPointer(peer->id, peer);
        if (!check(rtcSetLocalDescriptionCallback(peer->id, on_description), "set SDP callback") ||
            !check(rtcSetLocalCandidateCallback(peer->id, on_candidate), "set ICE callback") ||
            !check(rtcSetStateChangeCallback(peer->id, on_state), "set state callback"))
            goto cleanup;
        for (unsigned c = 0; c < 2; ++c) {
            Channel *channel = &peer->channels[c];
            rtcDataChannelInit init = {0};
            init.negotiated = true;
            init.manualStream = true;
            init.stream = (uint16_t)c; // Same stream ID on both peers.
            init.reliability.unordered = (c == 0);
            init.reliability.unreliable = (c == 0);
            init.reliability.maxRetransmits = 0;
            channel->id = rtcCreateDataChannelEx(peer->id, labels[c], &init);
            if (!check(channel->id, "create negotiated channel"))
                goto cleanup;
            rtcSetUserPointer(channel->id, channel);
            if (!check(rtcSetOpenCallback(channel->id, on_open), "set open callback") ||
                !check(rtcSetMessageCallback(channel->id, on_message), "set message callback") ||
                !check(rtcSetErrorCallback(channel->id, on_error), "set error callback"))
                goto cleanup;
            rtcReliability actual = {0};
            if (!check(rtcGetDataChannelReliability(channel->id, &actual), "get reliability"))
                goto cleanup;
            if (rtcGetDataChannelStream(channel->id) != (int)c ||
                actual.unordered != (c == 0) || actual.unreliable != (c == 0) ||
                actual.maxRetransmits != 0) {
                fail("Negotiated stream/reliability settings differ from the request");
                goto cleanup;
            }
        }
    }
    double deadline = monotonic_seconds() + 20;
    if (!check(rtcSetLocalDescription(peers[0].id, "offer"), "create offer") ||
        !wait_for(&opened, deadline, "all four channel endpoints to open"))
        goto cleanup;
    puts("Open: negotiated stream 0 unordered/maxRetransmits=0; stream 1 ordered/reliable");
    for (unsigned p = 0; p < 2; ++p) {
        for (unsigned c = 0; c < 2; ++c) {
            unsigned char bytes[12];
            payload(p, c, bytes);
            if (!check(rtcSendMessage(peers[p].channels[c].id, (const char *)bytes, sizeof(bytes)),
                       "send binary message"))
                goto cleanup;
        }
    }
    if (!wait_for(&received, deadline, "four binary messages"))
        goto cleanup;
    for (unsigned p = 0; p < 2; ++p) {
        for (unsigned c = 0; c < 2; ++c)
            printf("%c -> %c %s: 12 binary bytes verified\n", 'A' + p, 'A' + (1 - p), labels[c]);
        char local[4096], remote[4096];
        if (!check(rtcGetSelectedCandidatePair(peers[p].id, local, sizeof(local), remote, sizeof(remote)),
                   "get selected candidate pair"))
            goto cleanup;
        if (!strstr(local, " typ host") || !strstr(remote, " typ host")) {
            fail("Selected candidate pair is not host-only");
            goto cleanup;
        }
        printf("Peer %c selected pair:\n  local: %s\n  remote: %s\n", 'A' + p, local, remote);
    }
    success = true;

cleanup:
    atomic_store(&stopping, true);
    for (unsigned p = 0; p < 2; ++p) {
        if (peers[p].id >= 0) {
            check(rtcSetLocalDescriptionCallback(peers[p].id, NULL), "clear SDP callback");
            check(rtcSetLocalCandidateCallback(peers[p].id, NULL), "clear ICE callback");
            check(rtcSetStateChangeCallback(peers[p].id, NULL), "clear state callback");
        }
    }
    for (unsigned p = 0; p < 2; ++p) {
        for (unsigned c = 0; c < 2; ++c)
            if (peers[p].channels[c].id >= 0)
                check(rtcDeleteDataChannel(peers[p].channels[c].id), "delete channel");
        if (peers[p].id >= 0) {
            check(rtcClosePeerConnection(peers[p].id), "close peer");
            check(rtcDeletePeerConnection(peers[p].id), "delete peer");
        }
    }
    rtcCleanup();
    alarm(0);
    if (!success || atomic_load(&failed)) {
        fputs("FAIL\n", stderr);
        return EXIT_FAILURE;
    }
    puts("PASS: both channels delivered 12-byte binary messages in both directions");
    return EXIT_SUCCESS;
}
