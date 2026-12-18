# Kestrel designs

This folder holds screen designs made outside the codebase: the Watch app, iOS widgets, Watch complications and the Live Activity. Implementation work reads them from here.

[`docs/DESIGN.md`](../DESIGN.md) is the source of truth for tokens (colour, type, boxes, icons, haptics, accessibility). A design here applies those tokens to one surface. It does not change them. If the two disagree, DESIGN.md wins until the owner changes it.

## Folder layout

| Folder | Holds |
| --- | --- |
| `docs/design/app/` | iPhone app screens (portrait and landscape) |
| `docs/design/watch/` | Watch app pages and the Watch Smart Stack widget |
| `docs/design/widgets/` | iOS home screen widgets, lock screen widgets and controls |
| `docs/design/complications/` | Watch face complications |
| `docs/design/live-activity/` | Live Activity and Dynamic Island |
| `docs/design/shared/` | Elements and placeholder data used by more than one surface |
| `docs/design/site/` | The public website |

Each design has its own subfolder, named after the surface in kebab-case:

```
docs/design/watch/bike-page/
  mockup.html     required
  spec.md         required
  preview.png     optional
  superseded/     earlier versions, if any
```

## Rules for every deliverable

| File | Rules |
| --- | --- |
| `mockup.html` | One self-contained file. All CSS, scripts and images inline. No external assets, no network requests. Shows every state listed in `spec.md`. |
| `spec.md` | Contains everything under "Required content of spec.md". |
| `preview.png` | Optional picture of the mockup. The same privacy rules apply. |

- **Placeholder data only.** This repository is public. No names, serial numbers, identifiers, addresses, real locations or values read from a real bike, in any file or picture.
- **No licensed font or symbol files.** Do not embed Panchang (see "Licence handling" in DESIGN.md), SF Pro or SF Symbols artwork. Use a system font stack and simple inline stand-in shapes in the mockup, and give the real font role and SF Symbol name in `spec.md`.
- **No silent values.** A colour, size, radius or font role that DESIGN.md does not define goes in the spec's "Proposed new tokens" list.

## Required content of spec.md

| Section | Content |
| --- | --- |
| Devices and sizes | The exact devices, widget families and point sizes the mockup targets. |
| Layout | Where each element sits, and what moves or hides when space runs out. |
| States | Live, no data, bike off, disconnected, navigation active, navigation inactive, error. Add any others the surface has. A state that cannot occur is listed as not applicable, with the reason. |
| Data bindings | For each element, the field that feeds it, by its name in the code (see "Data in the code today"). A value no field provides is marked "new field needed". |
| Tokens | The DESIGN.md tokens each element uses. |
| Proposed new tokens | Everything DESIGN.md lacks, with the proposed value and the reason. Write "None" if there are none. |
| Text and truncation | Longest expected text, line limits, minimum scale and truncation rule for each string. |
| Text size and small screens | Behaviour with Dynamic Type, including accessibility sizes, and on the smallest target device. |
| Always-on (Watch only) | The dimmed state: what stays, what is hidden. |
| Haptics | Events and patterns, matching DESIGN.md section 8. Write "None" if there are none. |
| Accessibility | VoiceOver labels and reading order, contrast, Reduce Motion, Increase Contrast. |
| Not buildable | Anything the mockup shows that SwiftUI or WidgetKit cannot do, and what to build instead. Write "None" if there is nothing. |

Unknown values show "—", never 0 (DESIGN.md section 6).

## Status

A design is implemented only after its status is `approved`. Only the owner sets `approved`.

| Status | Meaning |
| --- | --- |
| `not started` | No design in this folder yet |
| `draft` | Files are here and open to change |
| `approved` | The owner has approved the files for implementation |
| `implemented` | Built in the app; the version is recorded in the table |

