<p align="center">
  <img src="docs/images/kestrel-icon.png" alt="Kestrel app icon" width="128" height="128">
</p>

[![CI](https://github.com/aatishbagal/kestrel-rtr/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/aatishbagal/kestrel-rtr/actions/workflows/ci.yml?query=branch%3Adev)

# Kestrel

> [!NOTE]
> Kestrel is under active development. Some features are still being built, including navigation and call alerts on the bike's cluster.

Kestrel is a native iOS app for the TVS Apache RTR 200 4V motorcycle. It connects over Bluetooth Low Energy to the bike's instrument cluster, shows what the cluster reports, records rides, keeps a fuel, service and document log, and gives turn by turn navigation on the phone and Apple Watch. It is built only with Apple frameworks: no third-party dependencies, no account, no server and no analytics.

**Kestrel is an unofficial, independent project. It is not affiliated with, endorsed by, or connected to TVS Motor Company.** See [Trademarks](#trademarks).

- Website: [kestrel.aatish.io](https://kestrel.aatish.io)
- TestFlight: coming soon
- Privacy: [privacy policy](https://kestrel.aatish.io/privacy)

## Screenshots

<p align="center">
  <img src="site/assets/screens/ride.png" alt="Ride screen during a sortie: speed, tachometer, riding mode, RPM, gear, fuel, odometer, time and distance" width="300" align="top">
  &nbsp;
  <img src="site/assets/screens/garage.png" alt="Garage: estimated range from the fuel log, the next engine oil service and a document that is expiring soon" width="300" align="top">
</p>
<p align="center">
  <img src="site/assets/screens/dashboard.png" alt="Landscape ride dashboard while navigating: speed, gear, riding mode, the next turn and fuel" width="720">
</p>
<p align="center">
  <img src="site/assets/screens/widget-small.png" alt="Small Home Screen widget: parked place, fuel, Sortie and Directions" width="170">
  &nbsp;
  <img src="site/assets/screens/widget-medium.png" alt="Medium Home Screen widget: parked place, fuel, Start sortie and Directions" width="364">
</p>

Captured in the iOS Simulator in demo mode. Every value is invented.

## Status

Pre-release. Kestrel has been tested on one bike, the author's own. Expect rough edges.

## Supported hardware

| | Tested |
| --- | --- |
| Motorcycle | TVS Apache RTR 200 4V with the Bluetooth (SmartXonnect) cluster, one bike |
| Phone | iPhone with iOS 26.0 or later |
| Watch (optional) | Apple Watch with watchOS 26.0 or later |

The RTR 160 4V uses the same Bluetooth cluster, so Kestrel is meant for it too, but it has not been tested on one. Other models, model years and cluster versions are untested. The cluster protocol was worked out for interoperability, and [docs/PROTOCOL.md](docs/PROTOCOL.md) marks which details were checked on the bike and which were not. If you try Kestrel on another bike, a [compatibility report](.github/ISSUE_TEMPLATE/compatibility_report.md) helps.

## Features

- **Connection:** pairs with the bike, then reconnects on its own when the ignition is switched on, also in the background.
- **Live data:** speed, RPM, gear, fuel level, odometer and riding mode, as the cluster reports them. A landscape dashboard for a handlebar mount.
- **Cluster settings:** the rider name greeting and, optionally, the phone's battery and signal shown on the cluster.
- **Rides:** recorded automatically once the bike is connected and moving (can be turned off), or by hand as a sortie. Ride detail with map, charts and a share image. Export as GPX, CSV or JSON, or every ride as one zip ([docs/EXPORT.md](docs/EXPORT.md)).
- **Navigation:** Apple Maps search and routes, in-app turn by turn guidance with optional voice, a saved parked spot and pinned places. Turn cues on the cluster are not implemented yet.
- **Garage:** fuel log with economy and estimated range, service log with intervals and reminders, documents with expiry reminders and Face ID protected scans. Fuel and service history can be imported from CSV ([docs/IMPORT.md](docs/IMPORT.md)).
- **System:** Live Activity and Dynamic Island, home and lock screen widgets, controls, and local notifications.
- **Apple Watch:** navigation and bike pages with haptic turn cues. A workout session keeps the Watch awake during a ride; nothing is saved to Health.
- **Sync:** SwiftData with the rider's own private iCloud database. Without iCloud the data stays on the device.
- **Demo mode:** the whole app with a simulated bike, for anyone without the motorcycle.

## Demo mode

1. Open Kestrel. Bluetooth and location permissions can be declined; demo mode needs neither.
2. On Home, tap **Try without a bike**. The same option is in Settings.
3. A "Demo" bar stays at the top of every tab. **Exit demo** ends it after a confirmation.

Demo data is invented, kept apart from your own records and removed on exit. Pairing, cluster settings, document scans and Apple Maps search are not available in demo mode.

## What Kestrel writes to the bike

Kestrel writes only these records, each built by a typed builder in `Packages/BikeKit`: device name, phone status, start of telemetry, time, and rider name. All writes go through one function that refuses anything else, and there is no code path that writes arbitrary bytes to the bike. Kestrel never sends firmware, OTA updates or reset commands, and never replays captured or unknown bytes. Writes need a paired bike, a confirmed connection and the ignition on.

## Requirements

- Xcode 26.6 or later (the version CI uses)
- iOS 26.0 and watchOS 26.0 deployment targets
- To run on a device: an Apple developer team

## Building

1. Clone the repository.
   ```sh
   git clone https://github.com/aatishbagal/kestrel-rtr.git
   ```
2. Copy the local configuration and fill in your own values.
   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```
   | Setting | Meaning |
   | --- | --- |
   | `KESTREL_DEVELOPMENT_TEAM` | Your Apple developer team ID |
   | `KESTREL_BUNDLE_ID_PREFIX` | The app's bundle identifier, for example `com.yourname.kestrel`. The widgets extension, Watch app and tests add a suffix to it |
   | `KESTREL_APP_GROUP` | Optional. Defaults to `group.<prefix>` |
   | `KESTREL_ICLOUD_CONTAINER` | Optional. Defaults to `iCloud.<prefix>` |

   `Config/Local.xcconfig` is git-ignored. The project, entitlements and Info.plist files read these settings from `Config/Shared.xcconfig`, so nothing in the project needs editing by hand.
3. Open `Kestrel.xcworkspace`, choose the `Kestrel` scheme and an iPhone or simulator, then Run.

Without `Config/Local.xcconfig` the project still builds for the simulator, with the placeholder identifiers `com.example.kestrel`. A device build then fails because no development team is set.

### Fonts

Titles and large numbers use SF Pro Expanded, or [Panchang](https://www.fontshare.com/fonts/panchang) when it is chosen in Settings. Panchang's licence does not allow the font files to be published in this repository. To include it, download it from Fontshare and copy `Panchang-Semibold.otf` into `Kestrel/Fonts/`, `KestrelLiveActivity/Fonts/` and `KestrelWatch Watch App/Fonts/` (git-ignored). Without it the app builds and runs, and the setting is hidden.

### iCloud sync

Rides, places, the bike and the Garage are stored with SwiftData and synced to the rider's own private iCloud database. The container comes from `KESTREL_ICLOUD_CONTAINER` through `Kestrel/Kestrel.entitlements`.

- **Building your own copy:** register the container under your own team. With a free Apple developer account, which cannot use iCloud, remove the iCloud capability; Kestrel then keeps its data on the device only.
- **Before relying on sync:** Xcode builds use CloudKit's development environment, which can be reset. Deploy the schema to production in the [CloudKit Console](https://icloud.developer.apple.com/) and set the iCloud container environment to Production in the entitlements. Redeploy after every schema change. This is a manual step.

## Website

The project website is [kestrel.aatish.io](https://kestrel.aatish.io). Its source is the [`site/`](site/) folder: static pages with no build step. [docs/SITE.md](docs/SITE.md) explains how to change it and how it is deployed.

## Documentation

- [docs/PROTOCOL.md](docs/PROTOCOL.md): the cluster protocol as far as it is known
- [docs/DESIGN.md](docs/DESIGN.md) and [docs/SCREENS_AND_DATA.md](docs/SCREENS_AND_DATA.md): design rules and every screen
- [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md): fonts, icons and other third-party material
- [docs/RELEASING.md](docs/RELEASING.md): how a release is cut
- [docs/SITE.md](docs/SITE.md): the website, its checks and its deployment
- [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md)

## Trademarks

TVS, Apache, RTR, SmartXonnect and other product and brand names are trademarks of their respective owners. They are used here only to say which hardware Kestrel works with. Their use does not imply any affiliation with or endorsement by those owners.

## License

Apache License 2.0. See [LICENSE](LICENSE).
