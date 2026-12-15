# iOS lock screen widgets

Status: `approved` (v2, 2026-12-12)
Folder: `docs/design/widgets/lock-screen/`
New. There is no lock screen widget yet.

v2 changes, at the owner's direction:

- The widgets fill **one balanced row** of four slots (v1 stacked a circle and rectangle over two circles, which looked lopsided).
- Every widget carries **fuel**, except the Directions button.
- The **Sortie** button uses the Kestrel mark.
- **No dates or times** in the widgets.
- The mockup no longer draws the lock screen clock or date.

| Widget | Family | Content |
| --- | --- | --- |
| **Parked** | rectangular (2 slots) | "Parked", the place, the fuel gauge and "6/8" |
| **Sortie** | circular | The Kestrel mark inside a fuel ring; tap starts a sortie. While recording: `stop.fill`, tap ends it |
| **Directions** | circular | `figure.walk` and "Bike"; tap opens walking directions to the parked bike |
| **Kestrel** | inline (above the clock) | `motorcycle`, short place and fuel: "Riverside Ave · fuel 6/8" |

The rider places these themselves; the design assumes the full row: Parked, Sortie, Directions.

## Devices and sizes

The mockup uses a 393 pt iPhone. **Verify on device.**

| Family | Size |
| --- | --- |
| `accessoryCircular` | 72 × 72 pt (one slot) |
| `accessoryRectangular` | 156 × 72 pt (two slots) |
| `accessoryInline` | one line above the clock |

The row is four 72 pt slots with 12 pt gaps: rectangular (2) + circular + circular, centred. The lock screen renders everything monochrome. The mockup shows lock screen and Always-On.

## Layout

- **Parked (rectangular):** line 1, `motorcycle` + "Parked" (secondary); line 2, place (1 line); line 3, `fuelpump`, 8 segments (100 pt) and "6/8".
- **Sortie (circular):** `AccessoryWidgetBackground()`, a system `Gauge` (`.accessoryCircularCapacity`) at `fuelBars / 8` as the ring, the Kestrel mark (30 pt wide) in the centre.
- **Directions (circular):** `AccessoryWidgetBackground()`, `figure.walk` with "Bike" under it.
- **Inline:** symbol + "Short place · fuel 6/8".

## States

| State | Parked | Sortie | Directions | Inline |
| --- | --- | --- | --- | --- |
| Parked (normal) | As above | Mark, fuel ring | Active | "Riverside Ave · fuel 6/8" |
| One bar of fuel | One lit segment, "1/8" | Short arc | Active | "… · fuel 1/8" |
| Fuel never read | Unlit, "—" | Empty ring | Active | "… · fuel —" |
| Sortie recording (live) | "Sortie recording", "From Riverside Avenue…" | `stop.fill`, ring stays; tap ends | Dimmed (45%) | "Recording · fuel 6/8" |
| Auto ride recording | "Ride recording", "From …" | Mark; behaviour per the owner's decision (home screen spec) | Dimmed | "Recording · fuel 6/8" |
| No parked spot yet | "No parked spot yet" | Mark | Dimmed | "Fuel 6/8" |
| No bike paired | "Kestrel", "Pair your bike" | Mark (GPS-only sortie) | Dimmed | "Fuel —" |
| Bike off, disconnected, no Bluetooth | Same as Parked | Same | Same | Same |
| Navigation active / inactive | Unchanged; the Live Activity carries guidance | Unchanged | Unchanged | Unchanged |
| Error | Not applicable | If a sortie cannot start, the app opens and says why | Not applicable | Not applicable |

## Data bindings

The same snapshot as the home screen widget.

| Element | Source field | Delivery |
| --- | --- | --- |
| Place, short place | `Place` (kind `parked`): `name` | **New field needed**; short form for inline (first part of the name, up to 14 characters) |
| Fuel | `BikeTelemetry.fuelBars` via `LastKnownBike` | **New field needed** |
| Recording state | Ride recorder state and `Ride.kind` | **New field needed** |
| Sortie button | `StartSortieIntent` / `EndRideIntent` (**new**, see home screen spec) as interactive widget buttons | |
| Directions button | `WalkToParkedBikeIntent` (**new**) | |

## Tokens

| Element | Tokens |
| --- | --- |
| Text and symbols | System lock screen rendering; main lines primary, lead and detail lines `.secondary` (the role of `BoneSecondary`) |
| Fuel gauge | Lit primary, unlit tertiary (the role of `BoneTertiary`) |
| Fuel ring | System `Gauge` |
| Sortie symbol | `KestrelMarkSymbol` (proposed in the home screen spec) |
| Glow, red | None |

## Proposed new tokens

None beyond `KestrelMarkSymbol` (home screen spec).

## Text and truncation

| String | Longest | Rule |
| --- | --- | --- |
| Place (rectangular) | 40 characters | 1 line, truncate at the end |
| Inline | "Station Rd · fuel 6/8" | The short place keeps the line under about 24 characters |
| "Bike" | 4 | Fixed |

## Text size and small screens

The lock screen sets accessory text sizes. On the smallest iPhone the fuel gauge narrows before the "6/8" text does.

## Always-on

On iPhones with Always-On, the row dims (mockup Always-On view). Nothing is hidden.

## Haptics

None from the widgets. Starting and ending a sortie play `.start` and `.stop` only when the app is in the foreground.

## Accessibility

- Parked: "Bike parked at Riverside Avenue, east gate. Fuel 6 of 8 bars."
- Sortie: "Start sortie. Fuel 6 of 8 bars." While recording: "End sortie."
- Directions: "Walking directions to your bike." Dimmed: "Unavailable while riding."
- Nothing depends on colour.

## Not buildable

None. **Verify** that interactive buttons work in accessory widgets on the iOS 26 lock screen. If they don't, each widget opens the app to the same action instead.
