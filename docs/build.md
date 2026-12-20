# Build Controller+ for iPhone and iPad

[Overview](../README.md) · [Platform reference](reference.md) · [License](../LICENSE.md)

After cloning, install Gitleaks and run `python3 scripts/setup_git.py` to turn on the repository’s Git hooks. All commands below run at the repository root.

## Build and run

Use Xcode with the iOS SDK installed. `python3 scripts/build.py` builds an ARM64 simulator app at `build/iphonesimulator/Controller+.app`. Add `--device` for an unsigned device target; installation requires your own valid signing/provisioning. Add `--release` to disable the local Pro preview flag. Store purchase products must be configured separately. Self-built copies record and send no usage data unless you set the build options in [Usage data builds](usage-data-builds.md).

Set `CONTROLLER_PLUS_BUILD_DIR=/path/to/build` to put the app and Swift module cache on another volume. Keep CoreSimulator's device data in its normal location. The Xcode simulator target includes a local Keychain identity, so kept seats work in unsigned simulator builds too.

For Xcode, first build `Frameworks/LibDataChannel.xcframework` with `scripts/build_datachannel.sh` (Xcode does not run it), then install XcodeGen and run `xcodegen generate`. Open `ControllerPlus.xcodeproj`. For a device or an archive, enable `CODE_SIGNING_ALLOWED`, select your own team and signing, and replace the `controller.plus` bundle identifier with a unique one you own (also the test targets' identifiers if you run them on a device). Keep your team and identifier out of commits. Debug builds expose local previews; the checked-in release plist disables them. `Info.plist` is maintained explicitly; do not enable generated-plist replacement, which would remove scene and permission settings. Resources and the feedback folder must be included in the app bundle.

## Personal devices

The simulator build needs no developer identity. For a personal device, build the framework first, then use an App ID you own, enable code signing in Xcode and choose your team. The project includes an Associated Domains file for official Controller+ links. For a personal build without that capability, clear the **Code Signing Entitlements** path for the iPhone target in your local project. Use the scanner inside Controller+. The official universal links depend on a matching app and website association.

Never commit your local team, profile or certificate.

## Usage data

Personal builds start with usage reporting off. See [build switches](usage-data-builds.md) for the settings that distinguish a self-build from an official release.
