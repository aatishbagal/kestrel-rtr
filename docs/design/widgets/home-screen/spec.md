# iOS home screen widget

Status: `approved` (v2.1, 2026-12-12: adds the Slate style alongside Red glow)
Folder: `docs/design/widgets/home-screen/`
New. There is no home screen widget yet.

v2 replaces the three widgets of v1 (Parked bike, Ride stats, Navigate) with **one Kestrel widget in three sizes**. Owner's direction:

- Every size shows the **parked location** and **fuel**.
- Every size has a **Start sortie** button (the Kestrel mark) and a **Directions** button to the parked bike.
- **No dates or times** on the widget: no "2 hr ago", no ride timer, no clock times.

This week's ride stats move into the 4×4. Go Home stays a Control (see the Controls design).

## Devices and sizes

The owner's names for the sizes are used: 2×2 (small), 2×4 (medium) and 4×4 (large), counted in home screen icon slots. Point sizes are set by the system; **verify on device**.

| iPhone width | 2×2 | 2×4 | 4×4 |
| --- | --- | --- | --- |
| 375 pt (smallest) | 148 × 148 | 321 × 148 | 321 × 324 |
| 393 pt (main) | 158 × 158 | 338 × 158 | 338 × 354 |
| 430 pt (largest) | 170 × 170 | 364 × 170 | 364 × 382 |

Rendering modes: full colour, tinted, clear (all three in the mockup).

## Styles: Red glow and Slate

The mockup shows every state in two styles. Layout, content, buttons and states are identical; only the widget background differs. The owner picks one (or both, as a widget option; see below).

| | Red glow (DESIGN.md today) | Slate (proposed) |
| --- | --- | --- |
| Background | `Box` with the `KestrelRed` glow (recipe, 0.32) | Elliptical gradient, centre at 30% across the top edge, radius 120% of the widget: `SlateTop` at 0%, `SlateMid` at 60%, `SlateBottom` at 100% |
| Red | Glow, and the lowest fuel bar | Lowest fuel bar only (DESIGN.md 10); no glow |
| Chips, Directions, unlit fuel segments | `BoxRaised` | `ChipOnSlate` (Bone at 9%): a neutral grey chip looks dirty on a blue-grey ground |
| Secondary text | `BoneSecondary` (Bone 60%) | `BoneSecondaryOnSlate` (Bone 72%) |
| Light button, place, numbers | Unchanged | Unchanged |

In SwiftUI the Slate background is `containerBackground(for: .widget) { EllipticalGradient(stops: …, center: UnitPoint(x: 0.3, y: 0), endRadiusFraction: 1.2) }`. In tinted and clear home screens the system removes either background, so both styles look the same there.

**As built:** the widget has a "Style" option with three choices. **Match app** (the default since 0.29.0) uses Red glow or Slate to follow the app's colour theme (DESIGN.md 2, Themes). **Red glow** and **Slate** stay fixed. The app writes its theme into the widget snapshot and reloads the widget when the theme changes.

**Contrast on Slate**, worst case (text over `SlateTop`):

| Pair | Ratio |
| --- | --- |
| Bone on `SlateTop` | 7.4 : 1 |
| Bone 60% (`BoneSecondary`) on `SlateTop` | 3.8 : 1, which fails 4.5 : 1, hence the 72% token |
| Bone 72% on `SlateTop` | 4.7 : 1 |
| Bone on `SlateMid` | 12 : 1 |

The colours come from the backdrop used in the lock screen mockup, which the owner liked.

## Layout

The widget is the box: `containerBackground(Color.box, for: .widget)`, with the glow in that background.

**2×2**
1. Lead line: `motorcycle` + "Parked".
2. Place name, SF Pro Semibold 15 pt, up to 2 lines.
3. Fuel gauge across the full width (`fuelpump` + 8 segments).
4. Button row: **Sortie** (light capsule with the Kestrel mark, fills the width) and **Directions** (round, `BoxRaised`, `figure.walk`, 36 pt).

Glow from `.bottom`.

