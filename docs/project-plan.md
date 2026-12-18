# Kestrel — Project Plan

Sep 24, 2026 · @Aatish Bagal

## Overview

Kestrel is a native iOS app, with Apple Watch and Live Activity extensions, that replaces the official TVS app for the TVS Apache RTR 200 4V's SmartXonnect cluster.

**Why:** the official app is unreliable. It never reconnects on its own; the rider has to open it and tap Connect every ride. Navigation is tied to MapmyIndia, and the UI is poor.

**Scope:**

- Primary user: the author, on an iPhone.
- Open source, so other RTR owners can build and install it themselves via Xcode. Distribution is planned through TestFlight first, then the App Store.
- Portfolio project: new stack (Swift, SwiftUI, CoreBluetooth, MapKit, ActivityKit, watchOS), real hardware reverse engineering.
- Development is agentic: Claude Code and ChatGPT do most of the implementation and APK analysis; the author directs, reviews and tests on the bike.
- Zero running cost: no backend servers, no paid map APIs.

## Tech stack

Everything is Apple-native; there are no third-party runtime dependencies and no API keys.

| Area | Choice | Notes |
| --- | --- | --- |
| Language / UI | Swift, SwiftUI | Minimum iOS 26 (Liquid Glass APIs; includes the modern SwiftUI Map) |
| Bike connection | CoreBluetooth | Background mode "Uses Bluetooth LE accessories" + state restoration |
| Maps, search, routing | MapKit (`Map`, `MKLocalSearchCompleter`, `MKDirections`) | Free for native apps, no key; automobile routing (no motorcycle mode) |
| Location | CoreLocation | "Always" permission, background location updates during rides |
| Ride storage | SwiftData | Synced to the rider's own iCloud via SwiftData's built-in CloudKit sync (private database, container iCloud.io.aatish.kestrel); works offline; GPX export |
| Lock screen / Dynamic Island | ActivityKit (Live Activities) | Also appears in the Apple Watch Smart Stack on watchOS 11+ |
| Watch app | watchOS + SwiftUI, WatchConnectivity | iPhone owns the bike connection; Watch gets data from the phone |
| Icons | SF Symbols only | Turn arrows, status, UI |
| Voice prompts (optional) | AVSpeechSynthesizer | Through helmet headset |
| Tests / CI | Swift Testing / XCTest, GitHub Actions | Packet encoder, checksum, parser, nav logic |

**Reverse-engineering tools:** nRF Connect (iOS and Android), Android phone with Bluetooth HCI snoop log, `adb`, Wireshark, jadx, Frida (only if needed).