| Surface | Folder | Status | Implemented in version | Notes |
| --- | --- | --- | --- | --- |
| iPhone ride dashboard, landscape | `app/ride-dashboard-landscape/` | approved | — | Layout A chosen by the owner; layout B not built |
| Watch Navigation | `watch/navigation-page/` | not started | — | The app already has this page, built without a design here |
| Watch Bike | `watch/bike-page/` | not started | — | The app already has this page, built without a design here |
| Watch Idle/Parked | `watch/idle-page/` | not started | — | The app has an Idle page; it shows no parked information |
| Watch Stats and heart rate | `watch/stats-and-heart-rate/` | not started | — | Nothing on the Watch reads or receives heart rate yet |
| Watch ride summary | `watch/ride-summary/` | not started | — | The Watch receives no summary values yet |
| Watch complications (circular, rectangular, inline, corner) | `complications/watch-complications/` | not started | — | No Watch widget extension yet |
| iOS home screen widgets (small, medium, large) | `widgets/home-screen/` | implemented | 0.28.0 | v2.1. One widget in three sizes. Both styles are offered; since 0.29.0 the default is Match app, which follows the app's theme. Start sortie during an auto-detected ride turns that ride into the sortie |
| Lock screen widgets (circular, rectangular, inline) | `widgets/lock-screen/` | implemented | 0.28.0 | v2. The inline widget shows fuel alone where the line is too short |
| Controls | `widgets/controls/` | implemented | 0.28.0 | v2. Go Home shows no distance. Sortie shows the custom symbol `kestrel.mark` |
| Live Activity and Dynamic Island | `live-activity/ride-activity/` | not started | — | The app already has this, built without a design here |
| Watch Smart Stack widget | `watch/smart-stack-widget/` | not started | — | No Watch widget extension yet |
| Website landing page | `site/landing/` | draft | — | v2, option 2 "Showcase". Built in `site/` (see `docs/SITE.md`), not deployed. The Watch line reads "speed, gear and revs" on the page: the Bike page shows no fuel. Added on the owner's request, outside the mockup: a Home Screen widgets row, the mark without its box in the header and a larger mark above the headline |

## Changes and superseded designs

- Every change to a design adds a line to [`CHANGELOG.md`](CHANGELOG.md): date, surface, change.
- Before replacing a design, move the old `mockup.html`, `spec.md` and `preview.png` into `superseded/YYYY-MM-DD/` inside that design's folder. Never delete them.
- A change to an `approved` or `implemented` design sets its status back to `draft` until the owner approves it again.

## Screens that exist today

Read from the code, for context. They were built from DESIGN.md, without designs in this folder.

| Platform | Screen | Code |
| --- | --- | --- |
| iPhone | Home | `Kestrel/Screens/HomeView.swift` |
| iPhone | Rides and ride detail | `Kestrel/Screens/RidesView.swift`, `RideDetailView.swift` |
| iPhone | Settings | `Kestrel/Screens/SettingsView.swift` |
| iPhone | Developer | `Kestrel/Screens/DeveloperView.swift` |
| iPhone | Navigate tab and turn-by-turn navigation | `Kestrel/Screens/Navigate/` |
| iPhone | Ride screen | `Kestrel/Screens/Ride/RideView.swift` |
| iPhone | Live Activity (lock screen) and Dynamic Island | `KestrelLiveActivity/` |
| iPhone | Home screen widget | `KestrelLiveActivity/HomeWidget.swift`, `KestrelLiveActivity/HomeWidgetView.swift` |
| iPhone | Lock screen widgets | `KestrelLiveActivity/LockScreenWidgets.swift` |
| iPhone | Controls | `KestrelLiveActivity/Controls.swift` |
| Watch | Navigation page | `KestrelWatch Watch App/NavigationPage.swift` |
| Watch | Bike page | `KestrelWatch Watch App/BikePage.swift` |
| Watch | Idle page (also shown after a ride ends) | `KestrelWatch Watch App/IdlePage.swift` |

## Data in the code today

Use these names in "Data bindings". The code is authoritative; check it before relying on this list.

