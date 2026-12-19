#!/bin/bash
set -euo pipefail

# Requires Xcode, CMake, Ninja and Python 3. Nothing is installed outside this repo.
# Usage: scripts/build_datachannel.sh [--smoke-test | --smoke-only]
# --smoke-test builds all slices, then runs the macOS C API test (Apple Silicon).
# --smoke-only reruns that test against an already packaged macOS slice.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/datachannel"
SRC="$WORK/src"
DOWNLOADS="$WORK/downloads"
XCFRAMEWORK="$ROOT/Frameworks/LibDataChannel.xcframework"
JOBS="${DATACHANNEL_JOBS:-$(sysctl -n hw.ncpu)}"
MODE="${1:-build}"
case "$MODE" in
    build|--smoke-test|--smoke-only) ;;
    *) echo "Usage: $0 [--smoke-test | --smoke-only]" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { echo "Too many arguments" >&2; exit 2; }

# Checked against upstream stable releases on 2026-11-04. Dependency commits
# are the gitlinks in libdatachannel v0.24.6, not independently moving branches.
LIBDATACHANNEL_VERSION=v0.24.6
LIBDATACHANNEL_SHA256=22a66aebebd8dae561d8e5181da96f2fcc203e067c5b2186c07b39af913464c0
LIBJUICE_VERSION=v1.7.4
LIBJUICE_COMMIT=b89c792e3612faf2f12cf35bcc56857313a06be3
LIBJUICE_SHA256=713b22174e8cb2e06538fa9bac2650bda21b83c86f5128813ab4dcf8f5bea9ed
USRSCTP_COMMIT=fec583d54493f879d2ae44a743423bf8a04371ab
USRSCTP_SHA256=e5c114afe73c9a0ec419fab5f5b3f63f3ce57b09b90d06ea85e63dca8aed3e7c
PLOG_VERSION=1.1.10
PLOG_COMMIT=94899e0b926ac1b0f4750bfbd495167b4a6ae9ef
PLOG_SHA256=92a08bce559b5f28aa88d3fd9071567414b9f43a83fe2a05a6dd14f1da536072
MBEDTLS_VERSION=3.6.7
# Official release archive includes its framework submodule and generated files.
# This digest also matches the upstream release's SHA256 manifest.
MBEDTLS_SHA256=a7e8bcbec0e6f761b4af24f25677626b35f762f68eef79c08677a363212d11f6
MACOS_TARGET=11.0

for tool in xcrun xcodebuild cmake ninja python3 curl shasum; do
    command -v "$tool" >/dev/null || { echo "Missing prerequisite: $tool" >&2; exit 1; }
done
mkdir -p "$DOWNLOADS" "$SRC" "$WORK/logs"
export ZERO_AR_DATE=1
START=$SECONDS

# Read the same deployment target as XcodeGen without adding a YAML dependency.
IOS_TARGET="$(python3 - "$ROOT/project.yml" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text()
match = re.search(r'^  deploymentTarget:\s*\n    iOS: "([0-9.]+)"\s*$', text, re.M)
if not match:
    raise SystemExit('Cannot read options.deploymentTarget.iOS from project.yml')
print(match[1])
PY
)"

fetch() {
    local archive="$DOWNLOADS/$1" url="$2" expected="$3" destination="$4"
    if [[ ! -f "$archive" ]]; then
        echo "Fetching $1"
        curl --fail --location --retry 3 --connect-timeout 30 --max-time 600 \
            --silent --show-error "$url" -o "$archive.part"
        [[ "$(shasum -a 256 "$archive.part" | awk '{print $1}')" == "$expected" ]] || {
            echo "SHA256 mismatch: $archive.part" >&2; exit 1;
        }
        mv "$archive.part" "$archive"
    fi
    [[ "$(shasum -a 256 "$archive" | awk '{print $1}')" == "$expected" ]] || {
        echo "SHA256 mismatch: $archive (remove it to download again)" >&2; exit 1;
    }
    if [[ ! -f "$destination/.source-sha256" ]] || \
       [[ "$(cat "$destination/.source-sha256")" != "$expected" ]]; then
        rm -rf "$destination.extracting"
        mkdir -p "$destination.extracting"
        tar -xf "$archive" --strip-components=1 -C "$destination.extracting"
        printf '%s\n' "$expected" > "$destination.extracting/.source-sha256"
        rm -rf "$destination"
        mv "$destination.extracting" "$destination"
    fi
}

run_logged() {
    local logfile="$1"
    shift
    if ! "$@" > "$logfile" 2>&1; then
        cat "$logfile" >&2
        return 1
    fi
}

