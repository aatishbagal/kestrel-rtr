# Kestrel — Design Specification

This is the single source of truth for how Kestrel looks, sounds (haptically) and behaves visually. Agents and contributors follow it for every screen, widget, Live Activity and Watch view.

The look in one line: **pure black, big flat boxes, warm off-white text, and red used only as a soft glow.**

Target: iOS 26+, SwiftUI, dark mode by default. Everything here is achievable with SwiftUI's own views and modifiers. No third-party UI libraries.

---

## 1. Principles

1. **Native first.** Use SwiftUI's own components (`NavigationStack`, `TabView`, `List`, `Form`, `Toggle`, `Picker`, `Gauge`, `Map`, Swift Charts, sheets, menus). Style them; don't rebuild them. When iOS updates, the app should update with it.
2. **Flat and big.** Content lives in large, flat, rounded boxes on a black background. No borders, no strokes, no divider lines, no drop shadows.
3. **Quiet colour.** Two neutrals (black and Bone) do all the work. Red is a glow, never an element.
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
| `Ink` | `#000000` | Text and icons on Bone (light) boxes |
| `InkSecondary` | `#3C3C43` at 75% opacity | Secondary text on Bone boxes |
| `KestrelRed` | `#D02830` | **Glow only** (see 2.2) |

`AccentColor` is set to Bone, so system controls, links and selected tabs tint Bone rather than blue or red.

### Rules

- **Text is always Bone** on dark surfaces and **Ink** on Bone boxes. Never pure white, never red, never grey hex values.
- **Red is only a glow.** No red text, icons, buttons, borders, chart lines, badges or map pins.
- **At most two glowing boxes per screen.** The glow marks what matters most on that screen (live speed, top speed, sorties, the bike itself).
- System-drawn parts (toggle knobs, keyboard, alerts, share sheet, the blue user-location dot on maps) stay as iOS draws them. Don't fight them.
- Toggles use the system default tint.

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
| **Glow box** | `Box` + red radial glow | Bone | The one or two most important items on a screen |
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

### Glow recipe

The glow is a radial gradient drawn inside the box and clipped to its shape, so it looks like light coming from within, not a halo outside.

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
                                colors: [Color.kestrelRed.opacity(0.42), .clear],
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

Glow placement: `.top` for hero numbers, `.topLeading` for stat tiles, `.leading` for list rows, `.bottom` for the bike photo. Opacity range 0.28–0.45; larger boxes use lower opacity.

---

## 4. Typography

Two families only.

| Family | Used for |
| --- | --- |
| **Panchang** (Indian Type Foundry, via Fontshare) | Screen titles, section titles in caps, and the big numbers inside boxes |
| **SF Pro** (system) | Everything else: labels, body, buttons, lists, settings |

### Scale

| Role | Font | Size / weight | Dynamic Type anchor |
| --- | --- | --- | --- |
| Hero number (live speed) | Panchang | 84 pt, Semibold | `.largeTitle` |
| Screen title | Panchang | 28 pt, Semibold, uppercase | `.largeTitle` |
| Box big number | Panchang | 22–44 pt, Semibold | `.title` |
| Small tile number | Panchang | 15–20 pt, Semibold | `.headline` |
| Detail screen title | Panchang | 20 pt, Semibold, uppercase | `.title2` |
| Primary label | SF Pro | 17 pt, Regular / Semibold | `.body` |
| Secondary label | SF Pro | 15 pt | `.subheadline` |
| Meta / units | SF Pro | 13 pt | `.footnote` |
| Tile caption | SF Pro | 11–12 pt | `.caption` |

Load Panchang with `Font.custom("Panchang-Semibold", size: 28, relativeTo: .largeTitle)` so it scales with Dynamic Type.

**Licence handling:** Panchang's free licence allows embedding in an app but does not clearly allow publishing the font files in a public repo. The files live in a git-ignored `Fonts/` folder; the README tells builders to download them from Fontshare. If the files are missing, fall back to `Font.system(size:weight:).width(.expanded)` (SF Pro Expanded), which keeps a similar wide feel.

Numbers use Panchang even inside SF Pro sentences only when they are the headline value of a box. Units next to big numbers are SF Pro, 13 pt, BoneSecondary.

---

## 5. Icons