**Agent skills (Claude Code):** install SwiftUI skills so agents use current iOS 26 APIs instead of outdated or invented ones. Candidates: [dpearson2699/swift-ios-skills](https://github.com/dpearson2699/swift-ios-skills) (broad iOS 26 / Swift 6 coverage) and [199-biotechnologies/swiftui-claude-skills](https://github.com/199-biotechnologies/swiftui-claude-skills) (Liquid Glass, verified against Apple docs). Read each `SKILL.md` before installing: skills are third-party instructions, and some bake in opinions (e.g. mandatory haptics on every tap) that conflict with this plan.

**iCloud sync rules** (SwiftData + CloudKit):

- Every model property is optional or has a default value; every relationship is optional.
- No `@Attribute(.unique)`: CloudKit can't enforce it. Use a UUID `id` and handle duplicates in code.
- Ride samples (speed, RPM, gear, lean, heart rate, GPS) are stored as one compressed `Data` blob per ride with `@Attribute(.externalStorage)`, not one row per sample. This keeps sync fast and stays well inside iCloud limits.
- Before relying on it daily, deploy the schema to CloudKit's production environment in the CloudKit Console, and set the app's iCloud environment to Production; Xcode builds default to the development environment, which can be reset.
- Other builders use their own container ID (`iCloud.<their domain>.kestrel`); the README explains the swap.

**Identifiers** (reverse of the author's domain, aatish.io):

| Target | Bundle ID |
| --- | --- |
| iPhone app | `io.aatish.kestrel` |
| Watch app | `io.aatish.kestrel.watchkitapp` |
| Widgets and Live Activity extension | `io.aatish.kestrel.widgets` |
| App Group (shared data between app, widgets, Watch) | `group.io.aatish.kestrel` |
| Background-restoration ID for Bluetooth | `io.aatish.kestrel.bluetooth` |

**Hardware needed:** the bike, the iPhone, the Android phone (for captures), a Mac with Xcode (required for any iOS build).

## Features

The MVP is reliable auto-connect plus turn-by-turn on the cluster; everything else layers on top.

| Feature | Phase | Details |
| --- | --- | --- |
| Auto-connect | MVP | Connects when the ignition turns on, phone in pocket, no taps |
| Live bike data | MVP | Speed, RPM, gear (as seen in the official app); more if captures reveal unused data |
| Navigation to cluster | MVP | MapKit route, own guidance engine, turn arrow + distance + street name sent to the cluster |
| In-app navigation map | MVP | Follow camera with heading and tilt, zoom-in before turns |
| Phone status to cluster | MVP | Time, date, battery, signal, network type |
| Call and SMS alerts | Phase 2 | Caller name on cluster (iOS limits which notifications an app can read; see Open questions) |
| Ride recording | Phase 2 | GPS track, distance, duration, speeds, map replay, GPX export |
| Parked location | Phase 2 | Saved automatically when the bike disconnects |
| Live Activity | Phase 2 | Next turn and distance on lock screen and Dynamic Island |
| Apple Watch app | Phase 3 | Haptic turn cues, ride stats, parked location |
| Mock bike mode | From day 1 | Fake data source so UI can be built and demoed without the bike |
| Developer screen | From day 1 | Raw packet log, manual packet sender for display experiments |

**Ride types:**

- **Rides (auto-detected):** recording starts on its own when the bike is connected and GPS shows the phone moving (above \~10 km/h for \~30 s, to skip walking the bike out of the parking), and ends a couple of minutes after the bike disconnects or stops moving. Can be switched off in Settings.
- **Sorties (manual):** started with the Start sortie button, with or without navigation; replaces the official app's "Tours". Shown in their own section in Rides, with a red glow.

**Pinned places:** a Places section inside the Navigate tab, with a map, the automatically saved parked location, and places the rider pins (Home, Work, anything). Each has a Go button that starts navigation. Pin by button (current location) or long-press on the map. Stored in iCloud with rides. Home shows the parked spot and the first pins.

**Open questions:**

- [ ] Which ride data the official app records (author to list from the TVS app).
- [ ] Can iOS relay call alerts to the cluster? Incoming calls can be detected with CallKit's `CXCallObserver` (no caller name). SMS and WhatsApp content is not readable by third-party iOS apps. Check whether the cluster pairs with iOS directly for notifications (ANCS).

## Apple Watch while riding

The Watch is a haptic co-pilot first and a screen second: a glance of under a second, no taps needed with gloves on.

| Feature | What it shows or does | Priority |
| --- | --- | --- |
| Haptic turn cues | Distinct patterns for left and right; one cue at \~300 m, another at the turn | High |
| Next turn | SF Symbol arrow, distance, street name | High |
| Trip progress | ETA, remaining distance | High |
| Speed | Large numeral, from the bike | High |
| Bike connection | Text only (Connected / Disconnected); haptic if the bike disconnects mid-ride | Medium |
| RPM and gear | Current gear and RPM arc | Medium |
| Ride stats | Duration, distance, average speed, current heart rate | Medium |
| Parked location | Compass arrow and distance to the bike, after the ride | Medium |
| Ride summary | Distance, time, top speed, when the bike turns off | Medium |
| Complications | Parked location, last ride | Low |

**Already handled by watchOS, not us:** caller ID and call answer/decline, media controls (Now Playing), notifications. The navigation Live Activity also appears in the Smart Stack on its own.

**How it stays alive:** watchOS suspends normal apps when the wrist drops. During a ride the Watch app runs an `HKWorkoutSession` (activity type `.other`) so it stays active, can play haptics and shows data in Always-On mode; the workout is discarded, not saved to Health, unless the rider opts in. Heart rate becomes available as a bonus stat.

**Interaction:** the Watch app starts and stops automatically with the ride (phone tells it via WatchConnectivity). Double Tap (Series 9 / Ultra 2 and later) repeats the current instruction; the Digital Crown switches between the Navigation, Bike and Stats pages. Always-On shows a dimmed version with the arrow and distance only.

## Architecture

The UI never talks to Bluetooth directly; it talks to a `BikeService` protocol with a mock and a real implementation.

```mermaid
flowchart TD
    UI[SwiftUI screens] --> BS[BikeService protocol]
    UI --> NAV[Navigation engine]
    BS --> MOCK[MockBikeService<br/>fake data]
    BS --> BLE[BLEBikeService<br/>CoreBluetooth]
    NAV --> MK[MapKit routes]
    NAV --> ENC[Cluster encoder]
    ENC --> BLE
    BLE --> PKT[Packet codec<br/>framing, checksum, handshake]
    UI --> LA[Live Activity]
    UI --> SNAP[Widget snapshot<br/>App Group file]
    SNAP --> WID[Widgets and controls]
    UI --> WC[Watch via WatchConnectivity]
```

Modules, as Swift packages inside one Xcode workspace:

- **BikeProtocol**: pure Swift, no iOS imports. Packet building, parsing, checksum, handshake crypto. Fully unit-tested with captured real packets.
- **BikeKit**: `BikeService` protocol, `MockBikeService`, `BLEBikeService`, connection state machine.
- **NavKit**: route following, off-route detection, distance to next maneuver, turn-type inference from route geometry, maneuver-to-arrow mapping.
- **FuelKit**: pure Swift. Fuel economy, range, service schedule, costs, document expiry, reminder planning, and CSV import and export.
- **RideActivity**: shared by the app and the widgets extension. Live Activity attributes and state, the widget snapshot with its file store and 30-second limit, and the text each widget and control shows.
- **App, LiveActivity, Watch** targets on top.

**Auto-connect design (iOS):**

1. Save the bike's peripheral identifier after the first connection.
2. On launch, `retrievePeripherals(withIdentifiers:)` and call `connect()`. iOS keeps this request pending with no timeout, even while the app is suspended.
3. Background mode "Uses Bluetooth LE accessories" wakes the app on connect; do the handshake immediately.
4. `CBCentralManagerOptionRestoreIdentifierKey` + `willRestoreState` so iOS relaunches the app if it was killed for memory.
5. Known limits: force-quitting from the app switcher stops it; open the app once after a phone restart.

**Navigation engine:** request a route once, then track progress locally with CoreLocation. Re-request only when off-route (MapKit throttles directions requests). Send the cluster packet on a fixed interval (Jupiter uses every 1.5 s).

**Route provider:** routes come through a `RouteProvider` protocol. `AppleRouteProvider` (MapKit) is the default; a Mapbox (rider's own key) or OpenStreetMap provider can be added later without touching the guidance engine or cluster encoder. Apple Maps routing is confirmed good enough for the author's regular routes.

## Bike protocol

The starting hypothesis is that the RTR uses the same TVS protocol family documented for the Jupiter in [JupiterRideCompanion](https://github.com/overclock98/JupiterRideCompanion/blob/main/REVERSE_ENGINEERING_REPORT.md); every item below must be confirmed on the RTR.

| Item | Jupiter value | RTR status |
| --- | --- | --- |
| Service UUID | `5456534D-5647-5341-5342-454E544F5251` (ASCII "TVSMVGSASBENTORQ") | Not used: the RTR exposes service 5500 (the N112 family, see `docs/PROTOCOL.md`) |
| Write characteristic | `00005352-0000-1000-8000-00805f9b34fb` | Not used: the RTR takes writes on 5502 |
| Notify characteristic | `00005354-0000-1000-8000-00805f9b34fb` | Not used: the RTR notifies on 5501 |
| Handshake | Bike sends `9A F2` + 16 random bytes; app replies `9A F1` with AES-128-CTR-derived bytes (key in the Jupiter report) | None seen: the RTR sent nothing before START and no challenge at any point |
| Framing | Start `0x5B`, data ID, payload, checksum, end `0xFF` (20 bytes) | Not used: RTR records are a tag byte and fixed-length fields, with no start or end byte |
| Checksum | 255 − (sum of bytes 0–17 mod 256) | None in the RTR's records |
| Phone status (`0x4A`) | Signal/battery bars, temperature, time, network type (byte 11, `0x04` = 4G), date | To check |
| Navigation (`0x5A 0x4E`) | Distance to turn, ETA, remaining distance, pictogram ID, text rows | To check |
| Text (`0x4F`, `0x4C`, `0x63`) | Up to 17 characters per row | To check |
| Telemetry (`0x10`, `0x11`, `0x19`) | Odometer, fuel bars, service, economy, distance to empty | The RTR sends odometer, fuel bars and service records as N112 records; it never sends distance to empty |

The Jupiter report is partly AI-written and ships no source code. Treat it as leads; our own captures are the source of truth. The first on-bike capture shows the RTR does send fuel bars (1 to 8) and service records, but never distance to empty, which it neither shows nor calculates (see `docs/PROTOCOL.md`). Anything extra found in captures is a bonus.

**Verification order:**

1. nRF Connect: does the RTR expose the same service and characteristics?
2. Subscribe to the notify characteristic with ignition on: are packets `5B…FF` framed? Is there a `9A F2` challenge?
3. HCI snoop capture of the official TVS app on Android: connect, navigate, receive a call, end a ride. Compare against the table.
4. Replay one navigation packet from nRF Connect. An arrow on the cluster confirms the format.

## Cluster display investigation

The display is most likely a fixed set of built-in icons plus a small free-text area; the phone sends codes and characters, not images. On the Jupiter, the phone picks an arrow by ID and sends at most 17 characters per text row. Cluster firmware can't be changed from the phone, so anything without a built-in icon can't be drawn.

**Test 1: what icons exist.** Using the developer screen, send the navigation packet with pictogram ID 0, 1, 2 … 255, holding each for a few seconds. Film the cluster. Result: a complete table of arrow IDs, including any the official app never uses.

**Test 2: text limits.** Send text rows of increasing length, lowercase, digits, symbols, Hindi characters. Result: character set and row length.

**Test 3: the 5G question.** The cluster shows 4G on LTE but nothing on 5G. The network type is a value the app sends (Jupiter byte 11, `0x04` = 4G), so there are two possible causes:

| Cause | How the test shows it | Fix |
| --- | --- | --- |
| App bug: official app has no code for 5G and sends 0 or an unknown value | Some byte value makes the cluster show "5G" | Send that value when iOS reports 5G |
| Firmware limit: cluster has no 5G icon | No value from 0–255 shows 5G | Send the 4G code on 5G, so the indicator isn't blank |

Steps:

1. Capture the official app's status packet while the phone is on 5G. Note the network byte.
2. From the developer screen, send the status packet with the network byte set to each value 0–255 (checksum recalculated). Film the cluster.
3. In our app, read the network type with `CTTelephonyNetworkInfo().serviceCurrentRadioAccessTechnology`. `CTRadioAccessTechnologyNR` and `CTRadioAccessTechnologyNRNSA` mean 5G.

Either outcome is a good write-up for the README: it answers a question other owners have noticed.

## Reverse engineering workflow

Agents do the analysis on files; the author does everything that touches the bike or the phone.

| Step | Who | Output |
| --- | --- | --- |
| Pull the official TVS Connect APK from the Android phone (`adb shell pm path`, `adb pull`) | Author | `tvs-connect.apk` (kept out of the repo) |
| Decompile with jadx; identify framework (native, Flutter, React Native) | Agent | Notes on app structure |
| Find BLE UUIDs, packet builders, handshake, checksum, maneuver mapping, network-type mapping | Agent | Draft protocol notes with code locations |
| List every screen (manifest) and feature (strings) | Agent | Feature inventory |
| Find ride data models | Agent | List of recorded ride fields |
| Capture HCI snoop logs for each scenario | Author | `.btsnoop` files, one per scenario |
| Decode captures in Wireshark / with a Python script | Agent | Annotated packet tables |
| Confirm on the bike (nRF Connect replay, developer screen) | Author | Verified protocol table |
| Write `docs/PROTOCOL.md` in own words | Agent + author review | Public protocol doc |

**Rules for agents:**

- Never commit decompiled TVS code, TVS assets, or keys to the repo. Keep them in a git-ignored `re/` folder.
- Every protocol claim cites a capture file or a code location.
- Captured packets become unit-test fixtures (strip anything personal, like the phone number or VIN).

The iOS TVS app can't be decompiled without a jailbroken iPhone (App Store encryption); the Android APK is the reference.

## UI style

Dark-first native SwiftUI using iOS 26's Liquid Glass design, standard Apple components and SF Symbols only; Dribbble is for mood and layout inspiration, not custom widgets. Sticking to system components means each iOS update restyles the app automatically.

**Fixed decisions:**

- Dark mode by default: `.preferredColorScheme(.dark)` at the app root, with a setting to follow the system instead.
- Liquid Glass from system components: `TabView`, `NavigationStack` toolbars, sheets and menus get glass automatically when built with Xcode 26.
- Custom glass only where needed: `.glassEffect()` on floating controls (e.g. the navigation panel over the map), grouped in a `GlassEffectContainer`; `.buttonStyle(.glass)` and `.glassProminent` for buttons.
- Glass is for the controls layer, never for content (ride lists, stats) and never glass on glass.
- Tab bar shrinks on scroll (`.tabBarMinimizeBehavior(.onScrollDown)`); the ride-recording status can sit above it via `.tabViewBottomAccessory`.
- SF Symbols for every icon, including turn arrows (`arrow.turn.up.left`, `arrow.turn.up.right`, `arrow.uturn.left`, roundabout symbols).
- Fonts: Panchang for titles and big numbers, SF Pro for everything else; Dynamic Type supported. Full rules in DESIGN.md.
- Glanceable ride screens: large numerals, high contrast, big tap targets (gloves).
- No TVS logos or imagery in the repo (a single accent colour is fine).

**Colours:**

- Bone `#DAD8D4`, a warm off-white, replaces plain white everywhere the app controls: all text, icons, chart lines, the app tint (`AccentColor`) and the light boxes. Defined once as a `Bone` colour asset. Contrast: 14.8:1 on black, 12:1 on the dark boxes. System-drawn parts (toggle knobs, keyboard, alerts, share sheet) stay Apple's white.
- Secondary text: Bone at 60% opacity.
- Light boxes: Bone fill with black text, for the main action on a screen (Start sortie, Navigate, Pin current location).
- Red `#D02830` (the bike's stripe red) is used **only** as a soft glow inside boxes: a radial gradient or a blurred shape clipped to the box, one or two boxes per screen. Never as text, icons, buttons, borders or chart lines. In the second colour theme, Slate, the same glows are slate; the fixed reds stay red (DESIGN.md 2, Themes).
- Background: pure black (`Color(.systemBackground)` in dark mode). Dark boxes: `.secondarySystemBackground` (#1C1C1E). Chips inside boxes: `.tertiarySystemBackground` (#2C2C2E).
- Connection status is plain text, "Connected" or "Disconnected"; no coloured or pulsing dots anywhere.

**Components:** only what SwiftUI provides. No custom controls or hand-made glass; `Gauge` for speed and RPM, Swift Charts for all charts, standard `List`, `Form`, `Section`, `LabeledContent`, `ContentUnavailableView` for empty states.

**Box style** (styling on SwiftUI's own views, no custom components):

- Big boxes: `RoundedRectangle(cornerRadius: 28, style: .continuous)` fills. No borders, strokes or dividers anywhere; separate rows with spacing instead (`.listRowSeparator(.hidden)` where a `List` is used).
- Red glow: a `RadialGradient` from `#D02830` at \~40% opacity to clear, drawn as the box's background and clipped to its shape.

**Fonts:** Panchang (Indian Type Foundry, free on Fontshare) for screen titles and the big numbers inside boxes; SF Pro for everything else. Panchang's free licence allows use inside an app but doesn't clearly allow publishing the font files in a public repo, so the font files are git-ignored and the README tells builders to download them from Fontshare. If the files are missing, the app falls back to SF Pro with `.fontWidth(.expanded)`, which has a similar wide look. Load with `Font.custom(_:size:relativeTo:)` so it scales with Dynamic Type.

**To decide:**

- [ ] App name: Kestrel (decided)
- [ ] Dribbble references (add links here)
- [ ] Home layout: card grid vs single hero card

## Screens and flow

Four tabs (Home, Rides, Settings, Garage) plus Navigate as iOS 26's separated search tab, which also holds Places, a one-time setup flow, and a ride flow that runs itself: bike connected and moving starts recording, bike off ends it. Visual rules for every screen are in DESIGN.md.

```mermaid
flowchart TD
    L[Launch] --> Q{Bike paired?}
    Q -- No --> S[Setup flow]
    Q -- Yes --> H[Home]
    S --> H
    H --> R[Rides]
    H --> N[Navigate]
    H --> T[Settings]
    H --> G[Garage<br/>fuel, service,<br/>documents, costs]
    B[Bike turns on] --> LR[Ride recording<br/>+ Live Activity]
    N --> NV[Navigation screen]
    NV --> LR
    LR --> E[Bike turns off]
    E --> SUM[Ride summary<br/>notification]
    SUM --> RD[Ride detail]
    R --> RD
```

Recording starts from the bike, not a button; navigation only adds turn-by-turn on top of a ride already being recorded.

**Setup flow (first launch only):**

1. Welcome: one line on what the app does.
2. Permissions, one screen each with the reason: Bluetooth, Location (Always), Notifications, Motion.
3. Pair bike: "Turn the ignition on"; scan, show the found bike, connect. On a new bond iOS asks for the number shown on the bike's display in its own pop-up; the app adds no pairing screen. Clear error states (not found, pairing not completed).
4. Bike photo: pick from Photos, background removed automatically; skippable.
5. Done: lands on Home.

**Screens:**

| Screen | Shows | Actions |
| --- | --- | --- |
| Home (parked) | Status text (Connected / Disconnected / Bluetooth is off / No bike paired yet); bike box; fuel gauge; range and efficiency; pinned places with the parked spot first; Start sortie light box; lifetime boxes: total rides, distance, top speed, time | Open last ride; walking directions to the bike; open lifetime stats |
| Home (riding) | Same screen, top card becomes live: speed, gear, RPM, heart rate, ride time, distance | Start navigation; end ride manually |
| Lifetime stats | Total distance, rides, total time, average speed, top speed, best 0–60, gear shift pattern across all rides (speed / RPM toggle) | View all rides |
| Navigate: search | Full-screen map, glass search field, saved places (Home, Work), recents | Search, pick a result or a pin on the map |
| Navigate: route preview | Route on map, ETA, distance, arrival time; toggles for avoid tolls / highways | Start |
| Navigation | Glass maneuver banner on top (SF Symbol arrow, distance, street); map follows with heading and tilt; glass bottom panel (arrival time, remaining time and distance) | End, mute voice, recenter, overview |
| Rides | List grouped by month; two sections, Sorties (manual) and Auto-detected; each row: name, date, distance, duration, small route thumbnail | Open, swipe to share or delete |
| Ride detail | Map track coloured by speed; stats grid (distance, duration, avg speed, top speed, best 0–60, max RPM, max lean, max g-force, altitude, average and max heart rate); speed / RPM / lean / heart rate charts with a scrubber synced to a marker on the map; gear shift pattern chart | Rename, share (image or GPX), delete |
| Garage | The bike with its last odometer; boxes for fuel, service, documents and costs | Open the fuel and service log, documents (add, scan, renew), costs |
| Settings | Bike (name, photo, re-pair, forget); Navigation (voice, units, avoid tolls/highways); Recording (phone-mounted toggle for lean and g-force, calibration); Watch; Appearance (dark / follow system); Developer; About and licenses | — |
| Developer | Live packet log, manual packet sender, cluster tests (arrow IDs, network byte, text) | Export capture |

Lean and g-force are shown only for rides where "phone mounted" was on; otherwise those tiles are hidden, not zero.

## Live Activity

One Live Activity per ride, with two modes: Riding (no destination) and Navigating. It starts when a ride starts (auto-detected or a sortie) and ends with a short summary when the ride ends.

| Surface | Riding | Navigating |
| --- | --- | --- |
| Lock screen | Connection status text, ride timer, distance, top speed so far | Large turn arrow, distance to turn, street name; bottom row: arrival time, remaining distance |
| Dynamic Island, compact | Leading: `motorcycle` symbol; trailing: ride timer | Leading: turn arrow; trailing: distance to turn |
| Dynamic Island, minimal | `motorcycle` symbol | Turn arrow |
| Dynamic Island, expanded | Timer, distance, top speed; End ride button | Arrow, distance, street; arrival time; End navigation button |
| Apple Watch Smart Stack | Shown automatically (watchOS 11+) | Shown automatically |
| After the ride | "Ride ended · 10.3 km · 32m 59s", stays a few minutes, tap opens ride detail | Same |

**Update rules:**

- The ride timer uses `Text(timerInterval:)`, which ticks on its own with no updates from the app.
- Distance to turn updates at thresholds (every 100 m when far, every 25 m inside 200 m), and on each new maneuver; not every second. iOS limits how often Live Activities refresh.
- Riding-mode stats refresh about every 30 s.
- Buttons use App Intents (`LiveActivityIntent`), so ending a ride or navigation works from the lock screen without opening the app.
- Live speed, RPM and gear are left out: they change too fast for a Live Activity and the cluster already shows them.
- A Live Activity cannot start from the background: iOS allows that only while the app is on screen, or through a server push, which is not planned. An auto-detected ride that starts with the phone in a pocket gets its Live Activity when Kestrel is next opened. A local notification is added instead: "Ride recorded" when the ride has been saved, which opens the ride (10.1, `docs/SCREENS_AND_DATA.md` 3.17).

## Widgets and controls

Built in 7.2. One home screen widget, four lock screen widgets and four controls, from the designs in `docs/design/widgets/`. They replace the first plan (Parked bike, Riding stats and Navigate Home).

| Item | Where | Shows or does |
| --- | --- | --- |
| Kestrel | Home screen (small, medium, large), matching the app's theme or fixed to Red glow or Slate | Where the bike is parked, fuel, Start or End sortie, Directions; large adds a map, the odometer and this week's distance and rides |
| Parked, Sortie, Directions | Lock screen (rectangular and two circular) | Parked place, sortie button inside a fuel ring, walking directions |
| Inline | Lock screen, beside the date | Place and fuel, or fuel alone where the line is too short |
| Go Home | Control Center, lock screen, Action button | Opens Kestrel with the route to Home, or to another pinned place chosen in its settings |
| Sortie | Same | Starts and ends a sortie without opening the app |
| Parked bike | Same | Walking directions to the bike in Apple Maps |
| Pin here | Same | Saves the current location to Places as "Dropped pin" |

**How they work:**

- **Snapshot:** widgets and controls never talk to the bike or open the ride store. The app writes one small file, the widget snapshot, to the App Group container: parked place, fuel, odometer, this week's totals, pinned places, whether a ride is recording and the app's colour theme. It is written only when something changed and at most once every 30 seconds, so a widget can be up to 30 seconds behind. There are two exceptions: a theme switch is written at once, and when iOS is about to suspend the app with a change still waiting, the change is written early.
- **Privacy:** the snapshot holds the parked location and the pinned places, so it stays in that container. It is never logged, exported or sent anywhere. Clearing the parked location removes it from the snapshot and deletes the cached map image.
- **No dates or times** on any widget or control.
- **Intents:** the buttons and controls are App Intents that run in the app. Starting a sortie during an auto-detected ride turns that ride into the sortie.
- **Live Activity:** a sortie started while the app is in the background can be refused a Live Activity by iOS. The recording does not depend on it.
- **Lock screen buttons:** if iOS opens the app instead of running the button, the widget's link asks the app for the same action.

**Verified in the Simulator:** every size and style, tinted icons, starting and ending a sortie from the home screen with the app closed, ending one from the lock screen control, saving a pin from Control Center, and opening Apple Maps from Directions.

**Not verified on a phone yet:** widget sizes on other phones, starting a sortie without the app opening, the lock screen buttons, the light button in tinted mode, the controls on the Action button, and the map drawn by the timeline.

**Skipped:** a bike status widget, because the connection only matters while riding and the Live Activity shows it then.

## Ride data and bike photo

The official app records 13 data points per ride, plus lifetime totals; the bike supplies speed, RPM and gear, and the phone supplies route, lean, g-force and altitude. Sources below are from the app's own disclaimer plus inference; items marked "verify" need a capture to confirm.

**Per ride (Tour detail and Tour Analysis screens):**

| Data point | Shown as | Source |
| --- | --- | --- |
| Route | Map track with start and end markers | Phone GPS |
| Name | "Ride 07:04 PM" by default, editable | App |
| Date and start time | 24th September, 08:50 AM | App |
| Distance | 10.3 km | Bike odometer or GPS (verify) |
| Duration | 32m 59s | App |
| Top speed | 74 km/h, circular gauge | Bike (verify) |
| Best 0–60 | 9.9 s | Computed from speed |
| Max RPM | 5000 | Bike |
| Max lean angle | −19° | Phone motion sensors (app disclaimer) |
| Max g-force | 1.11 g | Phone motion sensors (app disclaimer) |
| Altitude | Cut off in screenshot | Phone GPS / barometer (verify) |
| Lean, RPM, speed over distance | Three stacked line charts with a scrubber synced to the map | Mixed, as above |
| Gear shift pattern | Shift speed or shift RPM per gear 1–5 (toggle) | Bike gear + speed/RPM (verify gear is sent, not inferred) |

**Lifetime totals (Home card and Ride Details overview):**

| Data point | Example |
| --- | --- |
| Total rides | 21 (19 rides + 2 tours) |
| Total distance | 194.5 km |
| Total time | 13:57:18 |
| Average speed | 26 km/h |
| Top speed | 74 km/h |
| Best 0–60 | 9.9 s |
| Gear shift pattern, all rides | Average shift RPM per gear |

**Other things the app has:**

- **Rides vs Tours:** a Tour is a ride started with navigation ("Tour now"); a Ride is recorded automatically. Both have share and delete.
- **Last Parked** location.
- **SOS button and crash alert**, crash detection from phone sensors.
- **Notifications**, a **bike selector** (multiple vehicles), **Community** and **Shop** tabs. Community and Shop are TVS services; out of scope for us.

**Implications for our app:**

- The RTR streams more than the Jupiter: speed, RPM and gear. These need to be found in captures (the Jupiter report doesn't list them).
- Lean angle and g-force use CoreMotion. They only mean something if the phone is fixed to the bike (mount or tank bag); in a pocket, they're noise. Add a "phone mounted" toggle and a calibration step at ride start.
- Record a time series (1–10 Hz) per ride, not only maxima, so the analysis charts, scrubber and gear-shift chart work. Use Swift Charts for these. Heart rate from the Apple Watch (workout session, a sample every few seconds) is stored as another series when the Watch is worn: average and max per ride, plus a chart.
- Crash alert and SOS are out of scope: the author's iPhone and Apple Watch provide crash and fall detection natively.

**Bike photo:** the app lets each rider pick their own bike image (Photos picker, background removed automatically on device with Vision's VNGenerateForegroundInstanceMaskRequest, saved as a transparent PNG). The repo ships a neutral SF Symbol placeholder (`motorcycle`). A TVS website image is fine on your own device but stays out of the repo: add it locally as a git-ignored asset, not a committed one.

## Roadmap and repo

Work runs in two parallel tracks, UI and protocol, that meet at milestone 4.

| # | Milestone | Track | Done when |
| --- | --- | --- | --- |
| 1 | Xcode project, modules, mock bike, CI | UI | App runs on iPhone with fake data; tests run on push |
| 2 | Home, Rides, Settings screens | UI | All screens built against the mock |
| 3 | Protocol confirmed on RTR | Protocol | Verified protocol table, arrow and 5G tests done |
| 4 | Real Bluetooth + auto-connect | Both | Bike connects on ignition with phone in pocket |
| 5 | Navigation engine + cluster arrows | Both | A real ride navigated using the cluster only |
| 6 | Ride recording, parked location | UI | Rides saved and replayable |
| 7 | Live Activity | UI | Next turn on lock screen and Dynamic Island |
| 8 | Watch app | UI | Haptic turn cues on the wrist |
| 9 | Production readiness | UI | Development tools hidden by default; demo mode for people without the bike; onboarding, privacy manifest and release checklist done |

**Milestone 2 notes, Home and colour themes (2.8, built):**

- Home runs bike box, fuel gauge, Range and Efficiency, Pinned, Start sortie, Lifetime. Range and Efficiency come from the fill-ups with the Fuel log's own calculations; the bike sends neither.
- Two colour themes, Red (default) and Slate, which change only the colour of the glows. The theme is switched by pulling Home past its end until the Kestrel mark is fully open; there is no row in Settings.
- The home screen widget and the Live Activity follow the theme. The Watch receives it, but has no glow to change yet.
- The shared ride image carries the Kestrel mark instead of a line of text.
- Still to check on a phone: how far the pull feels, the haptics, and the Slate glow outdoors.

**Milestone 9 notes, production readiness (started):**

- 9.1 Developer mode: development tools and demo data are hidden unless Developer mode is turned on (seven taps on the version row in About). Without it the bike source is always the real bike and Kestrel shows the real Bluetooth and pairing states instead of demo data. Details in `docs/SCREENS_AND_DATA.md` 3.9.2.
- 9.2 Ride log export: each ride as CSV (one row per sample: time, position, speeds, RPM, gear, riding mode, heart rate and the phone sensors) and JSON (summary, mode changes, compact samples, heart rate), next to the unchanged GPX on the ride detail menu; Export all rides in Settings builds one zip of every ride's CSV, JSON and GPX with a README. Nothing about the bike's identity or the rider is exported. Formats in `docs/EXPORT.md`; the formatters are in FuelKit (`RideLog/`), so the Xcode project gains no new package reference.
- 9.4 Landscape ride dashboard (built): the ride screen has a landscape layout for a phone on a handlebar mount, with the speed, tachometer, gear, riding mode, fuel, time and distance, and the next turn while navigating. A tap shows Minimise and Slide to end ride for a few seconds. The screen stays on during a ride and the dashboard slows down on a hot phone. Every other screen stays portrait until it has a landscape design. The iPad is not supported. Heart rate has a place in the layout but nothing supplies it during a ride yet. Design in `docs/design/app/ride-dashboard-landscape/`.
- 9.5 Demo mode (built): Try without a bike shows the whole app with a simulated bike and invented sample data, for testers and App Review. It runs on its own services: an in-memory store without iCloud, its own settings, no Bluetooth, and no widgets, notifications, Live Activities or Watch. It is separate from Developer mode: demo mode is for everyone and cannot reach the rider's records, while Developer mode's mock bike is a development tool that runs on the rider's own store. Details in `docs/SCREENS_AND_DATA.md` 3.9.3, reviewer text in `docs/app-review-notes.md`.
- S.1 Website (built, not deployed): one static landing page for kestrel.aatish.io in `site/`, served by Cloudflare Pages from `main` with no build step. No analytics, cookies or third-party scripts; the only outside request is the Fontshare stylesheet. Its copy follows the README. Update steps, checks and the Cloudflare setup in `docs/SITE.md`, design in `docs/design/site/landing/`.
- Release path: TestFlight first, then the App Store. Both need demo mode, because testers and reviewers have no bike. The submission steps are 9.3.
- Later: first-run onboarding, privacy manifest, App Store text and a release checklist.

**Milestone 6 notes, fuel log:**

- Fill-ups hold date, litres, total cost (price per litre is derived), odometer, full or partial, missed previous fill-up, brand and notes. No location is stored. They are synced to the rider's private iCloud with the rides.
- The range is computed, because the bike sends no range and no litres: only fuel bars. It uses the economy over all valid tanks and the distance since the last full fill, from the bike's odometer or else from recorded rides. Partial fills since then are not counted.
- Tank capacity defaults to 12 L. The reserve is not known, so it is an optional setting with no assumed value.
- The odometer on a new fill-up comes from the last value the bike sent, or the last fill-up plus recorded rides, and can always be typed.
- Export: a CSV of all fields, and a Fuelly CSV whose columns are not verified against Fuelly's import page.
- Calculations and CSV writing are in the FuelKit package.
- Service log (6.6): service entries hold date, odometer, one or more service names (presets for this oil-cooled bike, so no coolant, plus the rider's own) with one shared total cost, and notes. Intervals per service, in km and months, both optional and with no defaults; "Last done", "Next due" and a Due soon or Overdue chip from the current odometer (the bike's last value, else the highest in any record).
- Costs: total spent on fuel, service and documents, this year, cost per km over the odometer span of all records, and the split between them, on both segments of the Fuel log and on the Garage's Costs screen.
- Service export: a CSV with every field, names joined by semicolons.
- Import: fill-ups and service entries from another app's CSV export or Kestrel's own, with a column mapping step, unit and format options, duplicate skipping, a preview and undo per import. Details in `docs/IMPORT.md`. The service and import logic is in FuelKit (`Service/` and `Import/`), not a separate package, so the Xcode project gains no new package reference.

**Milestone 6 notes, Garage (6.7, built):**

- A Garage tab holds the bike's fuel, service, documents and costs. The fuel gauge on Home opens its Fuel log.
- Documents: PUC and insurance are built in, anything else has the rider's own name. Each has an expiry date and optionally an issue date, number, provider, cost and notes. Kestrel has no default validity periods and no legal rules. Renewing adds a new document and archives the old one.
- Scans (camera, photo or PDF) are stored with the document and sync to the rider's private iCloud. They are shown only after Face ID, Touch ID or the passcode, unless that is turned off in Settings. They are never read by Kestrel and never exported.
- Reminders are local notifications at 9:00: 30, 7 and 1 days before a document expires and on the day, and 7 days before a service is due by date. A service due by distance is announced once when it becomes due soon and once when overdue, from the odometer the app already stores. At most 48 are handed to iOS at a time, the nearest first.
- Service reminders use only the rider's intervals and entries. The bike's own service data is still to be decoded and is not used.
- Ready for more than one bike: `Bike` has an id, and fill-ups, service entries, intervals, documents, rides and places carry an optional `bikeID`. Nil means the first bike. There is no bike selection and nothing is filtered by it yet. Details in `docs/SCREENS_AND_DATA.md` 2.
- New screens adapt to landscape and to large text (DESIGN.md 3, Adaptive layout), but since 9.4 only the ride screen rotates. Still to be designed in landscape: Home, Rides, ride detail, Navigate, Settings and the Fuel log.

**Installing on iPhone (until the App Store release):**

- Personal: build and run from Xcode with the paid developer account; enable Developer Mode on the iPhone; builds last one year.
- Friends: TestFlight internal testing (no review, builds expire after 90 days) or Ad Hoc builds (up to 100 registered iPhones per year).
- Other RTR owners: clone the repo, set their own signing team in Xcode, build.

**Repo hygiene:**

- Repo name: `kestrel-rtr` (the RTR part only signals compatibility; the app's display name stays Kestrel). License: MIT or Apache 2.0.
- README: demo video of the cluster, setup steps, "not affiliated with TVS Motor Company" disclaimer.
- `docs/PROTOCOL.md` in our own words; no decompiled code, TVS assets or extracted keys committed (the handshake key is loaded from a git-ignored config file).
- `.gitignore` covers `re/`, captures with personal data, and signing files.
- GitHub secret scanning on.

## Future ideas

These depend on how often the bike actually sends speed, RPM and gear; revisit once captures show the real data stream.

- **Rev-matching precision:** on each downshift, compare the RPM blip against the RPM the new gear needs at the current speed (speed × gear ratio). Score each shift and show the trend over rides. Needs RPM at roughly 10 Hz or faster.
- **Shift quality:** shift RPM consistency per gear, early / late shifts, time spent in each gear.
- **Launch analysis:** 0–60 broken down by gear, with the RPM at each shift.
- **Cornering:** lean angle against speed per corner (phone-mounted rides only).
- **Effort:** heart rate against riding intensity across a ride.
- **Unused bike data:** anything extra found in captures (e.g. engine temperature, riding mode) gets its own tiles and charts.

**Fuel log:** built, with the service log, costs and CSV import; with documents and reminders; see the milestone 6 notes under Roadmap and repo. Still open: economy compared by RPM; the bike's own service data; choosing between bikes.
