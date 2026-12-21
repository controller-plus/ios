![Controller+ for iPhone and iPad with a phone controller](docs/images/cover.png)

# Controller+ for iPhone and iPad

Your iPhone or iPad becomes a gamepad, steering wheel or flight stick. Games with Controller+ integration can also send private cards, drawing tools or clues to your screen.

**[Get the iOS app](https://apps.apple.com/app/id6830178880)** · [Desktop companion](https://controller.plus/downloads) · [Build your own](#build-your-own) · [Documentation](docs/README.md)

[Source-available under PolyForm Noncommercial 1.0.0](LICENSE.md). You can build and modify the app for personal, noncommercial use.

## Ways to play

| What you want to do | How it works |
| --- | --- |
| **Play a game that shows a Controller+ QR** | Tap **Scan QR code** and point the camera at the game. The game sends your controls directly to your screen. |
| **Play a game that already supports a gamepad** | Open the [desktop companion](https://controller.plus/downloads) on your computer and scan its QR. Choose gamepad input or map game keys there. |
| **Play without a camera** | Choose **Enter code** and type the six characters shown beside the QR, when available. |

![The iPhone and iPad racing layout with a wheel, brake and accelerator](docs/images/wheel.webp)

Choose **Wheel** to steer by tilting the phone. The brake and accelerator stay under your thumbs.

## Build your own

With Xcode and an iOS SDK on Apple silicon, install CMake, Ninja and Python 3. From the root of your clone, run

```sh
python3 scripts/build.py
```

The simulator app is `build/iphonesimulator/Controller+.app`. For an iPhone or iPad, use your own bundle ID and signing team. [Device signing and camera links](docs/build.md#personal-devices) explains which entitlements you need.

Personal builds start with usage reporting off. [Full build instructions](docs/build.md) · [Platform reference](docs/reference.md)

## Explore

[Player consent and private input](docs/player-consent.md) · [Personal and official usage settings](docs/usage-data-builds.md) · [Connection lifecycle](CONNECTION.md) · [Remote controls](docs/remote-centre.md)

## Contribute

We welcome bug reports and ideas. Include the app version, your device and what you expected to happen. By submitting a pull request, you agree to the [contributor license](CONTRIBUTING.md). You keep ownership and allow All Blue LLC to use and relicense your contribution commercially.

[Report a security issue privately](SECURITY.md) · [Email support](mailto:hello@controller.plus)

## License

**[PolyForm Noncommercial 1.0.0](LICENSE.md)** covers this app. Keep required notices with copies you share. Commercial use and commercial distribution of the app code require separate permission. Third-party components keep their own licenses.

Building a commercial game? The [Controller+ SDK](https://controller.plus/developers) has a separate license that permits commercial game integration.