build_slice() {
    local sdk="$1" arch="$2" system="$3" deployment="$4"
    local slice="$sdk-$arch" began=$SECONDS
    local dir="$WORK/build/$slice" sdkpath
    sdkpath="$(xcrun --sdk "$sdk" --show-sdk-path)"
    local flags='-DMBEDTLS_THREADING_C -DMBEDTLS_THREADING_PTHREAD -DMBEDTLS_SSL_DTLS_SRTP'
    # Both libraries must see the same Mbed TLS structure layout. PSA crypto
    # and libdatachannel's worker threads require Mbed TLS's pthread support.
    # Upstream's Mbed TLS DTLS wrapper references the SRTP handshake extension
    # even with NO_MEDIA. This does not build media transport or link libSRTP.
    local common=(
        -G Ninja -DCMAKE_BUILD_TYPE=Release
        "-DCMAKE_SYSTEM_NAME=$system" "-DCMAKE_OSX_SYSROOT=$sdkpath"
        "-DCMAKE_OSX_ARCHITECTURES=$arch" "-DCMAKE_OSX_DEPLOYMENT_TARGET=$deployment"
        "-DCMAKE_C_COMPILER=$(xcrun --sdk "$sdk" --find clang)"
        "-DCMAKE_CXX_COMPILER=$(xcrun --sdk "$sdk" --find clang++)"
        "-DCMAKE_C_FLAGS=$flags" "-DCMAKE_CXX_FLAGS=$flags"
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF
    )
    echo "Building $slice (deployment $deployment)"
    run_logged "$WORK/logs/$slice-mbedtls-configure.log" \
        cmake -S "$SRC/mbedtls" -B "$dir/mbedtls" "${common[@]}" \
        -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF -DGEN_FILES=OFF \
        -DUSE_STATIC_MBEDTLS_LIBRARY=ON -DUSE_SHARED_MBEDTLS_LIBRARY=OFF
    run_logged "$WORK/logs/$slice-mbedtls-build.log" \
        cmake --build "$dir/mbedtls" --parallel "$JOBS"
    run_logged "$WORK/logs/$slice-datachannel-configure.log" \
        cmake -S "$SRC/libdatachannel" -B "$dir/datachannel" "${common[@]}" \
        -DUSE_MBEDTLS=ON -DUSE_GNUTLS=OFF -DUSE_NICE=OFF -DUSE_NETTLE=OFF \
        -DNO_MEDIA=ON -DNO_WEBSOCKET=ON -DNO_EXAMPLES=ON -DNO_TESTS=ON \
        -DBUILD_SHARED_DEPS_LIBS=OFF -DPREFER_SYSTEM_LIB=OFF \
        -DUSE_SYSTEM_JUICE=OFF -DUSE_SYSTEM_USRSCTP=OFF -DUSE_SYSTEM_PLOG=OFF \
        -Dsctp_build_shared_lib=OFF -Dsctp_build_programs=OFF -Dsctp_debug=OFF \
        -Dsctp_inet=OFF -Dsctp_inet6=OFF -Dsctp_werror=OFF \
        -DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=ON \
        "-DMbedTLS_INCLUDE_DIR=$SRC/mbedtls/include" \
        "-DMbedTLS_LIBRARY=$dir/mbedtls/library/libmbedtls.a" \
        "-DMbedX509_LIBRARY=$dir/mbedtls/library/libmbedx509.a" \
        "-DMbedCrypto_LIBRARY=$dir/mbedtls/library/libmbedcrypto.a"
    run_logged "$WORK/logs/$slice-datachannel-build.log" \
        cmake --build "$dir/datachannel" --target datachannel --parallel "$JOBS"
    mkdir -p "$WORK/lib/$slice"
    # plog is header-only; the other six archives must travel together.
    run_logged "$WORK/logs/$slice-merge.log" \
        xcrun libtool -static -o "$WORK/lib/$slice/libDataChannel.a" \
        "$dir/datachannel/libdatachannel.a" \
        "$dir/datachannel/deps/libjuice/libjuice.a" \
        "$dir/datachannel/deps/usrsctp/usrsctplib/libusrsctp.a" \
        "$dir/mbedtls/library/libmbedtls.a" \
        "$dir/mbedtls/library/libmbedx509.a" \
        "$dir/mbedtls/library/libmbedcrypto.a"
    echo "$slice: $((SECONDS - began))s"
}

smoke_test() {
    local slice="$XCFRAMEWORK/macos-arm64" began=$SECONDS
    [[ "$(uname -m)" == arm64 ]] || { echo "The smoke test requires an arm64 Mac." >&2; exit 1; }
    xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror \
        -target "arm64-apple-macos$MACOS_TARGET" \
        -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
        -I "$slice/Headers" "$ROOT/tests/datachannel_smoke.c" \
        "$slice/libDataChannel.a" -lc++ -pthread -o "$WORK/datachannel_smoke"
    "$WORK/datachannel_smoke" 2>&1 | tee "$WORK/logs/smoke.log"
    echo "Smoke test (compile + run): $((SECONDS - began))s"
}