| Type | Available to | Fields |
| --- | --- | --- |
| `WatchState` | Watch app | `mode` (idle, riding, navigating, ended), `bike` (connected, connecting, disconnected), `speedKmh`, `gear`, `rpm`, `rideStart`, `navigation`, `cuesEnabled`, `sentAt` |
| `WatchState.Navigation` | Watch app | `arrow`, `maneuverID`, `distanceToManeuver`, `street`, `instruction`, `arrival`, `remainingDistance`, `status` (onRoute, offRoute, rerouting, rerouteFailed, arrived) |
| `RideActivityAttributes` | Live Activity | `rideStartDate`, `rideKind` (auto, sortie) |
| `RideActivityState` | Live Activity | `mode`, `connection`, `isConnected`, `distance`, `topSpeed`, `timerStart`, `navigation`, `summary` (`distance`, `duration`, `rideID`), `pendingEnd` |
| `RideActivityState.Navigation` | Live Activity | `arrow`, `maneuverIndex`, `distanceToManeuver`, `street`, `arrival`, `remainingDistance`, `status` |
| `BikeTelemetry` | iPhone app | `speedKmh`, `rpm`, `gear`, `odometerKm`, `fuelBars`, `fuelReadAt`, `distanceToEmptyKm`, `topSpeedKmh`, `averageSpeedKmh`, `warningCode`, `ridingMode`, `ridingModeChangedAt` |
| `WidgetSnapshot` | Widgets and controls | parked place, fuel, odometer, this week's distance and rides, pinned places, `recording` (idle, ride, sortie) |
| `Ride` | iPhone app (saved rides) | `kind`, `name`, `startDate`, `endDate`, `distance`, `duration`, `averageSpeed`, `topSpeed`, `best0to60`, `maxRPM`, `maxLean`, `maxGForce`, `altitudeGain`, `maxAltitude`, `averageHeartRate`, `maxHeartRate`, `navigatedTo` |

Home screen widgets, lock screen widgets and controls read only `WidgetSnapshot`. No complication receives any data yet. A design that needs another value marks its bindings with the source field it expects and "new field needed" for delivery to that surface.

## Platform limits

Targets are iOS 26.0 and watchOS 26.0.

| Area | Limit |
| --- | --- |
| Watch complications | WidgetKit accessory families only: circular, rectangular, inline, corner. No custom shapes or sizes. |
| Home screen widgets | System families only. On iPhone: small, medium, large. |
| Lock screen widgets | Accessory families only: circular, rectangular, inline. |
| Watch Smart Stack widget | Uses the rectangular accessory family. |
| Controls | The system draws them from a symbol, a title and a value. A control is a button or a toggle; no custom layout. |
| Widget drawing | WidgetKit renders prepared views from a timeline. No continuous animation and no drawing loop. System timer text and timer progress views update on their own. |
| Widget interaction | Buttons and toggles backed by App Intents, or opening the app. No scrolling, sliding or free gestures. |
| Widget freshness | The system limits how often a widget reloads, so it cannot show live speed or RPM. Exact budget: verify before implementing. |
| Widget and complication colour | The system may tint or desaturate them (lock screen, tinted watch faces, tinted or clear home screens), so meaning must not depend on colour. How each mode renders Bone and the red glow: verify before implementing. |
| Live Activity animation | No continuous animation or arbitrary drawing. Timers update on their own. |
| Live Activity data | Attributes and state together are limited to 4 KB. |
| Live Activity size and lifetime | Lock screen height is capped (about 160 pt) and the activity has a maximum running time: verify both before implementing. |
| Dynamic Island | Compact, minimal and expanded presentations must all be designed. No glow in compact or minimal (DESIGN.md section 12). |
| Live Activity on Watch | The system can show it in the Smart Stack. Layout control there: verify before implementing. |
| Watch appearance | Always dark. In Always On the screen is dimmed and updates less often. Update rate: verify before implementing. |
| Glanceability | Live Activity and Watch screens must read in under a second: large numbers, short labels, few elements. |