**2×4**
- Left column: lead line, place (2 lines), fuel gauge, and the caption "Fuel 6 of 8 · 12,480 km".
- Right column, 112 pt wide: two stacked tall buttons, **Start sortie** (light, mark above the label) and **Directions** (`BoxRaised`, `figure.walk` above the label).

Glow from `.bottomLeading`.

**4×4**
1. Map snapshot (96 pt tall) with the parked marker.
2. Lead line and place (1 line).
3. Two chips: fuel (gauge and "Fuel 6 of 8") and odometer ("12,480 km").
4. A "This week" chip: "48.2 km · 3 rides".
5. Button row: **Start sortie** (light) and **Directions** (`BoxRaised`), each half the width, 40 pt tall.

Glow from `.bottom`.

When space runs out: on the 375 pt iPhone the 2×2 place drops to 1 line, and the 2×4 caption drops the odometer.

## States

| State | What changes |
| --- | --- |
| Parked (normal) | As above |
| One bar of fuel | One lit segment, `KestrelRed` in full colour only |
| Fuel never read | Unlit segments, "Fuel —"; odometer "—". Fuel is never hidden |
| Sortie recording (live) | Lead "Sortie recording"; place reads "From Riverside Avenue, east gate" (where the bike was before the ride). Sortie becomes **End** with `stop.fill`. Directions dims to 35% and does nothing. The 4×4 map gives way to "Map returns when you park." |
| Auto ride recording | Lead "Ride recording", place "From …", Directions dimmed. Sortie stays **Sortie** (see the decision below) |
| No parked spot yet | Place "No parked spot yet"; Directions dimmed; 4×4 shows "No map yet." |
| No bike paired | Lead "Kestrel", place "Pair your bike in Kestrel"; fuel unknown. Sortie still works and records GPS only |
| Bike off, disconnected, no Bluetooth | Same as Parked. The widget never shows connection state; it changes faster than widgets refresh |
| Navigation active / inactive | Unchanged. The Live Activity shows guidance |
| Error | If a sortie cannot start (no location permission), the app opens and says why; the widget stays on Sortie |

**Decision for the owner:** during an auto-detected ride, does Sortie turn the current ride into a sortie, or end it and start a new one? The mockup assumes "turn into a sortie" and keeps the label "Sortie".

## Data bindings

The app writes a small snapshot to the shared app group and calls `WidgetCenter.shared.reloadTimelines(ofKind:)` when any value changes (bike parked, ride start or end, fuel read).

| Element | Source field | Delivery |
| --- | --- | --- |
| Place, map | `Place` (kind `parked`): `name`, `latitude`, `longitude` | **New field needed** in the snapshot; map from `MKMapSnapshotter`, rendered once per parking |
| Fuel | `BikeTelemetry.fuelBars` via `LastKnownBike` | **New field needed** |
| Odometer | `BikeTelemetry.odometerKm` via `LastKnownBike` | **New field needed** |
| Recording state | Ride recorder: recording, and `Ride.kind` (`auto` or `sortie`) | **New field needed** |
| This week | Sum of `Ride.distance` and count for rides since Monday | **New field needed** |
| Start sortie | **New App Intent**: `StartSortieIntent` (a `LiveActivityIntent`, so it can start the ride Live Activity). **Verify** that recording can start without opening the app; if not, set `openAppWhenRun = true` | |
| End | **New App Intent**: `EndRideIntent` | |
| Directions | **New App Intent**: `WalkToParkedBikeIntent`, `openAppWhenRun = true`, opens Places with walking directions | |

No timeline entries are needed for time text, because there is none. The timeline has one entry per snapshot change.

## Tokens