- **SF Symbols only** (Apple's system icon set, also called Cupertino icons). Use `Image(systemName:)` or `Label`.
- No custom-drawn icons, no icon fonts, no image assets for icons, no emoji.
- Rendering mode: `.monochrome` or `.hierarchical`, tinted Bone (Ink on light boxes).
- Match the symbol weight to the adjacent text weight (`.fontWeight` flows through automatically when icons sit in text).
- Turn arrows use SF Symbols' navigation set (`arrow.turn.up.left`, `arrow.turn.up.right`, `arrow.uturn.left`, `arrow.triangle.turn.up.right.diamond`, roundabout symbols).

The only non-symbol images in the app are the app icon and the rider's own bike photo.

---

## 6. Status and content rules

- **No status dots.** No coloured, pulsing or animated dots anywhere (app, widgets, Live Activity, Watch).
- **Status is plain text:** "Connected" / "Disconnected", "Recording", "Ride detected". Bone for active states, BoneSecondary for inactive.
- **No emoji** anywhere: UI, notifications, Live Activity, widgets, share text, default ride names.
- **No badges or count bubbles** except the system's own app-icon badge (not used by default).
- Default names: "Ride · 7:04 PM" for auto-detected rides, "Sortie · 8:50 AM" for manual recordings.
- Unknown or unavailable values show "—", never 0.
- Lean angle and g-force tiles are hidden (not zero) for rides recorded without the phone mounted.

---

## 7. Liquid Glass

- Glass comes from the system: tab bar, toolbars, navigation bars, sheets, menus and search are left to iOS 26 defaults.
- Add `.glassEffect()` only to controls that float over a map (navigation banner, map buttons), grouped in a `GlassEffectContainer`.
- Never glass on content boxes, never glass on glass.
- Tab bar: Home, Rides, Places, Settings, plus Navigate as the separated search tab (`Tab(role: .search)`). It minimises on scroll (`.tabBarMinimizeBehavior(.onScrollDown)`), and the ride-recording status sits in `.tabViewBottomAccessory`.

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
| Start sortie | `.start` |
| End sortie or ride | `.stop` |
| Ride saved | `.success` |
| Arrived at destination | `.success` |
| Bike connected | **Signature "ignition" pattern** (Core Haptics): two short sharp taps, then a brief low rumble |
| Bike disconnected unexpectedly | `.warning` |
| Error (route failed, pairing failed) | `.error` |
| Ride summary numbers counting up | `.increase` at most every 100 ms, only while the count animates |

**Don'ts:** no haptic on plain navigation taps, list scrolling or tab switches; never loop a haptic; no haptics fired from background events while the app is not in the foreground.

**Apple Watch** turn cues use distinct `WKHapticType` patterns for left and right, one ~300 m before the turn and one at the turn.

---

## 9. Motion

- Use system springs: `.smooth` for layout changes, `.snappy` for toggles and selection, `.bouncy` sparingly (pin drop, ride saved).
- Numbers that change live (speed, RPM) use `.contentTransition(.numericText())`.
- Respect Reduce Motion: replace movement with cross-fades.
- No looping or ambient animations (including the glow; it is static).

---

## 10. Maps and charts

**Maps (MapKit):**
- `.mapStyle(.standard(elevation: .realistic))`, which follows dark mode.
- Route line: Bone, 6 pt (`MapPolyline(...).stroke(.bone, lineWidth: 6)`).
- Pins: SF Symbol markers in Bone. Parked location uses `motorcycle`; pinned places use `mappin`.
- The user-location dot stays system blue.
- Apple Maps' legal attribution must remain visible; floating controls never cover it.

**Charts (Swift Charts):**
- Lines in Bone, 2 pt. Grid lines BoneSecondary at 20% opacity. No fills under lines, no red.
- One series per chart; switch series with a segmented `Picker` (Speed, RPM, Lean, Heart, Gears).
- Scrubbing shows a vertical `RuleMark` and a point; the matching position is highlighted on the ride map.

---

## 11. Accessibility

- Dynamic Type everywhere; boxes grow vertically, never truncate numbers.
- Every icon-only button has an accessibility label.
- Touch targets at least 44 × 44 pt.
- Reduce Transparency: glass falls back automatically; glows drop to 50% opacity.
- Increase Contrast: BoneSecondary becomes full Bone.
- VoiceOver reads numbers with units ("74 kilometres per hour"), never "74 km slash h".

---

## 12. Widgets, Live Activity and Watch

- Same tokens: black background, Bone text, SF Symbols, Panchang for the single headline number.
- No glow in Dynamic Island compact or minimal views (too small); glow allowed on the lock-screen Live Activity's main box.
- No status dots, no emoji.
- Watch: Bone text on black, large Panchang numbers, turn arrow as the main element.

---

## Quick checklist for every screen

- [ ] Black background, content in flat boxes, no borders or dividers
- [ ] All text Bone (or Ink on light boxes); no pure white, no red text
- [ ] Red only as an inner glow, at most two boxes
- [ ] Titles and big numbers in Panchang; everything else SF Pro
- [ ] Icons are SF Symbols only; no emoji
- [ ] Status as plain text; no dots
- [ ] System components used and left to style themselves (glass, toggles, sheets)
- [ ] Haptics only for meaningful events, per the table
- [ ] Dynamic Type, VoiceOver labels and Reduce Motion checked
