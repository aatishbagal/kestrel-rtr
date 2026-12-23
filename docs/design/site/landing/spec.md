# Website: landing page (kestrel.aatish.io)

Status: `draft` (v2, 2026-12-17: option 2 "Showcase", chosen by the owner; taglines rewritten)
Surface id: `site-landing`
Folder: `docs/design/site/landing/`
Files: `mockup.html` (the full page, self-contained, sample data), this spec.

**New area needed:** `docs/design/README.md` has no area for the website. Proposed addition to its area table: `docs/design/site/`, "the public website".

The page is a single static HTML page for kestrel.aatish.io. It presents Kestrel truthfully at its current stage (pre-release, tested on one bike) and points to GitHub and, once it exists, the TestFlight beta. `mockup.html` is the reference: a prompt building the site should reproduce it, keep the copy below word for word, and change nothing in the facts without checking the README.

Superseded: v1 (the first landing page, never saved to the repo) and website options 1 "Black" and 3 "Bone" (not chosen).

## Source of truth for claims

Every claim on the page comes from the repo `README.md` as of 2026-12-17. When the README changes (TestFlight goes live, turn cues on the cluster ship, more bikes are tested), the copy must change with it. Never claim:
- an App Store release;
- turn cues on the cluster (README: not implemented yet);
- support for bikes other than the RTR 160 4V and RTR 200 4V with the Bluetooth (SmartXonnect) cluster;
- any affiliation with TVS Motor Company.

## Structure and copy

The page has a header with a Slate background, then a black body. Copy is final unless marked as an alternative.

### 1. Navigation bar (inside the header)

