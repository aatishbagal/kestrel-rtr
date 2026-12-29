# Kestrel — Design Specification

This is the single source of truth for how Kestrel looks, sounds (haptically) and behaves visually. Agents and contributors follow it for every screen, widget, Live Activity and Watch view.

The look in one line: **pure black, big flat boxes, warm off-white text, and one colour used only as a soft glow: red, or slate in the second theme.**

Target: iOS 26+, SwiftUI, dark mode by default. Everything here is achievable with SwiftUI's own views and modifiers. No third-party UI libraries.

---

## 1. Principles

1. **Native first.** Use SwiftUI's own components (`NavigationStack`, `TabView`, `List`, `Form`, `Toggle`, `Picker`, `Gauge`, `Map`, Swift Charts, sheets, menus). Style them; don't rebuild them. When iOS updates, the app should update with it.
2. **Flat and big.** Content lives in large, flat, rounded boxes on a black background. No borders, no strokes, no divider lines, no drop shadows.
3. **Quiet colour.** Two neutrals (black and Bone) do all the work. Red is a glow, never an element. In the Slate theme the glow is slate instead (see 2, Themes).
4. **Glanceable.** Numbers are large. Labels are short. A rider should read any ride screen in under a second.
5. **Meaningful haptics.** Haptics mark real events (bike connected, ride saved, pin dropped), not every tap.

---

## 2. Colour

### Tokens

Define each as a colour asset in `Assets.xcassets` and use it by name. Never hard-code hex values in views.

| Token | Value | Use |
| --- | --- | --- |
| `Background` | `#000000` (`Color(.systemBackground)` in dark mode) | Every screen background |
| `Box` | `#1C1C1E` (`.secondarySystemBackground`) | Standard dark boxes |
| `BoxRaised` | `#2C2C2E` (`.tertiarySystemBackground`) | Chips and small tiles inside a box |
| `Bone` | `#DAD8D4` | All text, icons, chart lines, map route, app tint (`AccentColor`), light boxes |
| `BoneSecondary` | `Bone` at 60% opacity | Secondary text, units, captions |
| `BoneTertiary` | `Bone` at 35% opacity | Chevrons, disabled text, placeholder |
| `SlateTop` | `#3A3F4D` | Slate widget style: the background's lightest stop. Also the base of the Slate theme's glow (see Themes) |
| `SlateMid` | `#1A1C22` | Slate widget style only: the stop at 60% |
| `SlateBottom` | `#0D0D10` | Slate widget style only: the darkest stop |
| `ChipOnSlate` | `Bone` at 9% opacity | Slate widget style only: chips, the Directions button and unlit fuel segments |
| `BoneSecondaryOnSlate` | `Bone` at 72% opacity | Slate widget style only: secondary text, because 60% fails 4.5 : 1 over `SlateTop` |
| `Ink` | `#000000` | Text and icons on Bone (light) boxes |
| `InkSecondary` | `#3C3C43` at 75% opacity | Secondary text on Bone boxes |
| `KestrelRed` | `#D02830` | The Red theme's glow, and the few fixed reds in Rules below |
| `kestrelGlow` | Red: `KestrelRed`. Slate: `SlateTop` mixed 35% toward `Bone` | **Every themed glow** (see Themes). Worked out in code, not a colour asset |

`AccentColor` is set to Bone, so system controls, links and selected tabs tint Bone rather than blue or red.

### Rules

- **Text is always Bone** on dark surfaces and **Ink** on Bone boxes. Never pure white, never red, never grey hex values.
- **Red is only a glow.** No red text, icons, buttons, borders, chart lines, badges or map pins. The exceptions are the tachometer's red redline bars and the fuel gauge's lowest bar when it is the only one lit (see 10, Gauges), and the red beak of the Kestrel mark (see 5).
- **At most two glowing boxes per screen.** The glow marks what matters most on that screen (live speed, top speed, sorties, the bike itself). The one exception is the Rides list, where every sortie row glows (from the leading edge) to set sorties apart from auto-detected rides.
- **Glows use `kestrelGlow`, fixed reds use `KestrelRed`.** Where this document says a box glows, it means the theme's glow.
- System-drawn parts (toggle knobs, keyboard, alerts, share sheet, the blue user-location dot on maps) stay as iOS draws them. Don't fight them.
- Toggles use the system default tint.

### Themes

Kestrel has two colour themes: **Red** (the default) and **Slate**. A theme changes the colour of the glows and nothing else: the same boxes glow, from the same place, at the same strength.

- **The glow token:** `Color.kestrelGlow`, in `ThemeGlow.swift` (RideActivity package). Slate is worked out from two existing tokens, `SlateTop` mixed toward `Bone` in the perceptual colour space, because plain `SlateTop` is too dark to show on `Box`. `ThemeGlow.slateLift` (0.35) is the one value to change to retune it.
- **In views:** use `kestrelBox(glow:)`. It reads the theme from the environment value `themeGlow`, set once at the root of the app by `kestrelThemed()`.
- **Never themed:** the backgrounds, boxes, text and icons; the tachometer's redline; the fuel gauge's last bar; the red beak of the Kestrel mark; the app icon.
- **Switching:** only by pulling Home past its end (see 5, Pull reveal). There is no row in Settings. VoiceOver has the action "Switch colour theme" on the mark at the top of Home.
- **Where it applies:** the app, the share image, the Live Activity (from its next update) and the home screen widget when its style is Match app. The choice is stored on the phone and is not synced. The Watch receives it, but nothing on the Watch glows yet, so nothing changes there.

### Contrast

| Pair | Ratio |
| --- | --- |
| Bone on Background | 14.8 : 1 |
| Bone on Box | 12 : 1 |
| Ink on Bone | 14.8 : 1 |
| BoneSecondary on Box | passes 4.5 : 1 for 15 pt and up; don't use it below 12 pt |

---

## 3. Boxes

Boxes are the core layout unit. Everything the user reads sits in one.

### Types

| Type | Fill | Text | Used for |
| --- | --- | --- | --- |
| **Dark box** | `Box` | Bone | Default for all content |
| **Glow box** | `Box` + radial glow in the theme's colour | Bone | The one or two most important items on a screen |
| **Light box** | `Bone` | Ink | The main action on a screen: Start sortie, Navigate, Go, Pin current location |
| **Chip** | `BoxRaised` | Bone | Small items inside a box (pinned places on Home, stat tiles) |

### Shape and spacing

| Property | Value |
| --- | --- |
| Large box corner radius | 28 pt, `style: .continuous` |
| List-row box radius | 22 pt |
| Small tile / chip radius | 16–20 pt |
| Capsule buttons | Height 54 pt, fully rounded (`Capsule()`) |
| Screen side padding | 16 pt |
| Gap between boxes | 10–12 pt |
| Box inner padding | 16 pt (14 pt for small tiles) |
| Borders, strokes, dividers | **None, anywhere** |
| Shadows | **None** (the glow is a gradient, not a shadow) |