| Element | Tokens |
| --- | --- |
| Widget background | `Box`; glow `KestrelRed` (recipe, 0.32). One glow per widget |
| Start sortie / End | Light box: `Bone` fill, `Ink` text and mark |
| Directions | `BoxRaised` fill, `Bone` text and symbol; 35% opacity when unavailable |
| Chips | `BoxRaised`, 16 pt radius |
| Place | SF Pro Semibold 15–16 pt, `Bone` |
| Lead, captions, units | SF Pro 12–13 pt, `BoneSecondary` |
| Odometer, week distance | Panchang Semibold 18 pt (Small tile number) |
| Fuel gauge | `BoxRaised` unlit (`BoneTertiary` inside a chip), `Bone` lit, `KestrelRed` single lowest bar |
| Symbols | `motorcycle`, `fuelpump`, `figure.walk`, `stop.fill`, and the Kestrel mark (proposed below) |

In tinted and clear modes, mark the lit fuel segments `.widgetAccentable()`. **Verify** how the light Sortie button renders in tinted mode; if it becomes a flat tinted block, use `BoxRaised` with the tinted mark in that mode only.

## Proposed new tokens

| Token | Value | Reason |
| --- | --- | --- |
| `SlateTop` | `#3A3F4D` | Slate style background, lightest stop |
| `SlateMid` | `#1A1C22` | Slate style, 60% stop |
| `SlateBottom` | `#0D0D10` | Slate style, darkest stop |
| `ChipOnSlate` | `Bone` at 9% | Chips, the Directions button and unlit fuel segments on Slate |
| `BoneSecondaryOnSlate` | `Bone` at 72% | Secondary text on Slate; 60% fails contrast over `SlateTop` |
| `KestrelMarkSymbol` | A custom SF Symbol (`kestrel.mark`) made from the app icon's five wing shapes, one colour, in the asset catalog | Owner's request: the Kestrel symbol on the widgets, as the Sortie button. **Exception to DESIGN.md 5** ("SF Symbols only, no custom icons"); the app icon is already the one permitted non-symbol image, and this is the same shape. One colour only: the icon's red gradient is not used, since red stays a glow |
| `WidgetCapsuleHeight` | 36 pt (2×2, 2×4), 40 pt (4×4) | The app's 54 pt capsule does not fit a 158 pt widget |
| `WidgetTallButtonRadius` | 16 pt | The stacked buttons in 2×4 are tiles, not capsules |
| `WidgetMapRadius` | 14 pt | Concentric with the widget corner inside its 16 pt margin |

## Text and truncation

| String | Longest expected | Rule |
| --- | --- | --- |
| Place | 40 characters | 2×2 and 2×4: 2 lines; 4×4: 1 line; truncate at the end |
| "From …" (riding) | 45 characters | Same as place |
| Lead | "Sortie recording" | 1 line |
| 2×4 caption | "Fuel 6 of 8 · 123,456 km" | 1 line, `minimumScaleFactor(0.8)`; drops the odometer first |
| Button labels | "Start sortie", "Directions", "End" | Never truncate; the 2×2 uses "Sortie" |

## Text size and small screens

Widget text follows Dynamic Type up to the system's limit. At the largest sizes, 2×2 shows 1 line of place, and the buttons keep their size (they are tap targets of 36 pt or more). Everything fits on the 375 pt iPhone at the default size.

## Always-on

Not applicable (home screen).

## Haptics

None from the widget. Start sortie plays `.start` and End plays `.stop` in the app, as DESIGN.md 8, but only if the app is in the foreground (no haptics from background events).

## Accessibility

- Reading order: lead, place, fuel, odometer, this week, Start sortie, Directions.
- Labels: "Bike parked at Riverside Avenue, east gate. Fuel 6 of 8 bars." Buttons: "Start sortie", "End sortie", "Walking directions to your bike" (and "unavailable while riding" when dimmed).
- Buttons are at least 36 pt; the 2×4 and 4×4 buttons are larger.
- Meaning never depends on colour: low fuel is one lit segment, a dimmed button is also disabled.
- Increase Contrast: `BoneSecondary` becomes `Bone`; dimmed Directions goes from 35% to 50%.

## Not buildable

- None, given the custom symbol above. Buttons are App Intents; the map is a pre-rendered snapshot.
- The mockup draws the map, the SF Symbols and the mark as stand-ins.