- Left: the app icon (36 pt, see Assets) and "KESTREL" in Panchang.
- Right: links "Watch" (#watch), "Garage" (#garage), "GitHub" (repo URL).

### 2. Hero (centred)

| Element | Copy |
| --- | --- |
| Headline (h1) | **The ride, at a glance** |
| Intro | Kestrel is an iPhone and Apple Watch app for the TVS Apache RTR 160/200 4V. It connects when you switch the ignition on, shows what the cluster reports and records every ride. |
| Buttons | Primary: "Join the TestFlight beta" (only when the link exists, see TestFlight). Secondary: "View on GitHub" |
| Note | Pre-release, tested on one bike. Unofficial: not affiliated with TVS Motor Company. |
| Picture | The landscape ride dashboard (layout A) on an iPhone, full width up to 980 px, scaled down to fit narrow screens |

Headline alternatives considered, in case the owner prefers one: "Everything the cluster knows, on your iPhone" and "Connects at the ignition. Records every ride." The chosen line avoids a trademark in the headline and matches DESIGN.md's first principle (glanceable).

### 3. Feature rows

Each row has text on one side and a picture on the other; the sides alternate. Below 800 px wide they stack with the text first.

| Row | Heading (h2) | Body | Picture |
| --- | --- | --- | --- |
| 1 | **Readable at arm's length** | Speed, revs up to the redline, gear, riding mode and fuel, live from the cluster. Turn the phone sideways on a handlebar mount and it becomes a dashboard that needs no taps. / Every ride is recorded on its own, or start one by hand as a sortie. | The portrait ride screen on an iPhone |
| 2 (`#watch`) | **The next turn, on your wrist** | Apple Maps guidance on Apple Watch, with a tap before every turn. Left and right feel different, so you can keep your eyes on the road. / A second page shows speed, gear and fuel. | Watch Navigation page and Watch Bike page (46 mm) |
| 3 (`#garage`) | **Fuel, service and papers, sorted** | A fuel log with economy and an estimated range, service intervals with reminders, and documents that remind you before they expire. Bullets: Scans behind Face ID · Import history from CSV · Export rides as GPX, CSV or JSON | A Garage card: Fuel economy, Estimated range (labelled "An estimate, not a bike reading"), Next service, Insurance with a Valid chip |

### 4. Bands

Two `Box`-coloured bands with 32 px corners, each with text on the left and small fact tiles on the right.

| Band | Heading | Body | Tiles |
| --- | --- | --- | --- |
| Privacy | **No account. No server.** | Your rides and garage stay on your iPhone and in your own private iCloud, with no analytics. Kestrel writes only five kinds of record to the bike and refuses anything else. | No account / Open it and ride · No server / Your own iCloud only · Apple only / No third-party code · Open source / Apache 2.0 |
| Demo | **No bike? Try the demo** | Demo mode runs the whole app with a simulated bike. Tap Try without a bike on Home. | iPhone / iOS 26 or later · Apple Watch / watchOS 26, optional · Motorcycle / Apache RTR 200 4V with the Bluetooth cluster |

### 5. Footer

"Kestrel is unofficial and not affiliated with, endorsed by, or connected to TVS Motor Company. TVS, Apache, RTR and SmartXonnect are trademarks of their respective owners. Screens show sample data." On the right: "Privacy · GitHub · Apache License 2.0". "Privacy" opens the privacy policy at `/privacy` (`site/privacy.html`), a plain text page in the same colours.

## TestFlight

The page reads one setting, `SITE.testflight`, at the top of its script. While it is empty, the hero shows the plain text "TestFlight link coming soon" in place of a button: never a button that goes nowhere. When the public TestFlight link is pasted in, the primary button "Join the TestFlight beta" appears.

## Visual design

| Element | Value |
| --- | --- |
| Header background | Slate gradient: `SlateTop` `#3A3F4D` at 0%, `SlateMid` `#1A1C22` at 55%, `Background` `#000000` at 100%; ellipse at 30% across the top. (Slate tokens are proposed in the home screen widget spec) |
| Body background | `Background` `#000000` |
| Text | `Bone` `#DAD8D4`; secondary text `Bone` at 60% (72% on the Slate header, for contrast) |
| Boxes, bands | `Box` `#1C1C1E`; fact tiles `#000000` inside bands |
| Buttons | Primary: `Bone` fill, `Ink` text, capsule, 52 px tall. Secondary: `Bone` at 10%, `Bone` text |
| Red | Only inside the drawn app screens (their glow and the redline). Never on the page itself |
| Display type | Panchang Semibold, uppercase: h1 clamp(40px, 6.4vw, 76px); h2 clamp(24px, 3vw, 34px) |
| Text type | System sans (SF Pro on Apple devices), 17 px body, line height 1.6 |
| Layout | Content up to 1160 px wide, side padding max(5vw, 20px); feature rows a two-column grid with a gap of clamp(28px, 5vw, 72px) |
| Corners | Bands 32 px, tiles 18 px, Garage card 28 px; app screens use DESIGN.md radii |

## Assets

- **App icon:** the full-colour mark (with the red beak) on a near-black rounded square, from `Kestrel/AppIcon.icon/Assets/kestrel-symbol-balanced.svg`. Used in the navigation bar. Also use it as the favicon and the Apple touch icon.
- **Screens:** drawn in HTML and SVG, not screenshots, from the same drawing code as the design mockups (tachometer, fuel gauge, riding mode strip, Watch pages). The landscape dashboard follows `docs/design/app/ride-dashboard-landscape/` layout A. The prompt may replace them with real screenshots from the app in demo mode, at the same sizes, once the screens match.
- No TVS logos, bike photos or brand artwork anywhere.

## Fonts

Panchang loads from Fontshare (`https://api.fontshare.com/v2/css?f[]=panchang@600&display=swap`). Checked 2026-12-22: the ITF Free Font License 2.0 allows use on websites; the font files still cannot be published in the repository. The fallback is the system sans with `font-stretch: expanded`.

## Behaviour

- One page, no client-side routing; anchors `#watch` and `#garage`.
- The landscape dashboard scales to the width of its container (it is drawn at 956 × 440 px and scaled down, never up).
- No analytics, no cookies, no third-party scripts. The only outside request is the Fontshare stylesheet.
- Respect `prefers-reduced-motion` (the page has no animation).
- Static hosting: one `index.html`; any static host works.

## Meta

- `<title>`: "Kestrel for the RTR 160/200 4V"
- `description`: "Kestrel is an unofficial native iPhone and Apple Watch app for the TVS Apache RTR 160/200 4V. Not affiliated with TVS Motor Company."
- `theme-color`: `#0D0D10`
- **Not yet designed:** a social preview image (Open Graph). Suggest the hero (headline and dashboard) at 1200 × 630, as a follow-up.

## Responsive

| Width | Changes |
| --- | --- |
| Above 800 px | Feature rows side by side; bands two columns |
| 800 px and below | Rows and bands stack; text above pictures |
| 420 px and below | The iPhone picture scales to 90%; fact tiles one column |

No horizontal scrolling at 360 px; checked at 390 and 1440 px.

## Accessibility

- One h1; h2 for each row and band.
- Drawn screens are decorative (`aria-hidden` on their graphics) with a caption ("Screens show sample data" in the footer); the facts they show are also in the text.
- Contrast: Bone on Black 14.8 : 1; secondary text on the Slate header at 72% (4.7 : 1 at the lightest point).
- Links and buttons at least 44 px tall in their tappable area, with visible focus rings.

## Not buildable

Not applicable (web). Everything is plain HTML and CSS with a little script.
