# iOS controls

Status: `approved` (v2, 2026-12-12: Sortie uses the Kestrel mark; no time text)
Folder: `docs/design/widgets/controls/`
New. There is no control yet (an unused template sits in `deprecated/KestrelLiveActivityTemplate/KestrelLiveActivityControl.swift`).

Controls are drawn by iOS from a symbol, a title, a value and a tint (README "Platform limits"). This design decides which controls exist, their symbols and text, and their states. It sets no layout.

| Control | Kind | Does |
| --- | --- | --- |
| **Go Home** | Button | Opens Kestrel and starts navigation home. Without a pinned Home, opens Places |
| **Sortie** | Toggle | On starts a manual recording (a sortie); off ends it. Its symbol is the Kestrel mark |
| **Parked bike** | Button | Opens Kestrel with walking directions to the parked bike |
| **Pin here** | Button | Pins the current location in Places, without opening the app |

## Devices and sizes

Where a control can go, all drawn by iOS (sizes approximate; **verify on device**):

| Place | Shows |
| --- | --- |
| Control Center, small (1 × 1) | Symbol only |
| Control Center, medium (2 × 1) | Symbol, title, value |
| Control Center, large (2 × 2) | Symbol, title, value (larger) |
| Lock screen bottom buttons (two slots) | Symbol only |
| Action button (iPhones that have one) | Runs the control; iOS shows its own confirmation |

## Layout

None to design: iOS places the symbol, title and value. Kestrel keeps titles and values short (see "Text and truncation") so the medium size never truncates.

## States

| State | Go Home | Sortie | Parked bike | Pin here |
| --- | --- | --- | --- | --- |
| Parked (normal) | `house` · "Go Home" · "12 km away" | off: Kestrel mark · "Sortie" · "Start" | `figure.walk` · "Parked bike" · "Directions" | `mappin.and.ellipse` · "Pin here" · "To Places" |
| Sortie recording (live) | Unchanged | **on**: `stop.fill` · "Recording" · "Tap to end"; Bone tint fill | "Riding now" | Unchanged |
| Auto-detected ride recording | Unchanged | off · "Sortie" · "Ride on". Turning it on turns the current ride into a sortie (**decision for the owner**: or start a new sortie) | "Riding now" | Unchanged |
| No data (nothing set up) | "Set Home" · "In Places" | Unchanged (needs no data) | "No spot yet"; opens Places | Unchanged |
| Bike off, disconnected | Unchanged | Starting a sortie with the bike off records GPS only, as the app does | Unchanged | Unchanged |
| No Bluetooth | Unchanged | Unchanged | Unchanged | Unchanged |
| Navigation active | Value "Navigating"; tapping opens the active route rather than replacing it | Unchanged | Unchanged | Unchanged |
| Navigation inactive | Normal | Normal | Normal | Normal |
| Error | Route failures appear in the app, not the control | If a sortie cannot start, the app shows why; the toggle stays off | Not applicable | If location is unavailable, a notification says "Couldn't pin: location unavailable." |

## Data bindings

| Control | Source | Delivery |
| --- | --- | --- |
| Go Home value | Pinned `Place` named Home; straight-line distance from the last known location | **New**: `ControlValueProvider` reading the shared widget snapshot |
| Go Home action | **New App Intent**: `StartNavigationIntent(place: .home)`, `openAppWhenRun = true` | |
| Sortie state | Ride recorder: recording and `Ride.kind == .sortie` | **New**: a `ControlValueProvider` for `isOn`, reloaded with `ControlCenter.shared.reloadControls(ofKind:)` at ride start and end |
| Sortie action | **New App Intent**: `SetSortieRecordingIntent(isOn:)` (a `SetValueIntent`). Opening the app is not needed; the recorder runs in the background with location already allowed | |
| Parked bike value | Fixed "Directions"; "No spot yet" or "Riding now" from the shared snapshot | **New**: shared snapshot. No time text (owner's direction) |
| Parked bike action | **New App Intent**: `WalkToParkedBikeIntent`, `openAppWhenRun = true` | |
| Pin here action | **New App Intent**: `PinCurrentLocationIntent` (no app launch); creates a `Place` of kind `pinned` with a reverse-geocoded name | |

## Tokens

| Element | Tokens |
| --- | --- |
| Tint (Sortie when on) | `Bone` via `.tint(Color.bone)`; iOS draws the fill and puts the symbol in a dark colour (approximately `Ink`) |
| Symbols | SF Symbols `house.fill`, `stop.fill`, `figure.walk`, `mappin.and.ellipse`; Sortie off uses the custom symbol `KestrelMarkSymbol` (proposed in the home screen spec; controls accept custom symbols from the asset catalog) |
| Text | System |
| Red, glow | None |

## Proposed new tokens

`KestrelMarkSymbol`, as proposed in the home screen spec.

## Text and truncation

| String | Longest | Rule |
| --- | --- | --- |
| Title | "Parked bike" (11) | 12 characters at most, so the medium size never truncates |
| Value | "No spot yet", "12 km away" | 12 characters at most |
| Notification after Pin here | "Pinned: Riverside Avenue" | System notification; the place name truncates at the end |

The longer names first considered ("Navigate Home", "Start recording", "Save this place") truncated at the medium size and were shortened.

## Text size and small screens

iOS lays out controls; Kestrel's short strings keep them readable at every text size.

## Always-on

Not applicable.

## Haptics

iOS plays its own feedback when a control is pressed. In the app, the action keeps its DESIGN.md 8 feedback: Go Home and Parked bike, `.impact(flexibility: .rigid)` when the route starts; Sortie on, `.start`; Sortie off, `.stop`; Pin here, none (it runs without the app in the foreground, and DESIGN.md forbids haptics from background events).

## Accessibility

- VoiceOver uses the title and value: "Go Home, 12 kilometres away, button"; "Sortie, off, toggle"; "Recording, tap to end, toggle, on".
- Each control has an `actionHint` ("Starts navigation home", "Starts recording a sortie").
- State never depends on colour alone: the symbol changes (mark to stop) as well as the tint.

## Not buildable

None. **Verify** that a button control can show a value line from a `ControlValueProvider` on iOS 26. If it cannot, Go Home and Parked bike show their title only.
