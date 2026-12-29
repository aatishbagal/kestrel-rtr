# Kestrel — Screens, Data and Features

This document replaces the screenshots and mockups that can't be attached. It describes, in text:

1. What the official TVS app shows (from the author's screenshots), with every data point.
2. Kestrel's data model derived from it.
3. Every Kestrel screen, box by box, as designed in the mockups.
4. The feature list with phases.
5. Reference material on the bike protocol.

Visual rules (colours, fonts, box types, haptics) live in `DESIGN.md`. Architecture, stack and roadmap live in the project plan. Where anything here conflicts with `DESIGN.md`, `DESIGN.md` wins.

Terms used below:
- **Dark box**: `Box` fill (#1C1C1E), Bone text.
- **Glow box**: dark box with a soft red (#D02830) radial glow inside.
- **Light box**: Bone fill (#DAD8D4), black text; the main action on a screen.
- **Chip**: small `BoxRaised` (#2C2C2E) tile inside a box.
- **Panchang**: stands for the title font, used for titles and big numbers: SF Pro Expanded, or Panchang when chosen in Settings. Everything else is SF Pro.

---

## 1. The official TVS app (reference only)

The author's screenshots are of the official TVS app connected to their Apache RTR 200 4V. Kestrel does not copy its look, only learns what data exists.

### 1.1 Screens seen

**Home.** Header with a menu, the Apache logo, a bike selector, notifications bell and an SOS button. A red "TVS Racing / RTR 200" card showing *All Rides*: Total Rides 21, Distance 194.5 km, Top Speed 74 km/h. A large studio render of the bike. Four shortcut tiles: My Rides, My Tours, Ride Details, Last Parked. A "Continue using Bluetooth" connect card (the rider has to tap this every time; it never reconnects on its own). Bottom tabs: Home, Community, Shop.

**My Rides.** "19 Rides". Each ride is a card: name ("Ride 07:04 PM", editable with a pencil), Share, Delete, and three columns: Date (23rd Sep), Distance (5.1 km), Duration (14 min 17 sec). Rides are recorded automatically.

**My Tours.** "2 Tours". Same card layout: Tour 08:50 AM, 24th Sep, 10.3 km, 32 min 59 sec; Tour 07:31 PM, 7th Sep, 5.1 km, 13 min 5 sec. A Tour is a ride started manually with navigation ("Tour now").

**Tour detail.** A MapmyIndia map with the route in black, start and end markers. Title, date and start time (24th September, 08:50 AM), Share, Delete. A distance banner (10.3 km) and duration (32m 59s). A dashboard panel: Max lean angle −19°, G-force 1.11 g, Top speed 74 km/h (circular gauge), Best 0–60 9.9 s, Max RPM 5000, Altitude (cut off in the screenshot).

**Tour Analysis.** The map, then three stacked line charts over distance: Lean (°), RPM, Speed (km/h), with a vertical scrubber showing the value at the marker (e.g. 1°, 1750 RPM, 1 km/h at 0.0 km). Below: a *Gear shift pattern* chart with gears 1–5 on the x-axis and a Speed / RPM toggle (empty for this tour).

**Ride Details, Overview tab** (lifetime). "Any plans for a tour? TOUR NOW" banner. Distance 194.5 km, Total rides 21, Total time 13:57:18. Dashboard panel: Avg speed 26 km/h, Top speed 74 km/h, Best 0–60 9.9 s, Lean angle 0°, G-force 0.0 g. Gear shift pattern chart in RPM mode: gear 2 ≈ 2,500, gear 3 ≈ 2,700, gear 4 ≈ 2,950 RPM. A "View past rides" button. A second tab, *Last Ride Info*.

**Disclaimer text in the app:** lean angle, crash alert and g-force are calculated from the phone's sensors while connected to the vehicle.

### 1.2 Data points, per ride

| Data point | Example | Source | Confidence |
| --- | --- | --- | --- |
| Route | Map track, start and end markers | Phone GPS | Certain |
| Name | "Ride 07:04 PM", editable | App | Certain |
| Date and start time | 24 Sep, 08:50 AM | App | Certain |
| Distance | 10.3 km | Bike odometer or GPS | Verify in captures |
| Duration | 32m 59s | App | Certain |
| Top speed | 74 km/h | Bike | Verify |
| Best 0–60 | 9.9 s | Computed from the speed stream | Certain it's computed |
| Max RPM | 5000 | Bike | Certain (phone can't know RPM) |
| Max lean angle | −19° | Phone motion sensors | Stated in app disclaimer |
| Max g-force | 1.11 g | Phone motion sensors | Stated in app disclaimer |
| Altitude | Not visible | Phone GPS or barometer | Verify |
| Lean / RPM / speed over distance | Three charts with scrubber | Mixed, as above | Certain |
| Gear shift pattern | Speed or RPM at each shift, gears 1–5 | Bike gear + speed/RPM | Verify gear is sent by the bike, not inferred |

### 1.3 Data points, lifetime

| Data point | Example |
| --- | --- |
| Total rides | 21 (19 rides + 2 tours) |
| Total distance | 194.5 km |
| Total time | 13:57:18 |
| Average speed | 26 km/h |
| Top speed | 74 km/h |
| Best 0–60 | 9.9 s |
| Gear shift pattern, all rides | Average shift RPM per gear |

### 1.4 Data the bike appears to provide

From the screens above, the bike streams at least **speed, RPM and gear**. Nothing in the official app shows fuel level, distance to empty, fuel economy or service info for the RTR, so Kestrel does not assume any of them. Anything extra found in Bluetooth captures (odometer, engine temperature, riding mode, etc.) is a bonus.

### 1.5 Other official-app features and Kestrel's decision

| TVS app feature | Kestrel |
| --- | --- |
| Rides (auto-recorded) | Kept, as **Rides (auto-detected)** |
| Tours (manual, with navigation) | Kept, renamed **Sorties**; can be started with or without navigation |
| Last Parked | Kept, as the automatic **Parked** place |
| Share / delete / rename ride | Kept |
| SOS and crash alert | Dropped: iPhone and Apple Watch have crash and fall detection built in |
| Bike selector (multiple vehicles) | Not planned; one bike |
| Notifications, Community, Shop | Dropped (TVS services) |
| MapmyIndia maps | Replaced by Apple Maps (MapKit) |

---

## 2. Kestrel data model

SwiftData, synced through CloudKit (rules in the project plan: every property optional or defaulted, no unique constraints, UUID ids, samples stored as one compressed blob per ride).

### Bike id

`Bike.id` identifies a bike, and `Ride`, `Place`, `FuelFill`, `ServiceRecord`, `ServiceIntervalSetting` and `BikeDocument` each carry an optional `bikeID`. This prepares the records for more than one bike; there is no bike selection and nothing is filtered by it yet.

- **Nil means the first bike.** So does an id that matches no bike. Records made before 0.26.0 keep nil and are not rewritten.
- New records get the current bike's id. The `Bike` record is created when the bike is first named; until then new records have nil.
- An existing `Bike` record gets its id once, at launch. Two records of the same bike, made on two devices, share one id.

### Ride

| Field | Type | Notes |
| --- | --- | --- |
| id | UUID | |
| kind | enum: `auto`, `sortie` | Auto-detected or manual |
| name | String | Default "Ride · 7:04 PM" or "Sortie · 8:50 AM" |
| startDate, endDate | Date | |
| distance | Double, metres | From bike odometer if available, else GPS |
| duration | TimeInterval | Moving time and total time both kept |
| averageSpeed, topSpeed | Double, km/h | |
| best0to60 | Double?, seconds | Nil if never reached 60 |
| maxRPM | Int | |
| maxLean | Double?, degrees | Nil unless phone mounted |
| maxGForce | Double?, g | Nil unless phone mounted |
| altitudeGain, maxAltitude | Double?, metres | |
| averageHeartRate, maxHeartRate | Int?, bpm | Nil unless Apple Watch worn |
| phoneMounted | Bool | Controls whether lean and g-force are shown |
| navigatedTo | String? | Destination name if navigation was used |
| routeThumbnail | Data? | Small image for list rows |
| samples | Data (compressed, external storage) | See below |

### Sample stream (inside `Ride.samples`)

Recorded at 1–10 Hz (bike fields at whatever rate the bike sends; see Future ideas in the plan).

| Field | Source |
| --- | --- |
| timestamp | App |
| latitude, longitude, GPS speed, course, horizontal accuracy | Phone GPS |
| altitude | Phone GPS / barometer |
| bike speed, RPM, gear | Bike |
| lean angle, longitudinal and lateral g | Phone motion (when mounted) |
| heart rate | Apple Watch (every few seconds) |

Computed from samples: best 0–60, gear shift points (speed and RPM at each gear change), lifetime shift pattern.

### Place

| Field | Type | Notes |
| --- | --- | --- |
| id | UUID | |
| kind | enum: `parked`, `pinned` | Only one `parked` at a time, updated when the bike disconnects |
| name | String | Reverse-geocoded or user-set ("Home", "Work") |
| latitude, longitude | Double | |
| createdAt | Date | |
| sortOrder | Int | Pinned order on Home and Places |

### Bike

| Field | Notes |
| --- | --- |
| peripheralIdentifier | Saved after first pairing; used for auto-connect |
| id | UUID?, see Bike id above |
| displayName | Default "RTR 200 4V", editable |
| photo | Transparent PNG after background removal |

### FuelFill

Date, litres, total cost (price per litre derived), odometer, full / partial, missed previous fill-up, fuel brand, notes, created date. No location. Export as a CSV of all fields or a Fuelly CSV.

### BikeDocument

| Field | Type | Notes |
| --- | --- | --- |
| id | UUID | |
| rawKind | `puc`, `insurance`, `custom` | `customName` holds the rider's name for a custom one |
| expiryDate | Date | Chosen by the rider, no default period |
| issueDate, referenceNumber, provider, cost, notes | Optional | Never logged. The number, provider and notes are never exported |
| remindersEnabled | Bool | On by default |
| isArchived, renewedFromID | Bool, UUID? | Renewing archives the old document and links the new one to it |
| attachments | [DocumentAttachment] | Deleted with the document |

**DocumentAttachment:** id, kind (`image`, `pdf`), data (external storage, synced as a CloudKit asset), created date. Images are reduced to 1600 px and saved as JPEG without location or camera details; a PDF can be up to 10 MB.

---

## 3. Kestrel screens, box by box

All screens: black background, content in borderless boxes, Bone text, red only as an inner glow on at most two boxes (slate in the second colour theme; DESIGN.md 2, Themes). Values shown are example data from the author's real rides.

### 3.1 Tab bar

System iOS 26 tab bar (Liquid Glass, floating): **Home, Rides, Settings, Garage**, plus **Navigate** as the separated round search tab on the right. Places lives inside Navigate (3.8), not as its own tab. Selected tab tints Bone. It minimises on scroll. While a ride records and its screen is minimised, a bottom accessory above it reads "Recording · 12:41"; tapping it reopens the ride screen (3.4). For 8 seconds after a ride is discarded, the accessory reads "Sortie discarded" or "Ride discarded" with an **Undo** button that saves the ride after all.

### 3.2 Setup flow (first launch only)

1. **Welcome.** App icon, "KESTREL" in Panchang, one-line tagline ("Navigation, ride stats and live data for your RTR 200 4V"). Three rows with SF Symbols: *Turns on your cluster* (Apple Maps directions on the bike's display), *Every ride recorded* (speed, RPM, gears and route, automatically), *Connects on its own* (turn the key and go). **Get started** light capsule. Small line: "Not affiliated with TVS Motor Company."
2. **Permissions.** Title "A few permissions". One dark box with four rows, each with an SF Symbol, name, one-line reason and an Allow button (or "Allowed" text once granted): Bluetooth (talk to your bike's cluster), Location · Always (navigation and ride tracking while locked), Notifications (ride summaries and connection alerts), Motion (lean angle and g-force when the phone is mounted). **Continue** light capsule.
3. **Pair: searching.** Large bike symbol in a glow box. "Turn the ignition on" and "Keep your iPhone within a few metres of the bike." A system `ProgressView` with "Searching…". "Having trouble?" text button (tips: ignition on, Bluetooth on, official app closed on other phones).
4. **Pair: connecting.** "Found nearby" box: bike symbol, the bike's Bluetooth name, "Strong signal". A progress box with three text steps and checkmarks: Connected, Secure handshake, Reading bike data…. Note: "Kestrel remembers this bike and reconnects on its own every time you turn the ignition on." **Continue** light capsule. Error states: "Bike not found" (retry) and "Handshake failed" (retry, with a link to the developer log).
5. **Bike photo.** "Add your bike". A large dark box previewing the cutout. **Choose from Photos** light capsule, **Take photo** dark capsule, **Skip for now** text button. Background removal runs on device.

### 3.3 Home

The Home tab always shows this layout. It is a bento grid of big boxes in different sizes (DESIGN.md 3, Bento layout) that fills the screen.

- **Mark:** the Kestrel mark (Bone wings, red beak), centred above the header.
- **Pull reveal:** pulling past the bottom of Home reveals a larger mark that opens like wings from the centre out, with rising haptic taps. When it is fully open, with the final hard tap, the app switches between the Red and Slate colour themes. The mark disappears when the finger lets go.
- **Header:** the bike's name (default "RTR 200 4V", changed in Settings) in Panchang, on one line that shrinks to fit, with status text on the right ("Connected", "Connecting" or "Disconnected").
- **Notification card:** offers the ride recorded notification once (3.17). Gone for good after **Turn on** or a dismissal.
- **Bike box:** a full-width glow box, glowing from the bottom, with the odometer and the bike's top and average ride speeds. Unknown values show "—".
- **Fuel gauge:** a box with the bike's fuel bars once the bike has sent them. Tapping it opens the Fuel log in the Garage tab.
- **Range and Efficiency:** two boxes under the gauge, from the fill-ups in the Fuel log. Range is an estimate in km, not a bike reading; Efficiency is the overall km/l. Without enough fill-ups both show "—" and "Add fill-ups in Garage". Tapping them opens the Fuel log.
- **PINNED:** a section title on the background with a chevron; tapping it goes to Navigate, where Places lives. Below it:
  - A wide Parked box with the `motorcycle` symbol, the place name "Balaji Nagar", "Parked · 2 hr" and a small `figure.walk` symbol. Tapping it opens walking directions to the bike in Apple Maps. Without a parked spot it reads "No parked spot" and goes to Navigate.
  - The first two pinned places (Home and Work) beside it as two stacked half-height boxes, which go to Navigate. One pin fills the whole square; with none, the Parked box spans the full width.
- **Start sortie** light box: "START SORTIE" in Panchang, the subline "Record manually. Everyday rides are detected on their own." and a play symbol.
  - Tapping it expands the box downward to reveal a "Slide to start" slide-to-confirm control, and the play symbol becomes a close symbol.
  - Confirming starts a sortie and opens the ride screen.
  - The box is hidden while a ride is active.
- **LIFETIME:** a section title on the background with a chevron; tapping it goes to Rides (later, Lifetime stats). Below it, stat boxes:
  - Distance 194.5 km (wide)
  - Rides 21 (square)
  - Top speed 74 km/h (square, glow from the top-left)
  - Time ridden 13h 57m (wide)

### 3.4 Ride screen

A full-screen cover with no tab bar.
- **Opens:** automatically once the bike is connected and GPS has shown the phone moving above about 10 km/h for about 30 s (auto-detected ride, dated from when that movement began), or when a sortie is confirmed from Home.
- **Stays open:** through stops such as traffic lights.
- **Ends:** an auto-detected ride ends two minutes after the bike disconnects or three minutes after GPS shows it standing still, and is saved as ending at the disconnect or stop; or with the end slider, after which it does not restart until the next connection. A sortie ends only with the end slider.
- **Short rides that end on their own:** an auto-detected ride under 100 m that ends because the bike disconnected or stopped moving is held rather than saved or dropped. The next time the app is open and in the foreground, an alert asks: "Your 40 m ride from 8:46 PM ended when your bike disconnected. Save it anyway or discard it?" ("ended when you stopped moving" for a stop). The options are **Save anyway**, **Discard ride** and **Decide later**. Decide later asks again the next time the app opens. Discard ride can be undone for 8 seconds from the bottom accessory.

Layout, top to bottom, all on one screen (`RideViewLayout`; it scrolls only when very large text does not fit):
- **Header:**
  - A round minimise button (`chevron.down`) that returns to the tabs and shows the bottom accessory.
  - "Ride detected" or "Sortie", with "Recording since 8:46" below it.
  - Status text on the right.
- **Speedometer:** a glow box (glow from the bottom-leading corner) filling the remaining height. The live speed, e.g. 48, sits left-aligned with "km/h" beside it, directly above a slanted-bar tachometer from 0 to 12,000 rpm with a faded redline from 9k to 10k (DESIGN.md 10, Gauges). The group is roughly centred vertically. The glow follows the speed. Unknown speed shows "—".
- **RPM and Gear:**
  - A wide RPM box: 5200 in Panchang, number only.
  - A square Gear box: 3 (N in neutral).
  - On short phones such as the iPhone SE, both are half-height and the tachometer is lower. On all but the tallest phones both step aside while the end-ride confirmation is open; short phones hide the fuel and odometer row then too.
- **Navigate, Time and Distance:**
  - A square **Navigate** light box with a large `location.fill` arrow and the label "Navigate".
  - Beside it, two half-height boxes: **Time** 12:41 and **Distance** 5.2 km (metres under 1 km, e.g. 340 m).
  - A heart-rate box is added only when an Apple Watch is connected.
- **Slide to end ride:** a full-width slide-to-confirm control at the very bottom. Completing the slide turns it into an inline light confirmation panel in the same place (DESIGN.md 3, Slide to confirm).
  - "End this ride?" offers **Keep riding** and **End ride**.
  - A ride under 100 m gets "Short ride: this ride covered 40 m, under 100 m. Save it anyway or discard it?" with **Discard**, **Save** and a **Keep riding** text button. Discard can be undone for 8 seconds from the bottom accessory.

### 3.5 Lifetime stats (from the Home lifetime box)

Dark boxes: total distance, total rides (split sorties / auto), total time, average speed, top speed (glow), best 0–60. A gear shift pattern chart across all rides with a Speed / RPM segmented control. "View all rides" button.

### 3.6 Rides

- Title "RIDES" in Panchang.
- Section **Sorties** ("Recorded manually"): each row is its own glow box (glow from the left): small route line symbol, "Sortie · 08:50 AM", "24 Sep · 10.3 km · 32m 59s", chevron.
- Section **Auto-detected** ("Bike connected and moving"): same rows as plain dark boxes, e.g. "Ride · 07:04 PM · 23 Sep · 5.1 km · 14m 17s".
- Rows grouped by month when the list grows. Swipe actions: Share, Delete. Delete has no confirmation: the ride disappears at once and the bottom accessory reads "Ride deleted" with an **Undo** button for 8 seconds. Empty state: `ContentUnavailableView` ("Your rides appear here. Just ride; Kestrel records automatically.").

### 3.7 Ride detail

- Top: glass back button and share button (system toolbar).
- Title "SORTIE · 08:50" in Panchang; subline "24 September · Recorded manually".
- **Map** dark box: route line in Bone, start and end markers.
- **Stats grid**, 3 × 3 small tiles, Panchang numbers: Distance 10.3 km · Duration 32:59 · Top speed 74 km/h (glow) · 0–60 9.9 s · Max RPM 5000 · Max lean 19° · G-force 1.11 · Altitude · Avg heart. Lean and g-force tiles hidden when the phone wasn't mounted; missing values show "—".
- **Chart** dark box: segmented control Speed / RPM / Lean / Heart / Gears, one Swift Charts line in Bone, a vertical scrubber that moves a marker on the map.
- Toolbar menu: Rename, Share as image (the route and stats with the Kestrel mark below them), then a section captioned "The export contains your route and ride data." with Export GPX, Export ride log (CSV) and Export ride log (JSON) (formats in `docs/EXPORT.md`), Delete. Delete asks first (a confirmation dialog), returns to Rides, then offers the same 8-second Undo.

### 3.8 Places (inside Navigate)

Places is part of the Navigate tab, not a tab of its own. The map is the screen; everything else floats over it, and the tab bar stays visible.
- **Map:** full-screen Apple Map (dark, realistic elevation) with all places as Bone SF Symbol markers (parked uses `motorcycle`, pins use `mappin`) and the system blue user-location dot. It opens framed on all places. Long-press anywhere drops a pin.
- **Map buttons:** two round glass buttons at the top right, grouped in one `GlassEffectContainer`: **Show my location** (`location`, filled while following) and **Pinned places** (`list.bullet`), which opens the list sheet.
- **Place cards:** a horizontal row of boxes floating just above the tab bar, snapping card by card. Tapping a card centres the map on that place.
  - **Parked** comes first: a wide glow box (glow from the left) with the `motorcycle` symbol, "Balaji Nagar", "Parked · 2 hr ago" and a **Walk** chip that opens walking directions in Apple Maps. Without a parked spot it reads "No parked spot yet · Saved when your bike disconnects".
  - **Pinned** places follow as square dark boxes: symbol, name and a **Go** chip (starts navigation). With no pins, a wide "Pin places · Long-press the map to drop a pin" card opens the list sheet.
- **List sheet:** a system sheet (medium and large detents) with the section title "PINNED", one dark box per pinned place (name and **Go** chip), and a **Pin current location** light capsule pinned to the bottom. Swipe to rename or delete; drag to reorder. Empty state: `ContentUnavailableView` ("No pinned places").
- The Apple Maps attribution sits above the cards and is never covered.

### 3.9 Settings

Grouped dark boxes, no divider lines:
- **Bike:** bike name ("Connected" / "Disconnected" as trailing text), Bike name (editable, up to 24 characters, trimmed; empty goes back to the default), Bike photo, Re-pair, Forget bike.
- **Rides:** Detect rides automatically (toggle), Phone mounted (toggle), Calibrate sensors, Export all rides (a zip of every ride as CSV, JSON and GPX and the documents list as CSV, with progress and Cancel; see `docs/EXPORT.md`).
- **Fuel:** Open Garage, Tank capacity, Reserve and Currency.
- **Documents:** Lock document scans (toggle, on by default; turning it off needs Face ID, Touch ID or the passcode).
- **Navigation:** Voice guidance (toggle), Avoid tolls (toggle), Avoid highways (toggle), Units (Kilometres).
- **Notifications:** Ride recorded, Document reminders and Service reminders (toggles, on by default), Allowed by iOS (status), and Allow notifications or Open Settings when needed (3.17).
- **General:** Haptics (toggle), Appearance (Dark / Follow system), Title font (SF Pro, the default, shown in its expanded width, or Panchang; hidden in builds without the Panchang file), Apple Watch.
- **Try without a bike:** Demo mode (toggle, 3.9.3), visible without Developer mode.
- **More:** About and licences (includes the TVS disclaimer, the source code link, the privacy policy link, About Developer, which opens the developer card (3.9.1), and font credits).
- **Developer** (only in Developer mode, 3.9.2): Developer mode (toggle), Use demo data (toggle) and Developer tools (3.10).
- **Pull reveal:** pulling past the bottom of Settings traces the developer's ATSH monogram, which fills in when the pull completes; once the fill has finished a small "aatish.io" fades in under it. Both disappear when the finger lets go.

#### 3.9.1 Developer card

A card over a dimmed screen, entering with a spring (scale 90% to 100% and fade). It shows the ATSH monogram, which traces its outline and then fills in as the card opens, with "About the developer", the name "Aatish Bagal", an **aatish.io** light capsule, a **Kestrel on GitHub** dark capsule and a **Close** text button. Tapping outside also closes it. The background artwork and the content shift in opposite directions as the phone tilts (parallax), and the card turns slightly towards the tilt. A held tilt settles back to centre.

#### 3.9.2 Developer mode

Everything meant only for development and testing is hidden unless Developer mode is on. It is a setting stored on this phone only (off by default), not a build flag, so installed builds can still reach the tools for field tests.

- **Turning it on:** in Settings > More > About and licences, tap the version row seven times in a row (a pause of more than 3 seconds starts the count again). Nothing shows while counting; the seventh tap shows "Developer mode is on. Its tools are at the end of Settings." with a success haptic (when haptics are on) and a VoiceOver announcement. Tapping again while it is on shows "Developer mode is already on." Nothing else offers to turn it on.
- **Turning it off:** the Developer mode toggle at the top of the Developer group in Settings. Everything below is hidden again at once, without restarting, and Kestrel goes back to the real bike.
- **Hidden while off:** the Developer group in Settings (Use demo data and its demo-fallback note, the developer card, Developer tools with the real-bike trials, cluster tests, phone status test, manual packet sender, packet log, capture export, owner markers, observation notes, navigation simulator, Live Activity and Watch link test screens), the demo fuel log, and the raw cause and error code after a connection's plain sentence in Settings ("Details: ...").
- **Bike source while off:** always the real bike, whatever was stored. When there is no usable Bluetooth or the bike is forgotten, Kestrel stays on the real bike and Home and Settings show the real state ("Bluetooth is off", "Bluetooth not allowed" with "Allow Bluetooth in Settings", "No bike paired yet" with Pair bike) instead of switching to demo data. In Developer mode the owner can choose demo data, and the automatic fallback to demo data on a device without Bluetooth (such as the Simulator) still applies.
- **Still visible to everyone:** the bike's connection status, Pair bike, Re-pair, Forget bike, Connect automatically, Retry and Reconnect, Cluster greeting (rider name), Cluster phone status, the fuel log and its settings, rides, places, navigation and the Apple Watch settings.
- **Still recorded while off:** the connection manager's state history and connection timings (the last 500 of each), the Bluetooth service's write-trial sessions and its last 50 unparsed records, all in memory only. The packet log starts on the first visit to Developer tools in a session, as before, and then keeps capturing until the app quits, including after Developer mode is turned off.
- Demo rides and parked spots: rides and parked spots recorded while demo data is selected are saved like real ones and cannot be told apart from them; with Developer mode off demo data cannot be selected, so none are created. Demo fill-ups live in an in-memory store of their own and are never saved.

#### 3.9.3 Demo mode

Shows the whole app without a bike, for testers, App Review and anyone curious. Visible to everyone, off by default.

- **Starting it:** Try without a bike on Home (while no bike is paired) or in the Pair bike sheet, or the Demo mode toggle in Settings. It cannot start while a ride is recording or navigation is active; the reason is shown in its place.
- **Ending it:** Exit demo in the banner, or the toggle. Both ask first. Everything added in demo mode is removed and the app is as it was.
- **How it is kept apart:** `AppServices` is one complete set of the app's services. The rider's set is stopped, not changed, while demo mode has a set of its own: the mock bike on a transport that does nothing, an in-memory SwiftData container without CloudKit, and its own `UserDefaults` suite, emptied when demo mode starts and ends. The connection manager, widget snapshot, Watch link, Live Activity, notifications and garage reminders do not exist in the demo set, so nothing in demo mode can reach them. Appearance, colour theme and haptics carry over into demo mode; changes to them there do not carry back.
- **What is stored:** only whether demo mode is on. After a relaunch it starts again with fresh sample data.
- **Sample data:** "Demo bike", ten rides, seven fill-ups, one service entry with an interval, two documents, a parked spot and two pins. All of it is invented. The route is a computed loop in the open ocean.
- **The simulated bike** connects within seconds and stands still. It rides while a sortie records and stops when the sortie ends.
- **Permissions:** none are requested. Voice guidance works, as it needs none.

| Tab | In demo mode | Not available in demo |
| --- | --- | --- |
| Home | Everything, including Start sortie and the ride screen in both orientations | The notification card is not shown |
| Rides | Everything: maps, charts, share image, exports, rename and delete | |
| Settings | Rides, Fuel, Navigation, General, Bike name, About | Pairing, Cluster greeting, Cluster phone status, Scan lock, Reminders, Apple Watch. The Developer group is hidden |
| Garage | Everything: fuel, service, documents and costs can be added, edited, imported and exported | Scans and document reminders |
| Navigate | Sample places and search, made-up routes, guidance with voice, pins | The phone's location, Apple Maps search, walking directions |

**Demo mode or Developer mode:** demo mode is for people and leaves the rider's records alone. Developer mode (3.9.2) is for development: its Use demo data swaps only the bike for a mock that also drops out and sends odd values on purpose, and rides recorded with it are saved like real ones. They are independent, and Developer mode's tools are hidden while demo mode is on.

### 3.10 Developer tools

Settings > **Developer** > **Developer tools**, only in Developer mode (3.9.2). Synthetic until Bluetooth arrives in milestone 4: received packets are built from the mock bike, sent packets only reach the log, and every byte layout beyond the Jupiter report's framing, checksum, data IDs and network byte is a guess. A segmented control switches between three views:

- **Log:** newest first, one dark list-row box per entry with direction (Sent, Received, Event), a millisecond timestamp, a decoded summary and the 20 bytes in monospaced hex. It captures from the first visit until the app quits, with a telemetry packet every second and connection changes as events.
- **Send:** telemetry, navigation, text row, phone status or raw bytes, with a live preview and the checksum computed for you. A telemetry packet can override the mock bike so the rest of the app reacts; **Resume simulation** in the top box undoes it.
- **Tests:** arrow ID sweep 0–255, text limits (1–17 characters of letters, digits, symbols, accented and Hindi text) and network-type byte sweep 0–255, each holding every step for 0.25, 1, 3 or 5 s and logging every packet. The screen stays awake while a test runs.

**Export capture** in the toolbar shares the log as a JSON file (timestamp, direction, hex, note).

**Navigation simulator** (a row under the mock bike box) replays a route as a moving rider through the guidance engine, with no GPS or network:

- **Route:** one of four synthetic fixtures (one right turn; sharp left and U-turn; roundabout; short step then long) or the last Navigate preview.
- **Ride:** speed, start offset, playback 1x to 8x, GPS noise, reported accuracy, whether the rider follows reroutes, and the fake reroute provider's behaviour (route, offline, throttled, slow). **Start ride**, then **Stop ride** and **Pause**.
- **Deviation:** **Leave route** drifts the rider 60, 120 or 250 m to the left or right of the route; **Return to route** drifts back.
- **Guidance state:** the engine's live values (status, distance along and remaining, remaining time, arrival, step, next and following maneuver with type, arrow and instruction, distance off route, speed, reroute failures).
- **Events:** the guidance events with millisecond timestamps, newest first, and below them the engine constants in use.

Launch with `-KestrelNavigationSimulate YES` to make Navigate's **Go** ride the route with the same simulated rider.

### 3.11 Navigate: search

Full-screen Apple Map (dark), user location dot. A system glass bottom sheet: search field "Where to?", round shortcuts for **Home**, **Work** and **Add**, then **Recents** rows (e.g. Balaji Nagar, Pune · 10.3 km). Pinned places appear as suggestions.

### 3.12 Navigate: route preview

Map with the route in Bone and a destination marker. Glass sheet: destination name, "Via Pune Bypass", big ETA "32 min" in Panchang, "10.3 km · Arrive 9:23", chips **Avoid tolls** and **Avoid highways**, **Go** light capsule. Close button top right.

### 3.13 Navigating

- Map follows the rider with heading and tilt, zooming in before turns.
- **Maneuver banner** (floating glass): large turn arrow SF Symbol, "300 m" in Panchang, street name "Pune Bypass".
- Floating glass buttons: mute voice, route overview, recenter.
- Status text "On cluster" (plain text, no dot) confirming the bike is receiving directions.
- **Bottom glass panel:** arrival 9:23 · 24 min · 8.1 km, and an **End** dark capsule.

### 3.14 Lock screen and Dynamic Island

- **Live Activity, navigating:** glow box with a large turn arrow, "300 m", "Turn right onto Pune Bypass"; bottom row "Arrive 9:23 · 8.1 km left" and "Kestrel".
- **Live Activity, riding:** bike name and status text, ride timer (self-updating), distance, top speed so far.
- **Dynamic Island compact:** turn arrow + "300 m" (navigating) or motorcycle symbol + timer (riding). Minimal: arrow or motorcycle symbol. Expanded: adds street, arrival time and an End button.
- After the ride: "Ride ended · 10.3 km · 32m 59s" for a few minutes; tap opens ride detail.

### 3.15 Widgets and controls

Built in 7.2 from `docs/design/widgets/`. None of them shows a date or a time.

- **Kestrel** (home small, medium and large): parked place, fuel, **Start sortie** or **End**, and **Directions**. Large adds a map of the parked spot, the odometer, and this week's distance and rides. The style, chosen in Edit Widget, is Match app (the default, following the app's colour theme), Red glow or Slate. During a ride the place gives way to "Sortie recording" or "Ride recording".
- **Lock screen:** Parked (rectangular), Sortie inside a fuel ring (circular), Directions (circular), and an inline line with the place and fuel.
- **Controls** (Control Center, lock screen, Action button): **Go Home** (or another pinned place), **Sortie**, **Parked bike** and **Pin here**.
- **Data:** the widget snapshot, a file the app writes to the App Group container. Fields: parked place (name and coordinates), fuel bars, odometer, this week's distance and number of rides, pinned places, the recording state (idle, ride, sortie) and the app's colour theme. It is written at most once every 30 seconds, except that a theme switch is written at once.
- Directions opens walking directions in Apple Maps. With no parked spot, it opens Places.
- Ending a sortie from a widget or control ends it at once. A ride under the minimum distance waits, and Kestrel asks about it when next opened.

### 3.16 Apple Watch

Pages switched with the Digital Crown:
- **Navigation:** turn arrow, distance, street; ETA and remaining distance. Haptic cue ~300 m before and at each turn, different patterns for left and right. Double Tap repeats the instruction.
- **Bike:** speed (large), gear, RPM arc, "Connected" / "Disconnected" text with a haptic on unexpected disconnect.
- **Stats:** duration, distance, average speed, heart rate.
- **After the ride:** summary, then a compass arrow and distance to the parked bike.
- Complications: parked location, last ride.

**Phone link (8.1).** The phone is the only source; the Watch shows display values and never receives or stores coordinates. It never connects to the bike.
- **Messages** (WatchLink package, versioned, unknown values fall back instead of failing): `WatchState` (mode idle, riding, navigating or ended; bike link; speed, gear and RPM; ride start; navigation arrow, distance, street, arrival, remaining distance and route status; whether cues are on), `WatchCue` and `WatchCommand` (repeat instruction).
- **Update rules:** the latest state goes through the application context on mode, navigation step, route status and connection changes, and at most every 5 s while the distance changes. Live speed, gear and RPM go as messages only while the Watch is reachable, at most twice per second, coalesced, and dropped when it is not.
- **Cue rules:** cues go as messages only, never queued; a cue older than 3 s is dropped. Approaching turn fires once per maneuver at about 300 m (at once for a shorter step), turn now at the engine's maneuver-now event, off route and arrived from engine events. Bike disconnected fires only when a connected bike drops during a ride that the rider did not end. Left and right follow the arrow; straight, U-turn, roundabout and arrive are neutral.
- **Workout:** the Watch runs a workout session while a ride is active so it stays awake for cues with the wrist down; it is discarded when the ride ends and nothing is saved to Health.
- **Settings:** Apple Watch group shows paired, installed and reachable, with **Send rides to Apple Watch** and **Haptic turn cues** (both on by default). Developer tools has a **Watch link** screen for sending test states and cues.

### 3.17 Notifications

Local notifications only: the phone posts them itself. There is no server and no push.

- **What is posted for a ride:** "Ride · 7:04 PM recorded" with "12.4 km in 31 min": the ride's name, distance and moving time.
- **When:** once, when a ride (auto-detected or a sortie) has been saved and Kestrel is not on screen. An auto-detected ride is saved about two minutes after the bike disconnects, so the notification comes then. Nothing is posted for a short ride while the app still has to ask about it, for a discarded ride, or while Kestrel is open. Short rides are kept from an alert inside the app, so keeping one there posts nothing either.
- **What a tap does:** opens Rides and that ride's detail, also when the tap starts the app. If the ride no longer exists, only the Rides list opens. Deleting a ride removes its notification once the undo window has passed.
- **Documents:** "PUC expires in 30 days", "in 7 days", "tomorrow" and "today", at 9:00. None for an archived document or one with its reminders off. Editing, renewing or deleting a document replaces its reminders. A tap opens the document.
- **Service:** "Engine oil due in 7 days" at 9:00 for an interval in months. For an interval in km, "Engine oil due soon" and "Engine oil overdue", each posted once per service entry, when the stored odometer passes the limit. A tap opens the Service segment of the Fuel log.
- Document and service reminders that come while Kestrel is open go to Notification Center without a banner. iOS keeps 64 pending notifications per app; Kestrel plans the nearest 48 and fills up again at launch and after every change.
- **Never included:** a location, an address, a place name or anything about the bike's identity, and nothing about a document beyond its own name.
- **Permission:** iOS asks only after **Turn on** on the Home card, **Allow notifications** or a switch in Settings, or the reminder option when adding a document, never at launch. Turning a switch off stops new notifications and leaves delivered ones alone.
- **Adding a kind:** a destination is a case of `AppRoute`, carried in the notification's userInfo; a switch goes in `NotificationSettingsSection`.

### 3.18 Garage

The bike's own records, in a tab of their own. Layout rules are in DESIGN.md 10.

- **Garage:** the bike (name, photo, last stored odometer and when it was read), then Fuel, Service, Documents and Costs boxes with a summary each. Nothing here talks to the bike; the odometer is the value the app already stores.
- **Fuel and Service:** the Fuel log with its two segments, import and export.
- **Documents:** the list by expiry date with the days left and a status: Valid, Expiring soon (30 days or less) or Expired (from the day after the expiry date). Rows offer to add a PUC or insurance while there is none. Archived documents are in a section that starts closed.
- **Document:** details, scans, Edit, Renew (new expiry date, cost and notes; the old document is archived, its number is not carried over) and Delete (with its scans, after a confirmation).
- **Scans:** from the camera, Photos or Files. Shown after Face ID, Touch ID or the passcode, and locked again when Kestrel leaves the screen.
- **Costs:** total, this year, cost per km, and the split between fuel, service and documents. A document's cost counts on its issue date, or on the day it was added when that is earlier or there is no issue date.
- **Demo data** (Developer mode's mock bike; demo mode is in 3.9.3): fuel, service and documents live in an in-memory store and are never saved.

---

## 4. Features

| Feature | Phase | Summary |
| --- | --- | --- |
| Auto-connect | MVP | Connects when the ignition turns on, phone in pocket, no taps |
| Live bike data | MVP | Speed, RPM, gear; more if captures reveal it |
| Navigation to cluster | MVP | Apple Maps route, own guidance engine, arrow + distance + street on the cluster |
| In-app navigation | MVP | Follow camera, maneuver banner, voice optional |
| Phone status to cluster | MVP | Time, date, battery, signal, network type (with the 5G fix if possible) |
| Mock bike mode | Day 1 | Fake data so every screen works without the bike |
| Developer screen | Day 1 | Packet log, sender, cluster tests |
| Auto-detected rides | Phase 2 | Bike connected and GPS moving (> ~10 km/h for ~30 s) starts recording; ends a couple of minutes after disconnect or stop; can be turned off |
| Sorties | Phase 2 | Manual recording from the Start sortie box, with or without navigation |
| Ride detail and analysis | Phase 2 | Stats grid, charts with scrubber, gear shift pattern, GPX export |
| Pinned places | Phase 2 | Auto parked spot, custom pins, Go to navigate |
| iCloud sync | Phase 2 | Rider's own private iCloud via SwiftData + CloudKit |
| Live Activity | Phase 2 | Lock screen and Dynamic Island, riding and navigating modes |
| Ride recorded notification | Phase 2, built | Local notification when a ride was saved in the background; a tap opens the ride |
| Widgets and controls | Phase 2, built | Parked place, fuel, sortie and directions on the home and lock screen; Go Home, Sortie, Parked bike and Pin here controls |
| Call alerts on cluster | Phase 2 | Limited by iOS (see plan's open questions) |
| Apple Watch app | Phase 3 | Haptic turn cues, bike data, stats, parked compass |
| Heart rate | Phase 3 | From the Watch workout session, per ride average, max and chart |
| Fuel log | Phase 2, built | Fill-up tracking for the RTR 200 4V, economy statistics, computed range, CSV export |
| Garage | Phase 2, built | Fuel, service, documents and costs in one tab |
| Documents | Phase 2, built | Expiry dates, reminders, locked scans and renewals |
| Service reminders | Phase 2, built | From the rider's own intervals and the stored odometer |
| Riding analysis | Later | Rev-matching precision, shift quality, launch and cornering analysis, depending on the bike's data rate |

Out of scope: SOS and crash alert, choosing between bikes (the records are prepared for it), TVS community and shop.

---

## 5. Bike protocol reference

The only public reverse-engineering work found is the **JupiterRideCompanion report**:
https://github.com/overclock98/JupiterRideCompanion/blob/main/REVERSE_ENGINEERING_REPORT.md

**Caveat:** that report is for the **TVS Jupiter 110, a different two-wheeler** (a scooter), not the Apache RTR 200 4V. Both use the same TVS Connect app, so the RTR may share the same protocol family, but it **may or may not** be the same: service and characteristic UUIDs, the handshake and its key, packet framing, arrow IDs and data fields could all differ. The report is also partly AI-written and ships no source code. Treat it only as leads to test. The author's own Bluetooth captures from the RTR are the source of truth, and the plan's "Bike protocol" section lists what to verify and in what order.

What the report describes for the Jupiter, to check on the RTR:
- A custom BLE service (UUID decodes to "TVSMVGSASBENTORQ") with one write and one notify characteristic.
- A challenge-response handshake using AES-128.
- 20-byte packets framed with `0x5B` … `0xFF` and a simple checksum.
- Packet types for phone status (including network type, relevant to the 5G question), navigation (distance, ETA, arrow ID, text), text rows up to 17 characters, and Jupiter telemetry (odometer, fuel, economy), which the RTR may not send.