if [[ "$MODE" != --smoke-only ]]; then
    fetch "libdatachannel-$LIBDATACHANNEL_VERSION.tar.gz" \
        "https://codeload.github.com/paullouisageneau/libdatachannel/tar.gz/refs/tags/$LIBDATACHANNEL_VERSION" \
        "$LIBDATACHANNEL_SHA256" "$SRC/libdatachannel"
    fetch "libjuice-$LIBJUICE_COMMIT.tar.gz" \
        "https://codeload.github.com/paullouisageneau/libjuice/tar.gz/$LIBJUICE_COMMIT" \
        "$LIBJUICE_SHA256" "$SRC/libdatachannel/deps/libjuice"
    fetch "usrsctp-$USRSCTP_COMMIT.tar.gz" \
        "https://codeload.github.com/paullouisageneau/usrsctp/tar.gz/$USRSCTP_COMMIT" \
        "$USRSCTP_SHA256" "$SRC/libdatachannel/deps/usrsctp"
    fetch "plog-$PLOG_COMMIT.tar.gz" \
        "https://codeload.github.com/SergiusTheBest/plog/tar.gz/$PLOG_COMMIT" \
        "$PLOG_SHA256" "$SRC/libdatachannel/deps/plog"
    fetch "mbedtls-$MBEDTLS_VERSION.tar.bz2" \
        "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$MBEDTLS_VERSION/mbedtls-$MBEDTLS_VERSION.tar.bz2" \
        "$MBEDTLS_SHA256" "$SRC/mbedtls"

    build_slice iphoneos arm64 iOS "$IOS_TARGET"
    build_slice iphonesimulator arm64 iOS "$IOS_TARGET"
    build_slice iphonesimulator x86_64 iOS "$IOS_TARGET"
    build_slice macosx arm64 Darwin "$MACOS_TARGET"
    mkdir -p "$WORK/lib/iphonesimulator-universal" "$WORK/Headers/rtc"
    xcrun lipo -create "$WORK/lib/iphonesimulator-arm64/libDataChannel.a" \
        "$WORK/lib/iphonesimulator-x86_64/libDataChannel.a" \
        -output "$WORK/lib/iphonesimulator-universal/libDataChannel.a"
    cp "$SRC/libdatachannel/include/rtc/rtc.h" "$SRC/libdatachannel/include/rtc/version.h" \
        "$WORK/Headers/rtc/"
    # Keep the C API's advertised features consistent with this build. The
    # generated rtc.h remains MPL-2.0; upstream implementation files are unmodified.
    python3 - "$WORK/Headers/rtc/rtc.h" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
for feature in ('MEDIA', 'WEBSOCKET'):
    old = f'#define RTC_ENABLE_{feature} 1'
    if text.count(old) != 1:
        raise SystemExit(f'Unexpected upstream header: {old}')
    text = text.replace(old, f'#define RTC_ENABLE_{feature} 0 // Data-channel-only build')
path.write_text(text)
PY
    printf '%s\n' 'module LibDataChannel { header "rtc/rtc.h" export * }' > "$WORK/Headers/module.modulemap"
    rm -rf "$WORK/LibDataChannel.xcframework"
    xcodebuild -create-xcframework \
        -library "$WORK/lib/iphoneos-arm64/libDataChannel.a" -headers "$WORK/Headers" \
        -library "$WORK/lib/iphonesimulator-universal/libDataChannel.a" -headers "$WORK/Headers" \
        -library "$WORK/lib/macosx-arm64/libDataChannel.a" -headers "$WORK/Headers" \
        -output "$WORK/LibDataChannel.xcframework"
    # Xcode emits AvailableLibraries in nondeterministic order. Normalize only
    # the metadata so identical inputs/toolchains produce identical packages.
    python3 - "$WORK/LibDataChannel.xcframework/Info.plist" <<'PY'
import pathlib, plistlib, sys
path = pathlib.Path(sys.argv[1])
info = plistlib.loads(path.read_bytes())
info['AvailableLibraries'].sort(key=lambda item: item['LibraryIdentifier'])
for item in info['AvailableLibraries']:
    item['SupportedArchitectures'].sort()
path.write_bytes(plistlib.dumps(info, sort_keys=True))
PY
    mkdir -p "$ROOT/Frameworks"
    rm -rf "$XCFRAMEWORK"
    mv "$WORK/LibDataChannel.xcframework" "$XCFRAMEWORK"
    echo "XCFramework built in $((SECONDS - START))s: $XCFRAMEWORK"
fi
if [[ "$MODE" == --smoke-test || "$MODE" == --smoke-only ]]; then
    smoke_test
fi
