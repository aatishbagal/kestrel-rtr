<p align="center">
  <img src="docs/images/kestrel-icon.png" alt="Kestrel app icon" width="128" height="128">
</p>

[![CI](https://github.com/aatishbagal/kestrel-rtr/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/aatishbagal/kestrel-rtr/actions/workflows/ci.yml?query=branch%3Adev)

# Kestrel

Kestrel is a native iOS app for the TVS Apache RTR 200 4V's SmartXonnect instrument cluster, built as a replacement for the official TVS app. It aims to connect to the bike automatically on every ride, send turn-by-turn navigation to the cluster using Apple Maps, and record rides, with Apple Watch and Live Activity support planned. It is built entirely with Apple frameworks, with no third-party dependencies, backend servers or API keys.

Kestrel is an independent project and is not affiliated with, endorsed by, or connected to TVS Motor Company.

## Status

Early work in progress. Development is UI-first: all bike data currently comes from a mock service, and there is no Bluetooth connection to the bike yet. The bike protocol is still being reverse-engineered.

## Building

Requirements: a Mac with Xcode 26 or later, and an iPhone running iOS 26 or later (or the iOS Simulator).

1. Clone the repository:
   ```sh
   git clone https://github.com/aatishbagal/kestrel-rtr.git
   ```
2. Open `Kestrel.xcworkspace` in Xcode.
3. Select the `Kestrel` target, open Signing & Capabilities, and choose your own development team. If Xcode reports the bundle identifier is taken, change it to one under your own domain.
4. Select the `Kestrel` scheme and an iPhone or simulator destination, then Run.

### Fonts

Kestrel uses [Panchang](https://www.fontshare.com/fonts/panchang) for titles and large numbers. Its licence does not allow the font files to be published in this repository, so download Panchang from Fontshare and copy `Panchang-Semibold.otf` into `Kestrel/Fonts/` (the folder is git-ignored). Without it the app still builds and runs, using SF Pro Expanded in its place.

### iCloud sync

Rides, places and the bike profile are stored with SwiftData and synced to the rider's own private iCloud database. The container ID lives only in `Kestrel/Kestrel.entitlements` (`iCloud.io.aatish.kestrel`); the app picks it up from there.

- **Building your own copy:** in Signing & Capabilities, replace the iCloud container with one under your own domain (`iCloud.<your domain>.kestrel`). With a free Apple developer account, which cannot use iCloud, remove the iCloud capability instead; Kestrel then keeps its data on the device only.
- **Manual step before relying on sync daily (not yet done):** Xcode builds use CloudKit's development environment, which can be reset and wiped. Before trusting it with real rides, the author needs to deploy the schema to the production environment in the [CloudKit Console](https://icloud.developer.apple.com/) (Schema, Deploy Schema Changes), then set the app's iCloud environment to Production by adding `com.apple.developer.icloud-container-environment` = `Production` to the entitlements. Redeploy after every schema change. This has to be done by hand in the Console; nothing in the codebase or CI performs it.

## License

Apache License 2.0. See [LICENSE](LICENSE).
