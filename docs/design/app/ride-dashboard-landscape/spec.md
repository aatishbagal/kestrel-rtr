# iPhone ride dashboard, landscape (phone mounted)

Status: `approved` (v1, 2026-12-15)
Surface id: `app-ride-dashboard-landscape`
Layout: **A · Speed first**, chosen by the owner on 2026-12-15. Layout B is kept below as the alternative considered; do not build it.
Folder: `docs/design/app/ride-dashboard-landscape/`
New. The ride screen (SCREENS_AND_DATA.md 3.4) is portrait only today and falls apart in landscape.

**New area needed:** `docs/design/README.md` has no area for iPhone app screens. Proposed addition to its area table: `docs/design/app/`, "iPhone app screens (portrait and landscape)". This and the following landscape, Garage and Settings surfaces would live there.

The landscape form of the ride screen for a phone on a horizontal handlebar mount. It is glanceable from arm's length and needs **no taps while riding**.

## When it is shown

- The ride screen (the full-screen cover) shows this layout whenever the phone is in landscape. The **Phone mounted** setting is not required for the layout; it only turns on lean angle (see Open question 2).
- The app adds landscape left and landscape right to its supported orientations, for iPhone only. With the system rotation lock on, iOS keeps the phone in portrait and the portrait ride screen shows; Kestrel never forces a rotation.
- Rotating mid-ride swaps between portrait and landscape with the system rotation animation. Values do not reset.

## Devices and sizes

| iPhone | Landscape size | Safe area (left, right, bottom) | Notes |
| --- | --- | --- | --- |
| iPhone 17 Pro Max (largest) | 956 × 440 pt | 62, 62, 21 pt | Dynamic Island on the left or right depending on rotation; home indicator at the bottom |
| iPhone SE (smallest) | 667 × 375 pt | 0, 0, 0 | No island, no home indicator; side bezels only |

Sizes in between (iPhone 17, 17 Pro) use the Pro Max layout scaled by the bento grid. **Verify** insets on device. In landscape iOS hides the status bar on iPhone, so the dashboard draws its own clock.

**Both rotations:** on Face ID iPhones iOS reserves the same 62 pt on both long edges, whichever side the island is on, so the layout is identical in both rotations; only the island's side changes. Content never enters the hatched safe areas in the mockup. The bottom 21 pt stays clear of the home indicator. The home indicator auto-hides after a few seconds without touches (`.persistentSystemOverlays(.hidden)`). It is never deferred, so the rider can always swipe home.

## Layouts

Two layouts were drawn because the choice was real. **A was chosen**; B is recorded for reference only.

### A · Speed first (chosen)

- **Header line** (30 pt): ride kind ("Sortie" or "Ride detected") and "Recording since 8:46" or "Navigating to Home" on the left; connection status and the clock on the right.
- **Speedometer** (glow box, two of the three bento columns, most of the height): the speed in Panchang (112 pt on Pro Max, 84 pt on SE) with "km/h", the full tachometer under it, and the riding mode strip at the bottom. Glow from `.bottomLeading`, driven by speed, as in portrait.
- **Under the speedometer:** Time, Distance and Heart as stat boxes (number on top, title under it). Without heart rate, Time and Distance share the width.
- **Right column:** Gear on top (a big Panchang numeral, box title "Gear"), Fuel below (the gauge at 22 pt with the freshness caption).
- **Navigating:** the turn card replaces the Gear box (arrow, distance, street, arrival line, glow from `.top`), and gear moves into the speedometer box as a chip in its top-right corner.

It keeps the speed largest and in the same place, navigating or not. The turn card is a third of the width, which is big enough for a 104 pt arrow on Pro Max and 78 pt on SE.

### B · Cluster (not chosen)

- Same header line.
- **Three equal columns:**
  - Left: Gear, or the turn card when navigating.
  - Centre: the speed (glow box), with the riding mode strip under it and gear as "Gear 3" at the top when navigating.
  - Right: Fuel on top, then Time, Distance and Heart as compact rows.
- **Full-width tachometer** along the bottom with the RPM number at its left, like the bike's own cluster.

It gives navigation the same weight as speed and reads like the cluster. The trade-off: the speed is smaller (a third of the width), and on the SE the right column only fits two compact rows, so **heart rate is dropped on SE**.

