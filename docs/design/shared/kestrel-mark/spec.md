# Kestrel mark, one colour (shared element)

Status: `draft` (v1, 2026-12-15)
Folder: `docs/design/shared/kestrel-mark/`
Files: `kestrel-mark.svg` (the artwork), `mockup.html` (where it is used), this spec.

## What it is

The five wing shapes of the app icon, drawn in one colour. The shapes are copied unchanged from `Kestrel/AppIcon.icon/Assets/kestrel-symbol-balanced.svg`: same polygons, same coordinates. Only the fill changes, from the icon's gradient (`#E4E2DE` to `#DAD8D4` to `#D02830`) to one flat colour.

The `viewBox` is `230 300 564 424`: the shapes' bounds (x 238–786, y 308.4–715.6) with about 8 units of margin. That makes the artwork 1.33 : 1 (wide), so at a given height it is 1.33 times as wide.

## Where it is used

| Surface | Use | Size |
| --- | --- | --- |
| iOS home screen widget (`widgets/home-screen/`) | Icon of the Start sortie button | 18–20 pt wide |
| iOS lock screen widgets (`widgets/lock-screen/`) | Centre of the Sortie circular widget, inside the fuel ring | 30 pt wide |
| iOS controls (`widgets/controls/`) | Symbol of the Sortie control when off | 26 pt wide |

The full-colour icon artwork (with the red beak) stays where it already is: the app icon and the Home screen mark (SCREENS_AND_DATA.md 3.3). This one-colour mark is for places that take a symbol.

## Rules

- One colour only: `Bone` on dark surfaces, `Ink` on light boxes (the Start sortie button), and whatever the system applies in tinted, clear, lock screen and Control Center rendering. Never red: red stays a glow (DESIGN.md 2).
- Never redraw, stretch or rotate the shapes, and never add an outline.
- Minimum size: 14 pt wide. Below that the inner wings merge.
- It is not a status indicator and never animates.

## How to build it

`kestrel-mark.svg` is the artwork. The app needs it as a **custom SF Symbol** so that widgets, the lock screen and controls can tint and size it like any other symbol:

1. In the SF Symbols app, export a template for any similar symbol (for example `bird`) as an SVG.
2. Paste the five polygons into the template's glyph layers (Ultralight-S, Regular-S and Black-S are enough; SF Symbols interpolates the rest), aligned to the template's cap-height guides. The shapes are already filled, so every weight uses the same shapes.
3. Validate the template in SF Symbols, then drag it into the asset catalog of every target that shows it: the app, the widget extension and the controls extension. Name it `kestrel.mark`.
4. Use it with `Image("kestrel.mark")` (a custom symbol image), or `Label("Start sortie", image: "kestrel.mark")`. In controls: `Label("Sortie", image: "kestrel.mark")`.

Until the symbol exists, `kestrel-mark.svg` can go in the asset catalog as a template image (Render As: Template Image, Preserve Vector Data on). That tints correctly but does not follow symbol weights or Dynamic Type. Controls require a real symbol: **verify** that a template image is refused there.

## Proposed new token

| Token | Value | Reason |
| --- | --- | --- |
| `KestrelMarkSymbol` | Custom symbol `kestrel.mark`, from `kestrel-mark.svg` | **Exception to DESIGN.md 5** ("SF Symbols only, no custom-drawn icons"). Owner's request, 2026-12-12. The shapes are the app icon's, which DESIGN.md already allows as the one non-symbol image |

## Accessibility

The mark is never the only label. Buttons that carry it always have a text label or an accessibility label ("Start sortie"). On its own it is hidden from VoiceOver (`.accessibilityHidden(true)`).

## Not buildable

Nothing. Making the custom symbol is a manual step in the SF Symbols app (above); it can't be generated from code.