In a `List`, hide separators with `.listRowSeparator(.hidden)` and give each row its own box background with spacing between rows.

### Bento layout

Dashboard-style screens (Home, the ride screen) fill the screen with big boxes of different sizes rather than one box per section.

- **Grid:** three columns with a 12 pt gap. One unit is a third of the content width minus the gaps (`BentoGrid`). Boxes are a square (1 × 1), wide (2 × 1), tall (1 × 2), full width, or two half-height boxes stacked in one unit.
- **Stat box** (`StatBox`): big Panchang number in the top-left corner, its unit beside it (or under it when it doesn't fit), and the title in the bottom-left corner as a caption in BoneSecondary. Two-digit values sit in square boxes; longer values get wide boxes.
- **Compact stat box** (`CompactStatBox`): half-height, title on the left, 22 pt Panchang value on the right (32 pt for RPM and Gear on a short phone's ride screen).
- **Section titles** such as "Lifetime" and "Pinned" sit on the background above their boxes, never inside a box. They use the section title style (see Typography), with a BoneTertiary chevron when the group is tappable.
- **Home's order:** bike box, fuel gauge, Range and Efficiency, Pinned, Start sortie, Lifetime. Start sortie shows only when no ride is active.
- **Primary actions** sit at the very bottom of the screen or content. Home is the exception: Start sortie sits above Lifetime, which is only a summary.
- Every box uses the 28 pt corner radius, except half-height boxes, which use 22 pt.

### Adaptive layout

New screens are built to work in portrait, in landscape and at wide widths, at every text size. The Garage, Documents and Costs screens follow these rules; the older screens do not all do so yet.

On iPhone the app is portrait only until those screens have landscape designs. The one exception is the ride screen during a ride (see 10, Landscape ride dashboard). `OrientationPolicy` decides this in one place, and `isPortraitLockLifted` lets every screen rotate again. The iPad is not supported.

- **Columns:** lists of boxes use `AdaptiveBoxes`: one column, or two where each is at least 300 pt wide, with the bento gap. The 300 pt grows with Dynamic Type, so large text goes back to one column. Boxes in a row share the same height.
- **No fixed sizes tied to portrait:** boxes take the width they are given and are as tall as their text. Where the bento grid needs a width, measure the content inside `.frame(minWidth: 0, maxWidth: .infinity)`. Measuring the boxes themselves keeps the landscape width after turning back to portrait.
- **Side by side or stacked:** use `ViewThatFits` for a name with its chip, a title with its value, and the bike's details with its photo. The second part moves below when the two do not fit.
- **Bottom buttons:** the light capsule at the bottom of a list becomes a `plus` toolbar button in compact height (landscape) and at accessibility text sizes, where it would cover much of the list.
- **Accessibility text sizes:** a row's title goes above its field or date picker instead of breaking inside a word, and stat tiles go in one column.
- Content scrolls and stays inside the safe area, clear of the Dynamic Island.

### Slide to confirm

Actions that are consequential or easy to trigger by accident (start sortie, end ride) use a slide-to-confirm control (`SlideToConfirm`) instead of a plain button.

- A 76 pt capsule track with a Bone circular knob carrying an SF Symbol in Ink. The label is SF Pro Semibold in BoneSecondary and fades as the knob moves.
- Track colour: `Box` on dark surfaces, `Ink` inside a light box.
- Confirms when released past 90% of the track. Otherwise it springs back (`.bouncy`, or a plain ease-out with Reduce Motion).
- Haptics are listed in section 8. VoiceOver exposes it as a button with a named action that confirms directly.
- **End ride:** completing the slide does not end the ride. The slider turns into an inline confirmation panel in its place (`EndRideConfirmation`), a light box that grows up from the bottom while the speedometer box above shrinks.
  - It has a Panchang uppercase title, an InkSecondary message and two capsule buttons side by side: the secondary on the left (`.kestrelInkSubtle`: Ink at 10% with Ink text) and the primary on the right (`.kestrelInk`: Ink fill with Bone text).
  - Normal ride: "End this ride?", "Recording stops and the ride is saved to Rides.", **Keep riding** and **End ride**.
  - Ride under 100 m: "Short ride", "This ride covered 40 m, under 100 m. Save it anyway or discard it?", **Discard** and **Save**, plus a plain **Keep riding** text button underneath. Discarding is not final straight away: the tab bar's bottom accessory reads "Sortie discarded" (or "Ride discarded") with an **Undo** button for 8 seconds, and Undo saves the ride as normal. There is no second confirmation; the undo is the safety net.

### Undo instead of confirmation

Losing a ride can't be reversed, so every way of losing one (discarding a short ride, deleting a ride) offers **Undo** for 8 seconds in the tab bar's bottom accessory ("Sortie discarded", "Ride discarded", "Ride deleted"). Swipe-to-delete has no dialog; deleting from a menu (ride detail) keeps the system confirmation dialog and also offers Undo. A deleted ride is hidden straight away but only removed from the store when the window ends, or when the app goes to the background. One undo is offered at a time: a new delete or discard makes the previous one final.
  - No system dialog is used here.
- Start sortie: tapping the light box expands it downward to reveal the slider, and the play symbol turns into `xmark` to collapse it.

### Glow recipe

The glow is a radial gradient drawn inside the box and clipped to its shape, so it looks like light coming from within, not a halo outside. The sketch below leaves out how the theme reaches the box.

```swift
extension View {
    func kestrelBox(glow: UnitPoint? = nil, cornerRadius: CGFloat = 28) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(Color.box)
                    .overlay {
                        if let glow {
                            RadialGradient(
                                colors: [Color.kestrelGlow(theme).opacity(0.42), .clear],
                                center: glow,
                                startRadius: 0,
                                endRadius: 240
                            )
                        }
                    }
                    .clipShape(shape)
            }
    }
}

// Usage
SpeedReadout().kestrelBox(glow: .top)
StatsRow().kestrelBox()
```

Glow placement: `.top` for hero numbers, `.bottomLeading` for the ride speedometer box, `.topLeading` for stat tiles, `.leading` for list rows, `.bottom` for the bike photo. Opacity range 0.28–0.45; larger boxes use lower opacity.

**Speed-driven glow:** the ride screen's speedometer box passes `glowIntensity` so its glow follows the live speed, faint at standstill and reaching the 0.45 ceiling near 140 km/h. Opacity never exceeds 0.45. Apart from a theme switch, this is the only glow that changes, and it only moves with the data (never loops).

---

## 4. Typography

Two families only.

**Title font.** Titles and big numbers have a choice of two typefaces in Settings > General: **SF Pro Expanded** (the default) and **Panchang**. Where this document says Panchang for a title or number, it means the chosen one, at the same size and weight.

- **In views:** use the `kestrel…` display fonts in `Font+Kestrel.swift`. They read `CurrentTypeface`, so a change shows at once.
- **Fit:** Panchang is the wider of the two. Check new layouts with both.
- **Dynamic Type:** Panchang grows with the text size; SF Pro Expanded keeps its size.
- **Where it applies:** the app, the share image, the Live Activity (from its next update), the home screen widget and the Watch. The choice is stored on the phone (`ThemeStore`) and is not synced.

| Family | Used for |
| --- | --- |
| **SF Pro Expanded** (system) or **Panchang** (Indian Type Foundry, via Fontshare) | Screen titles, section titles in caps, and the big numbers inside boxes |
| **SF Pro** (system) | Everything else: labels, body, buttons, lists, settings |

### Scale

| Role | Font | Size / weight | Dynamic Type anchor |
| --- | --- | --- | --- |
| Hero number (live speed) | Panchang | 84 pt, Semibold | `.largeTitle` |
| Screen title | Panchang | 28 pt, Semibold, uppercase | `.largeTitle` |
| Box big number | Panchang | 22–44 pt, Semibold | `.title` |
| Small tile number | Panchang | 15–20 pt, Semibold | `.headline` |
| Detail screen title | Panchang | 20 pt, Semibold, uppercase | `.title2` |
| Section title (on background) | Panchang | 20 pt, Semibold, uppercase | `.title2` |
| Primary label | SF Pro | 17 pt, Regular / Semibold | `.body` |
| Secondary label | SF Pro | 15 pt | `.subheadline` |
| Meta / units | SF Pro | 13 pt | `.footnote` |
| Tile caption | SF Pro | 11–12 pt | `.caption` |

**Landscape dashboard tokens** (`LandscapeTokens`). Only the landscape ride dashboard uses them. Two sizes are for the largest and the smallest iPhone; phones in between get a size between the two, by the width of the bento grid.

| Token | Value | Use |
| --- | --- | --- |
| `RideHeroLandscape` | Panchang Semibold 112 pt (Pro Max), 84 pt (SE); minus 16 pt for three digits | Live speed |
| `RideGearLandscape` | Panchang Semibold 120 pt in the Gear box, 52 pt in the chip | Gear |
| `RideTurnArrowLandscape` | 104 pt (Pro Max), 78 pt (SE) | The turn card's arrow, smaller when a two-line street needs the room |
| `RideCaptionMinimum` | 15 pt | The smallest text on the dashboard, except the two 13 pt sizes below |
| `TachometerLandscape` | Bars 26 pt tall; labels 15 pt (Pro Max), 13 pt (SE) | Tachometer |
| `FuelGaugeLandscape` | Segments 22 pt tall | Fuel gauge |
| `ModeStripLandscape` | 24 pt tall, 13 pt text, at most 280 pt wide | Riding mode strip |
| `DashboardControlsTimeout` | 5 s | How long the tap-revealed controls stay |
| `DashboardDim` | `Background` at 55% over the dashboard while the controls show | Dimming behind the controls |

Load Panchang with `Font.custom("Panchang-Semibold", size: 28, relativeTo: .largeTitle)` so it scales with Dynamic Type.

**Licence handling:** Panchang's licence (ITF Free Font License 2.0) allows embedding in an app but not publishing the font files in a public repo. The files live in a git-ignored `Fonts/` folder; the README tells builders to download them from Fontshare. If the files are missing, Kestrel uses SF Pro Expanded and hides the Title font setting.

Numbers use Panchang even inside SF Pro sentences only when they are the headline value of a box. Units next to big numbers are SF Pro, 13 pt, BoneSecondary.

---

## 5. Icons

- **SF Symbols only** (Apple's system icon set, also called Cupertino icons). Use `Image(systemName:)` or `Label`.
- No custom-drawn icons, no icon fonts, no image assets for icons, no emoji.
- Rendering mode: `.monochrome` or `.hierarchical`, tinted Bone (Ink on light boxes).
- Match the symbol weight to the adjacent text weight (`.fontWeight` flows through automatically when icons sit in text).
- **One exception, the Kestrel mark as a symbol** (`KestrelMarkSymbol`): a custom SF Symbol named `kestrel.mark`, made from the app icon's five wing shapes in one colour, without the red gradient. Only the widgets and controls use it, as the Sortie button. It is in the asset catalog, built from the unchanged points of `docs/design/shared/kestrel-mark/kestrel-mark.svg`, and is never redrawn. The controls use the symbol; the widgets draw the app's `KestrelMark` artwork in one colour.
- Turn arrows use SF Symbols' navigation set (`arrow.turn.up.left`, `arrow.turn.up.right`, `arrow.uturn.left`, `arrow.triangle.turn.up.right.diamond`, roundabout symbols).

The only non-symbol images in the app are the app icon, the rider's own bike photo, the Kestrel mark, the developer's ATSH monogram, and the developer card's background artwork.

- **Kestrel mark:** the app icon's symbol as a vector image (`KestrelMark`) in its own colours: Bone wings and a beak that fades to `KestrelRed`. It appears on Home, on the shared ride image and, at symbol size, in place of a bike symbol in the Live Activity and Dynamic Island. Apple's guidelines advise against logos elsewhere, so it is not used in navigation bars or on other screens.
  - **Top:** centred above the header, at the height of the screen title (28 pt, scaling with Dynamic Type).
  - **Pull reveal:** pulling Home past its end shows a larger mark (44 pt) centred in the gap. It opens like wings: visible from the centre first, then fading in outwards to both wing tips with a soft edge, scaling from 90% to 100%. It is fully open after 96 pt of pull, follows the finger only, and closes as soon as the finger lets go. A fling that bounces off the end shows nothing. With Reduce Motion it fades in without the wing sweep.
  - **Theme switch:** when the mark is fully open, the theme switches together with the hard tap, with the finger still down. Letting go earlier changes nothing. One pull switches once; it can switch again only after the finger has lifted and the content has gone back.
  - **Feel:** the 96 pt (`PullReveal.distance`) start counting a little past the end of the content, by the height of the safe areas. This is deliberate.
  - **Share image:** the mark in its own colours, 32 pt tall, centred below the stats, in place of a line of text.
- **ATSH monogram:** the developer's mark, drawn as SwiftUI shapes (`ATSHMark`) in Bone so it can be traced like aatish.io's intro: every letter's outline draws at once with the curve `cubic-bezier(0.23, 1, 0.32, 1)`, then the solid mark fades in over 0.4 s as the outline fades out.
  - **Settings pull reveal:** the same pull behaviour as Home (`PullRevealScrollView`), but the outline traces with the pull and fills in when the pull completes. When the 0.4 s fill has finished, "aatish.io" in `kestrelCaption`, `BoneSecondary`, fades in 6 pt below the mark over 0.25 s without moving the mark; it hides at once with the reveal.
  - **Developer card:** traces over 1.2 s when the card opens. The card is the one place that keeps the developer's own blue and purple background artwork (at 50%), since it is their personal card rather than Kestrel content.

---

## 6. Status and content rules

- **No status dots.** No coloured, pulsing or animated dots anywhere (app, widgets, Live Activity, Watch).
- **Status is plain text:** "Connected" / "Disconnected", "Recording", "Ride detected". Bone for active states, BoneSecondary for inactive.
- **No emoji** anywhere: UI, notifications, Live Activity, widgets, share text, default ride names.
- **No badges or count bubbles** except the system's own app-icon badge (not used by default).
- Default names: "Ride · 7:04 PM" for auto-detected rides, "Sortie · 8:50 AM" for manual recordings.
- Unknown or unavailable values show "—", never 0.
- **Riding mode** (`RidingModeStrip`): drawn like the bike's cluster, three slanted Bone segments in the cluster's order, Rain, Urban, Sport, leaning at the tachometer's 14° with the fuel gauge's gap between them. Each holds its name in the caption size, semibold, uppercase, in Ink. The active mode is at full opacity and the other two are dimmed to 30%. The segments share one width and the strip is centred. On Home it sits centred at the bottom of the fuel box, below the fuel caption; on the ride screen, centred at the bottom of the speedometer box, which keeps equal room above and below the speed and tachometer so they stay where they are. It is shown only while the bike is live; nothing is shown when the mode is unknown or the bike is not live (no "—" placeholder). It is read-only: no control changes the mode. VoiceOver reads it as one element, "Riding mode, Sport".
- Lean angle and g-force tiles are hidden (not zero) for rides recorded without the phone mounted.

### Demo mode

Built only from existing pieces; behaviour is in `docs/SCREENS_AND_DATA.md` 3.9.3.

- **Entry on Home** (`TryWithoutBikeCard`): the notification card's pattern, a dark box with one sentence and a `Chip`, **Try without a bike**. First on Home, and only while no bike is paired. While a ride or navigation is active, a `BoneSecondary` line saying why takes the chip's place.
- **Entry while pairing:** a last settings group, "No bike here", with one line and the action row **Try without a bike**. Hidden once a bike is paired.
- **Settings:** a group "Try without a bike" with the toggle **Demo mode** and a `BoneSecondary` explanation.
- **Banner** (`DemoBanner`): a `Box` capsule, 44 pt tall with 16 pt side margins, above every tab and the pages opened from it. "Demo" in the emphasised label style, "Simulated bike, sample data" in the caption style when it fits, and **Exit demo** as plain Bone text. It never covers content: the tabs start below it. No glow and no red. Text size is capped at the first accessibility size, and VoiceOver reads the label as one element.
- **Ride screen:** no banner, because the layout uses the full height. The title reads "Demo · Sortie" in portrait and landscape. Minimise goes back to the tabs and the banner.
- **Exit:** the system confirmation dialog, "Exit demo?", with a destructive **Exit demo**. The toggle asks the same.
- **Not available in demo** (`DemoUnavailableRow`): a settings row with the feature's name and "Not available in demo" as trailing text, in the place where the feature would be, with an optional `BoneSecondary` line. Never a disabled control without a reason and never an empty screen. Titles are short enough to keep the row on one line at the default text size.

---

## 7. Liquid Glass

- Glass comes from the system: tab bar, toolbars, navigation bars, sheets, menus and search are left to iOS 26 defaults.
- Add `.glassEffect()` only to controls that float over a map (navigation banner, map buttons, the Navigate search field), grouped in a `GlassEffectContainer`.
- Never glass on content boxes, never glass on glass.
- Tab bar: Home, Rides, Settings, Garage (`wrench.and.screwdriver`), plus Navigate as the separated search tab on the right (`Tab(role: .search)`). Places is not a tab; it lives inside Navigate. It minimises on scroll (`.tabBarMinimizeBehavior(.onScrollDown)`), and the ride-recording status sits in `.tabViewBottomAccessory`.
- An active ride is shown as a full-screen cover (`.fullScreenCover`) with no tab bar. Its minimise button returns to the tabs, where the bottom accessory ("Recording · 12:41") reopens it. The accessory uses `tabViewBottomAccessory(isEnabled:)`, which needs iOS 26.1.

---

## 8. Haptics

Kestrel treats haptics the way Flighty and Arc do: each meaningful event has its own recognisable feel, and ordinary UI stays quiet. The phone is usually in a pocket while riding, so in-ride cues belong on the Apple Watch; phone haptics are for moments when the phone is in hand.

**Tools:**
- SwiftUI `.sensoryFeedback(_:trigger:)` for almost everything.
- Core Haptics (`CHHapticEngine`) only for two or three signature patterns.
- An in-app **Haptics** toggle in Settings turns off all custom patterns.

| Event | Feedback |
| --- | --- |
| Segmented control / picker change | `.selection` |
| Toggle | System default |
| Scrubbing a ride chart | `.selection` as the marker crosses each sample; `.alignment` when it snaps to the max point |
| Pin dropped (button or long-press) | `.impact(weight: .medium)` |
| Long-press recognised on map | `.impact(weight: .light)` |
| Go / start navigation | `.impact(flexibility: .rigid)` |
| Dragging a slide-to-confirm knob | Soft `.impact` taps at 12 steps along the track, rising from 0.3 to 1.0 intensity (Arc-style ramp); none while dragging back |
| Pulling Home or Settings past its end (mark reveal), and the developer card's monogram trace | Soft `.impact` taps at 8 steps as the wings open, rising from 0.3 to 1.0 intensity; a hard tap (`.impact(flexibility: .rigid, intensity: 0.8)`) when fully open, which on Home also switches the theme; none while closing |
| Slide completed (released past the threshold) | One small hard tap: `.impact(flexibility: .rigid, intensity: 0.8)` |
| Start sortie | `.start`, when the sortie actually starts |
| End sortie or ride | `.stop`, when the ride actually ends (after the confirmation dialog) |
| Ride saved | `.success` |
| Arrived at destination | `.success` |
| Bike connected | **Signature "ignition" pattern** (Core Haptics): two short sharp taps, then a brief low rumble |
| Bike disconnected unexpectedly | `.warning` |
| Error (route failed, pairing failed) | `.error` |
| Ride summary numbers counting up | `.increase` at most every 100 ms, only while the count animates |

**Don'ts:** no haptic on plain navigation taps, list scrolling or tab switches; never loop a haptic; no haptics fired from background events while the app is not in the foreground.

**Apple Watch** turn cues use distinct `WKHapticType` patterns for left and right, one ~300 m before the turn and one at the turn.
The Watch patterns for each cue are defined in one place, `WatchHapticPattern` in the WatchLink package.

---

## 9. Motion

- Use system springs: `.smooth` for layout changes, `.snappy` for toggles and selection, `.bouncy` sparingly (pin drop, ride saved).
- Numbers that change live (speed, RPM) use `.contentTransition(.numericText())`.
- Live gauges (the tachometer fill) animate between readings with `.smooth(duration: 0.35)`, which retargets smoothly as new samples arrive.
- Respect Reduce Motion: replace movement with cross-fades.
- Switching the theme blends every glow from one colour to the other together, over 1 s (`.easeInOut`). With Reduce Motion or Low Power Mode it changes at once.
- No looping or ambient animations. The glow is static, except the speedometer glow, which follows speed (see 3), and a theme switch.

---

## 10. Maps and charts

**Maps (MapKit):**
- `.mapStyle(.standard(elevation: .realistic))`, which follows dark mode.
- Route line: Bone, 6 pt (`MapPolyline(...).stroke(.bone, lineWidth: 6)`).
- Pins: SF Symbol markers in Bone. Parked location uses `motorcycle`; pinned places use `mappin`.
- The user-location dot stays system blue.
- Apple Maps' legal attribution must remain visible; floating controls never cover it.
- **Map-first screens** (Places): the map fills the screen under the tab bar. Map buttons are round glass buttons (`.buttonStyle(.glass)`, circle shape) at the top right in one `GlassEffectContainer`. Content floats as ordinary boxes, never glass: a horizontal row of place cards above the tab bar, added with `.safeAreaInset(edge: .bottom)` so the attribution moves above them.
- **Navigate tab:** the map-first Places screen with a search field floating at the top.
  - Every way into navigation stays inside Kestrel. The ride screen's Navigate box minimises the ride (it keeps recording in the bottom accessory) and opens this tab. On Home, the Pinned title and the parked spot open this tab, where the parked card keeps its Walk button for Maps walking directions, and each pinned place opens this tab with its route preview ready.
  - The system `.searchable` field is not used here: over a map it loses its glass and sits a bar's height down. Instead a `TextField` sits in a `.glassEffect(.regular.interactive(), in: .capsule)` capsule, added with `.safeAreaInset(edge: .top)` so the map buttons and the fitted route stay below it. While searching, a glass circle close button sits beside it.
  - Results and the empty field's saved places and recents show as a plain `List` of boxes on a black background that also fills behind the keyboard.
  - A long-press on the map sets a dropped-pin destination.
  - The route preview replaces the place cards: one box with the destination, Travel, Arrive and Distance chips and the avoid toggles, then a light-box Start button.
  - Loading, errors and missing location reuse `ProgressView` and `ContentUnavailableView` in the box.

**Gauges:**
- **Speedometer box:** the speed plus a tachometer, grouped and roughly centred vertically in the box.
  - **Speed:** the hero number sits left-aligned above the tachometer with clear space between them, with "km/h" beside it in BoneSecondary. Unknown speed shows "—".
  - **Tachometer:** a short, slim gauge of 25 equal-height thin bars, one per 500 rpm from 0 to 12,000 rpm, slanted to the right about 14° like the bike's own cluster. Unlit bars are `BoxRaised`. Lit bars are Bone, revealed by a mask with the same slant whose edge follows RPM continuously.
  - **Redline:** the bars from 9,000 to 12,000 rpm are themselves red, with no separate marker line. Lit redline bars are `KestrelRed`, rising from 75% to full opacity towards 12,000. Unlit redline bars keep a faint `KestrelRed` fade (15% to 40%) over `BoxRaised`, so the redline zone stays visible below it.
  - **Labels:** SF Pro caption labels every 2,000 rpm (0 to 12, in thousands) in BoneTertiary, kept inside the box edges.
- **RPM box:** a plain wide stat box with the number and the title "RPM", with no gauge.
- **Fuel gauge** (`FuelGauge`): drawn like the bike's own fuel gauge and built the same way as the tachometer.
  - **Segments:** eight equal segments in one row, slanted to the right at the tachometer's 14°, one per bar the bike reports, lit from the left. Unlit segments are `BoxRaised`; lit segments are Bone, revealed by a mask with the same slant, as on the tachometer. Rows are 15 pt tall, with 3 pt between segments, scaling with Dynamic Type. No glow on the gauge.
  - **Lowest bar:** when only the first segment is lit, it is `KestrelRed` instead of Bone, like a lit tachometer redline bar. It does not blink or animate.
  - **Labels:** a `fuelpump` SF Symbol in Bone at the left of the row. Under the row, SF Pro caption labels E at the left end and F at the right end in BoneTertiary, with a small BoneTertiary tick under the middle. At large text sizes the labels wrap below rather than shrink or truncate.
  - **Text size:** the gauge scales with Dynamic Type up to the largest standard size and stops growing there, so at accessibility sizes it keeps its largest standard size inside its box.
  - **Unknown:** all segments unlit and "—" in place of the caption; never shown as empty.
  - **Freshness caption:** the bike sends its fuel level after start and again whenever the bar count changes, so the caption says when it last sent it rather than presenting it as live. A BoneSecondary caption sits under the gauge: "Updated just now" within a minute of the last send, then "Updated 19:56" (the time, in the phone's format) while connected, or "As of 2 hr ago" (Home's relative time) when showing last-known values. Unknown fuel has no caption.
  - **Placement:** on Home the gauge has its own full-width box below the bike box. The bike box shows the odometer and the bike's speeds with no connection status line; the status at the top right of the screen covers it. Both boxes fit their content and grow with Dynamic Type, with a grid gap (12 pt) of extra space above and below the content so it sits 28 pt from the top and bottom edges, matching the corner radius.

**Home, Range and Efficiency** (`HomeFuelBoxes`): two stat boxes in one row under the fuel gauge, Range two units wide and Efficiency one. Together they are one button that opens the Fuel log.
- **Range:** the Fuel log's computed range in km, with the caption "Estimate, not a bike reading".
- **Efficiency:** the overall economy in km/l, the same number as in Garage.
- **Without enough fill-ups:** "—" and "Add fill-ups in Garage".
- No glow. The row is one unit tall and grows with Dynamic Type. VoiceOver reads each box on its own.
  - **Motion:** a cross-fade when the count changes, none with Reduce Motion. It never loops or blinks.
- The tachometer, the fuel gauge, the slide-to-confirm control and the end-ride confirmation panel are the only hand-built controls. Everything else stays native.

**Landscape ride dashboard** (`RideDashboardView`): what the ride screen shows while the phone is held horizontally, for a handlebar mount. The design is layout A in `docs/design/app/ride-dashboard-landscape/`. Portrait keeps the ride screen as it is.
- **Header:** the ride kind with "Recording since 8:46" or "Navigating to Home" on the left, the connection status and a clock on the right.
- **Speedometer box** (glow box, two of three bento columns): the speed, the tachometer and the riding mode strip, left-aligned. Below it, stat boxes for Time and Distance, and Heart when there is a heart rate.
- **Right column:** Gear, with the fuel gauge and its freshness caption below. While navigating, the turn card (`RideTurnCard`, glow `.top` at 0.30) takes the place of Gear, and gear becomes a chip in the speedometer box. Off route, Rerouting and Reroute failed show their title without a glow. "Arrived" gives way to Gear after 30 s.
- **No taps while riding:** nothing on it is a button. A tap anywhere shows Minimise and Slide to end ride over the dimmed dashboard until the timeout, or until a tap outside them. A finger on them restarts the timeout. The end-ride panel stays until it is answered or tapped away.
- **Without the bike:** live values show "—" with no glow and no riding mode. Fuel shows the last known bars with their age. Time, distance and guidance carry on.
- **Screen:** stays on while the dashboard shows an active ride in the foreground. Kestrel never changes the brightness. The home indicator hides.
- **Heat and power:** Low Power Mode turns the number and gauge animations off. On a hot phone (thermal state serious or critical) the glow also stays at its standstill strength, live values change at most twice a second, and the header says "Phone is hot: updates slowed".
- **Text size:** text grows up to `.xxxLarge`. At accessibility sizes the mode strip, the tachometer labels and the ride title hide; at the two largest, Heart and the stat titles hide too.
- **Haptics:** none, apart from the slider's own.

**Garage** (`GarageView`): the tab for the bike's own records. A scrolling screen with a screen title and no navigation bar.
- **Bike box:** the screen's one glow box (`.bottom`), full width. The bike's name in the detail title style, uppercase; the last stored odometer in Panchang at 32 pt with "km" in the meta size; the captions "Odometer" and when the bike sent it, or "Not read from the bike yet". The owner's bike photo sits at the trailing edge (tile radius, 96 pt, growing with Dynamic Type) when there is one.
- **Boxes** (`AdaptiveBoxes`): Fuel, Service, Documents, Costs, in that order. Each is a dark box and one button, with its title in the detail title style and a `BoneTertiary` chevron.
  - **Fuel:** estimated range as a Panchang number, the last fill-up, overall economy. Opens the Fuel log.
  - **Service:** the next service due with its status chip, when it is due, and how many are overdue. Opens the Fuel log on its Service segment.
  - **Documents:** the next document to expire with its status chip, the days left and the expiry date.
  - **Costs:** total spent as a Panchang number, and this year.
  - Without records, one `BoneSecondary` line says what to add.

**Documents** (`DocumentsView`): pushed from the Garage, with a screen title.
- **Prompt rows:** "Add PUC expiry" and "Add insurance expiry" as list-row boxes with a `plus`, each shown until there is a current document of that kind. They are not records.
- **Document box** (`DocumentRow`): a list-row box (22 pt), the first to expire first. The name with its status chip, the days left ("5 days left", "Expires today", "Expired 3 days ago") in Bone and "Expiry date 1 Jan 2030" in `BoneSecondary`.
- **Status chip:** "Valid", "Expiring soon" (30 days or less) or "Expired": a `Chip` in the caption size, `BoxRaised` with Bone text and the list-row radius, the same as the service chips. No red and no colour of its own; the words carry the status.
- **Archived:** renewed documents, in a section that starts closed, with a chevron that turns.
- **Add document:** a `.kestrelLight` button at the bottom, or in the toolbar (see 3, Adaptive layout). **Export** (`square.and.arrow.up`) has one item, "Export documents list (CSV)", under a note on what is left out.

**Document detail** (`DocumentDetailView`): the name as the screen title, then a glow box (`.topLeading`) with the days left, the status chip and the expiry date. "Details" and "Scans" are settings groups, side by side when there is room. **Renew** (`.kestrelLight`) and **Delete** (`.kestrelDark`, with the system confirmation dialog) end the screen; an archived document has no Renew. **Edit** is in the toolbar.
- **Scans:** hidden behind an unlock row until Face ID, Touch ID or the passcode succeeds, then thumbnails in the tile radius. "Add a scan" offers Scan a document, Choose a photo and Choose a file. A scan opens in a full-screen viewer with Done, Share and Delete. It locks again when the app leaves the screen.

**Add, edit and renew document** (`DocumentSheet`, `RenewDocumentSheet`): system sheets with Cancel and Save, a detail title and settings groups, which go side by side when there is room: Kind (PUC, Insurance, Other with a name), Dates, Details and Reminders. An expiry date has no default and Save waits for it. Renew asks only for the new expiry date, cost and notes.

**Costs** (`CostsView`): the Costs tiles described under Fuel log, on a screen of their own, with a dark box saying how to add a cost when there is none.

**Fuel log** (`FuelLogView`): opened from the Garage or by tapping the fuel gauge box on Home (the box looks the same and is a button), which switches to the Garage tab. A pushed screen with the system navigation bar, scrolling under a screen title.
- **Segments:** under the title, a segmented `Picker`, **Fuel | Service**, with the `.selection` haptic. The Garage's Service box opens it on Service.
- **Order (Fuel):** the title, the segments, the estimated range card, "Statistics", "Costs" (when a record has a cost), then "Fill-ups", each with the section title style. A light capsule button (`.kestrelLight`), **Add fill-up**, stays at the bottom with `.safeAreaInset`; on the Service segment it reads **Add service**.
- **Toolbar:** **Import** (`square.and.arrow.down`) with a menu: "Import from CSV file" and, while the last import's records are still in the log, "Undo last import" (destructive, with the system confirmation dialog). **Export CSV** (`square.and.arrow.up`) with a menu: "All fields", "Fuelly format (not verified)" and "Export service log (CSV)"; each item is unavailable while its log is empty.
- **Estimated range card** (`FuelRangeCard`): the screen's one glow box (`.top`). A caption "Estimated range", the number in Panchang at 44 pt with "km" in the meta size, the basis line in the secondary label size ("From your last full fill and the bike's odometer, 8 tanks of data", or "recorded rides"), and `BoneSecondary` captions: the reserve and uncounted top-ups when they apply, and always "A computed estimate, not a bike reading. The fuel bars on the dash are the bike's own reading." Without an estimate the number is "—" with a line on what to add. While the bike is live and has sent its fuel level, the `FuelGauge` sits below under the caption "Bike's own reading", with the gauge's own freshness caption.
- **Statistics:** `StatBox` tiles on the bento grid, one unit tall: Overall economy (wide) and Last tank; Cost per km and Spent this month (wide); Best tank and Worst tank, half the width each. The tiles grow with Dynamic Type and unknown values show "—". From two valid tanks, a box holds "Economy per tank, km/l": a Swift Chart with a Bone line and points, styled as in Charts below.
- **Fill-up box** (`FuelFillRow`): a list-row box (22 pt). Date with "Full tank" or "Partial" in the meta size; litres and cost as Panchang tile numbers; odometer and brand in `BoneSecondary`; then the tank's economy, with the average speed of the rides recorded in it, when the tank is valid. Tapping edits it.
- **Costs** (`CostsSection`): `StatBox` tiles on the bento grid, one unit tall, shown on both segments only when a record has a cost: Total spent (wide) and This year, in whole currency units because its tile is narrow; Cost per km, all costs, and two stacked `CompactStatBox` rows, "Fuel, 80%" and "Service, 20%", with their amounts (wide). "Documents, 5%" is a third, full-width row once a document has a cost. In compact height the totals are one row and the categories another, as tall as their text; at accessibility text sizes every tile has its own line. Money uses the currency setting.
- **Empty:** one dark box, "No fill-ups yet", with how to add the first.
- **Demo data** (demo mode, and Developer mode's mock bike): a `BoneSecondary` line under the title says the log is demo data and not kept.
- Fuel colours are only Bone, `BoneSecondary`, `Box` and `BoxRaised`; red appears only as the card's glow and the gauge's lowest bar.

**Add and edit fill-up** (`FuelFillSheet`): a system sheet with Cancel and Save in the toolbar, a detail title, and settings groups with the existing rows.
- **Fuel:** date and time picker, Litres, a segmented picker for entering Total cost or Price per litre, that amount (optional), and a row showing the other one.
- **Odometer:** the field, prefilled when adding, with a `BoneSecondary` caption saying where the value came from ("From the bike, 14:02") until it is changed.
- **Tank:** Full tank and Missed previous fill-up toggles, each with a one-line note. **Details:** Brand and Notes.
- Problems show as plain Bone lines. Save is unavailable without positive litres and odometer. An odometer below the previous fill-up's asks for confirmation. Editing adds "Delete fill-up", which uses the system confirmation dialog.
- Number fields use the decimal pad with a Done button above the keyboard.

**Service segment:** "Costs" (as above), "Schedule", then "Service".
- **Schedule** (`ServiceScheduleBox`): one dark box. For each service with an interval, the most pressing first: the name, a `Chip` ("Due soon" or "Overdue", caption size, `BoxRaised` with Bone text, list-row radius) and `BoneSecondary` lines "Last done 1 Jan 2030 at 1,000 km" (or "Not logged yet") and "Next due at 4,000 km or 1 Jul 2030". Without intervals, a `BoneSecondary` line says how to set them. A "Service intervals" navigation row ends the box.
- **Service box** (`ServiceRecordRow`): a list-row box (22 pt), newest first. Date with the total cost as a Panchang tile number; the names joined with " · " in the secondary label size; the odometer in `BoneSecondary`. Tapping edits it.
- **Empty:** one dark box, "No service entries yet", with how to add the first.
- No red: the chips are `BoxRaised` and Bone like every chip.

**Add and edit service** (`ServiceRecordSheet`): built like the fill-up sheet. **Service:** date and time picker and the odometer, prefilled with the same caption as the fill-up sheet. **Services:** every preset, then the rider's own names, as rows with a Bone checkmark when chosen (several can be chosen), and a text field row "Your own service" with **Add**. **Cost:** Total cost (optional), with the note "One cost for everything done in this entry." **Details:** Notes. Save needs an odometer above zero and one service. Editing adds "Delete service entry" with the system confirmation dialog.

**Service intervals** (`ServiceIntervalsView`): a pushed screen with a screen title, a `BoneSecondary` note that Kestrel has no intervals of its own, and one settings group of navigation rows, one per service, showing "Every 3,000 km or 6 months" or "Not set". Each opens an editor (`ServiceIntervalEditor`): a detail title with the service name, an "Interval" group with two number rows, Every … km and Every … months (both optional, "Not set" as the prompt, saved as they are typed), and a "Status" group with the service's due row. "Due soon" starts within 10 percent of the interval or 150 km, whichever is larger.

**Import** (`FuelImportSheet`): a system sheet with its own navigation stack, every page a detail title over settings groups with the existing rows and `BoneSecondary` notes. Problems and missing choices are plain Bone lines.
- **Import:** a note that the file is read on the phone only; "Columns", one row per file column with its header name and a menu picker of Kestrel fields or "Ignore" (a computed economy column gets a note); "Not imported: …" in the file's own header names; "First rows", the first five rows as text. Cancel and Next in the toolbar.
- **Options:** "This file holds" (segmented, Fill-ups or Service entries) when there is no type column; "Dates" (Date format, with "Choose" until it is known, and Time format); "Numbers and units" (Numbers, Odometer, Volume); "Vehicle" when the file names more than one. Next is unavailable until every choice is made.
- **Preview:** "Will be imported" (fill-ups, service entries, dates, odometer, and the note that money is read in the app's currency), "Left out" (already in your log, rows skipped, other row types, other vehicles, not imported columns), "Skipped rows" and "Imported, check these" as "Row 5: Volume not above zero (0.00)", then "First rows" with the real fill-up and service boxes. A `.kestrelLight` **Import N records** button at the bottom; while saving, a progress view and **Cancel import**.
- **Imported:** "Added" counts, "Left out" counts, a note to compare economy and range with the old app, and an "Undo this import" action row with the system confirmation dialog. Done closes it.

**Settings, Fuel:** a settings group below Rides: "Open Garage", an action row that switches to the Garage tab with a note on what is there, then Tank capacity (L), Reserve (L, empty is "None") and Currency, which opens a searchable list of list-row boxes with a checkmark on the current one. Notes in `BoneSecondary`: "The RTR 200 4V figure is 12 L." and "Not known for this bike, set it if you want the range to stop short of it."

**Settings, Documents:** a settings group below Fuel with one toggle, "Lock document scans" (on by default), and a `BoneSecondary` note. Turning it off asks for Face ID, Touch ID or the passcode first.

**Settings, Bike name:** a row in My bike with "Bike name" on the left and a text field at the trailing edge in Bone, with the default name as its `BoneTertiary` prompt. While it is edited, a counter ("10/24") in the meta size, `BoneSecondary`, follows the text, which stops at 24 characters. It saves when typing ends; an empty name goes back to the default. Home's header wraps a long name onto a second line. On the lock screen Live Activity the name precedes the connection status ("Name · Connected", one line); a long name is cut short before the status is.

**Home, Notification card** (`NotificationCard`): one dark box between the header and the bike box, shown only until the owner answers it.
- "Get a notification when a ride is recorded" in `kestrelLabelEmphasized`, Bone. An `xmark` in the meta size, `BoneSecondary`, at the top trailing corner with a 44 pt target (VoiceOver: "Dismiss").
- "Turn on" as a `Chip` in `kestrelLabelEmphasized`. Not a light box: Start sortie stays the screen's main action.
- It fades out (`.smooth`) when dismissed. No glow and no haptic.

**Settings, Notifications:** a settings group between Navigation and General, built from the existing rows: one toggle per kind of notification ("Ride recorded", "Document reminders", "Service reminders"), then an "Allowed by iOS" row with "Yes", "No" or "Not asked yet" in `BoneSecondary`, then one action row when it helps: "Allow notifications" before iOS has asked, "Open Settings" after a refusal. New kinds add a toggle above the status row.

**Settings, Cluster greeting:** its own settings group below My bike, built from the existing rows.
- A text field row for the rider name with a character counter ("5/16") at the trailing edge in the meta size, `BoneSecondary`, turning Bone past the limit. A plain error line in Bone under it while the text is not valid ("Use letters, digits and single spaces only."), never red.
- The caption "Shown on the bike cluster when it starts. Saved on the cluster, not in Kestrel." in `BoneSecondary`.
- A "Send to bike" action row, `BoneTertiary` while unavailable, with a `BoneSecondary` note when the bike is not live. It opens the system confirmation dialog, as the write trial does, showing the text, the exact bytes and "This replaces the name stored on the cluster. Kestrel cannot read the old name back."
- After a send: a "Sent" row with the time, and "Switch the ignition off and on to see the greeting." A failure shows its plain message once, in Bone.

**Settings, Cluster phone status:** its own settings group below Cluster greeting, built from the existing rows.
- A "Signal bars" menu picker row: Off, Fixed 1, Fixed 2, Fixed 3, Fixed 4. Caption in `BoneSecondary`: "iOS does not tell apps the signal strength, so Kestrel shows a fixed value on the cluster."
- A "Network type" menu picker row: Off, Automatic. With Automatic, an "On 5G" row below it: "Show 5G as 4G (unverified)" or "Show nothing on 5G". Caption: "Shows 4G or 3G on the cluster from your phone's network. Takes effect next time the bike connects."
- A plain note line: "Not yet confirmed on every cluster." In Developer mode it adds "Use the test on the Developer screen first."

**Developer, Phone status test:** a settings group box after the Real bike group, shown for both sources.
- A `BoneSecondary` note on what one tap writes, then three segmented picker rows: Signal 0 to 4, Battery 0 to 5, Network class none, 2G, 3G, 4G.
- A "Bytes" row with the exact hex in the meta size, monospaced.
- Action rows "Use current phone network" (fills the class picker, sends nothing, with a note saying what it filled) and "Send phone status" (`BoneTertiary` while unavailable and for 1.5 s after a tap, with a `BoneSecondary` note when the bike is not live). The result of a send shows once, in Bone, until the values change.
- The owner's notes for each send live in Write trial results: "Dash shows signal bars", "Dash shows network type" and "Bluetooth icon seen after", as menu pickers like the other notes.

**Charts (Swift Charts):**
- Lines in Bone, 2 pt. Grid lines BoneSecondary at 20% opacity. No fills under lines, no red.
- One series per chart; switch series with a segmented `Picker` (Speed, RPM, Lean, Heart, Gears).
- Scrubbing shows a vertical `RuleMark` and a point; the matching position is highlighted on the ride map.

---

## 11. Accessibility

- Dynamic Type everywhere; boxes grow vertically, never truncate numbers. The fuel gauge is the one exception: it stops growing at the largest standard text size (see 10, Gauges).
- Every icon-only button has an accessibility label.
- Touch targets at least 44 × 44 pt.
- Reduce Transparency: glass falls back automatically; glows drop to 50% opacity.
- Increase Contrast: BoneSecondary becomes full Bone.
- VoiceOver reads numbers with units ("74 kilometres per hour"), never "74 km slash h".

---

## 12. Widgets, Live Activity and Watch

- Same tokens: black background, Bone text, SF Symbols, Panchang for the single headline number. The Live Activity and Dynamic Island use the Kestrel mark where a bike symbol would go; turn arrows stay SF Symbols.
- No glow in Dynamic Island compact or minimal views (too small); glow allowed on the lock-screen Live Activity's main box.
- No status dots, no emoji.
- Watch: Bone text on black, large Panchang numbers, turn arrow as the main element.

### Home screen widget, lock screen widgets and controls

The designs are in `docs/design/widgets/`: `home-screen/`, `lock-screen/` and `controls/`. Their `spec.md` files hold the layout, states and wording.

- **No dates or times** on any of them: no clock, no "2 hr ago", no ride timer.
- **Style of the home screen widget**, chosen in its settings: **Match app** (the default) follows the app's theme; **Red glow** (`Box` with the glow recipe at 0.32) and **Slate** stay fixed.
- **Exception, the Slate palette:** Slate is the only place with a background other than `Background`, `Box` or `BoxRaised`. It is an elliptical gradient centred 30% across the top edge, with a radius of 120% of the widget: `SlateTop` at 0%, `SlateMid` at 60%, `SlateBottom` at 100%. It has no glow. In the app, `SlateTop` is only the base of the Slate theme's glow, and the other Slate tokens are not used.
- Red stays what it is elsewhere: the glow, and the fuel gauge's lowest bar when it is the only one lit.

| Token | Value | Use |
| --- | --- | --- |
| `WidgetCapsuleHeight` | 36 pt (2×2, 2×4), 40 pt (4×4) | Buttons: the app's 54 pt capsule does not fit a widget |
| `WidgetTallButtonRadius` | 16 pt | The two stacked buttons in the 2×4 |
| `WidgetMapRadius` | 14 pt | The 4×4 map, concentric with the widget inside its 16 pt margin |

---

## Quick checklist for every screen

- [ ] Black background, content in flat boxes, no borders or dividers
- [ ] All text Bone (or Ink on light boxes); no pure white, no red text
- [ ] Colour only as an inner glow from `kestrelGlow`, at most two boxes; check both themes
- [ ] Titles and big numbers in the display fonts, checked with SF Pro Expanded and Panchang; everything else SF Pro
- [ ] Icons are SF Symbols only; no emoji
- [ ] Status as plain text; no dots
- [ ] System components used and left to style themselves (glass, toggles, sheets)
- [ ] Haptics only for meaningful events, per the table
- [ ] Dynamic Type, VoiceOver labels and Reduce Motion checked
- [ ] Portrait checked on a small and a large iPhone; landscape too where the screen rotates, including after turning back