**Decision: A** (owner, 2026-12-15). The speed is the most-read value and A gives it the most room, and it needs no special case on the SE. Everything below that differs between the layouts applies to A; notes on B are for reference.

## States

All states in both layouts, at both sizes and in both rotations, are in the mockup.

| State | What shows |
| --- | --- |
| Live, not navigating | As above |
| Live, navigating | Turn card in place of Gear (A) or in the left column (B); gear beside the speed |
| Redline | From 9,000 rpm the lit bars are red (DESIGN.md 10). A three-digit speed steps down one size. No alert |
| Low fuel | One lit segment in `KestrelRed`. No blinking, no banner |
| No data yet (empty state) | Connected, nothing received: speed, gear and RPM show "—", tachometer unlit, no riding mode, fuel "—" with no caption, no glow. Time and distance count from GPS |
| Disconnected | Status "Disconnected" in `BoneSecondary`. Live values "—", no glow, no riding mode. Fuel shows the last value with "As of 12 min ago". Time and distance keep counting |
| Connecting | As Disconnected, with status "Connecting" |
| Disconnected, navigating | Guidance continues from the phone; the turn card stays. The cluster is not receiving it, and the status already says so |
| Off route, Rerouting, Reroute failed | The turn card shows the status title (Panchang, uppercase) in place of the arrow, with no glow; the arrival line stays except after Reroute failed |
| Arrived | Turn card: `flag.checkered` and "Arrived"; it returns to Gear after 30 s |
| No Apple Watch | The Heart box goes; the others share its space |
| Controls shown | See "Controls" |

## Controls (no taps while riding)

Nothing on the dashboard is a button. A tap anywhere shows a control bar at the bottom for 5 seconds, over the dashboard dimmed to 45%:
- a round **Minimise** button (`chevron.down`, 76 pt);
- the **Slide to end ride** control (DESIGN.md 3, Slide to confirm) with its usual confirmation panel.

The bar hides after 5 seconds without touches, or with a second tap outside it. VoiceOver users get both controls as named actions on the dashboard (`accessibilityActions`), with no hidden state.

## Screen awake and dimming

- `UIApplication.shared.isIdleTimerDisabled = true` while the ride screen is visible and the phone is in landscape (or Phone mounted is on). It is reset to false when the ride ends, the screen is minimised or the app goes to the background.
- Kestrel never changes screen brightness (`UIScreen.brightness`); auto-brightness stays in charge.
- Low Power Mode: the screen still stays awake, because the rider chose to mount the phone. Number transitions (`.numericText()`) and the tachometer easing turn off to save work.
- Thermal state `.serious` or `.critical` (`ProcessInfo.thermalState`, likely in sun on a mount): the glow becomes static at its standstill strength and live values refresh at most twice a second. A one-line `BoneSecondary` note "Phone is hot: updates slowed" replaces "Recording since 8:46" in the header.
- With Always-On iPhones the dashboard never enters Always-On, because the idle timer is off.

## Data bindings

| Element | Field |
| --- | --- |
| Speed | `speed` (`BikeTelemetry.speedKmh`); "—" when nil or not live |
| Tachometer, RPM number (B) | `rpm` |
| Gear | `gear` (N, 1–6) |
| Riding mode strip | `ridingMode` (urban, sport, rain); hidden for `unknown` or not live |
| Fuel | `fuelBars` (1–8) and `fuelUpdatedAt` for the caption (DESIGN.md 10, Freshness caption) |
| Status | connection state: connected and live, connecting, disconnected |
| Time | `rideDuration`, as `Text(timerInterval:)` from the ride start |
| Distance | `rideDistance`; metres under 1 km |
| Heart | `heartRate` (optional, from the Watch) |
| Clock | System time, `Text(date, style: .time)` in a `TimelineView(.everyMinute)` |
| Turn card | `navigation`: maneuver arrow, distance to maneuver, street, ETA, remaining distance |
| Header | Ride kind, ride start time, destination name when navigating |

## Tokens

| Element | Tokens |
| --- | --- |
| Background | `Background` |
| Boxes | `Box`, 28 pt radius (half-height stat boxes 22 pt); gear chip `BoxRaised`, 20 pt |
| Glow | Speedometer: `KestrelRed`, speed-driven, `.bottomLeading`, 0.45 ceiling. Turn card: `.top`, 0.30. At most these two |
| Speed, gear, distance-to-turn, stat numbers | Panchang Semibold |
| Units, titles, captions | SF Pro, `BoneSecondary`, never below 15 pt here |
| Tachometer, fuel gauge, mode strip | As DESIGN.md 10 and 6, larger (see proposed tokens) |
| Control bar | Minimise `Box`; slider as DESIGN.md 3 |

## Proposed new tokens

| Token | Value | Reason |
| --- | --- | --- |
| `RideHeroLandscape` | Panchang Semibold 112 pt (Pro Max), 84 pt (SE); minus 16 pt for three digits | Read from arm's length; the portrait hero (84 pt) is the SE size here |
| `RideGearLandscape` | Panchang Semibold 120 pt in A's Gear box, 52 pt in the chip | Gear is the second most-read value |
| `RideTurnArrowLandscape` | 104 pt (Pro Max), 78 pt (SE) | The arrow is the turn card's main element |
| `RideCaptionMinimum` | 15 pt | "Nothing small": no text under 15 pt on the dashboard |
| `TachometerLandscape` | Bars 26 pt tall (A), 30 pt (B); labels 15 pt (Pro Max), 13 pt (SE) | The portrait gauge is too slim at this distance |
| `FuelGaugeLandscape` | Segments 22 pt tall | Same reason |
| `ModeStripLandscape` | 24 pt tall, 13 pt text, at most 280 pt wide | Same reason |
| `DashboardControlsTimeout` | 5 s | How long the tap-revealed controls stay |
| `DashboardDim` | Background at 55% over the dashboard while controls show | Makes the controls the only readable thing |

## Text and truncation (worst case)

| String | Longest | Rule |
| --- | --- | --- |
| Speed | "199" | Steps down 16 pt at three digits; never truncates |
| Street | 60 characters | 2 lines, then truncate at the end |
| Arrival line | "Arrive 12:45 PM · 120 km left" | 1 line, `minimumScaleFactor(0.7)` |
| Header destination | "Navigating to Riverside Avenue, east gate" | 1 line, truncate at the end; the status and clock never truncate |
| Fuel caption | "As of 2 hr ago", "Updated 12:45 PM" | 1 line |
| Distance | "123.4 km" | Never truncates; scales down to fit |

## Text size

Landscape has no spare height, so at large text sizes the boxes cannot grow. What collapses, in order:
1. From `.xxxLarge`, numbers stop growing (they are already far above body size).
2. At accessibility sizes, the riding mode strip and tachometer labels hide (the bars stay); the header shows the status and clock only.
3. At the two largest accessibility sizes, Heart hides and the stat boxes show the number only.

Nothing is clipped at any size: what doesn't fit is hidden in the order above, never cut. In layout B the same order applies, and the right column keeps Fuel and Time only at the largest sizes. Portrait remains the better layout for very large text; a rider who uses it can lock rotation to portrait.

## Haptics

None from the dashboard: the phone is on the bars and its haptics can't be felt. Bike connected and disconnected keep their DESIGN.md 8 haptics only while the app is in the foreground, as today. Slide to end ride keeps its own haptics.

## Accessibility

- VoiceOver reads one summary element first ("74 kilometres per hour, gear 3, 6,400 RPM, riding mode Sport, fuel 6 of 8, updated just now"), then the turn card, then Time, Distance and Heart.
- Minimise and End ride are named actions on the summary element.
- Increase Contrast: `BoneSecondary` becomes Bone; the tachometer's unlit bars brighten one step.
- Reduce Motion: no numeric text roll, no tachometer easing; the controls fade in rather than slide.
- Low fuel is also one lit segment; the redline is also bar position. Neither depends on red alone.

## Open questions

1. **Lean angle:** the brief allows it only when Phone mounted is on. It is not in the requested content, so it is not drawn. Should A show it as a fourth stat box when mounted?

## Not buildable

None. Everything is SwiftUI with the existing hand-built gauges. The mockup draws stand-ins for Panchang, the SF Symbols and the Dynamic Island.
