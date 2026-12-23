# Website

The website is one static page for kestrel.aatish.io, plus the privacy policy at kestrel.aatish.io/privacy. Its source is the `site/` folder of this repository; Cloudflare Pages serves that folder as it is, with no build step. The design is in [`docs/design/site/landing/`](design/site/landing/): `spec.md` holds the copy and the rules, `mockup.html` the layout.

## What is in `site/`

| Path | What it is |
| --- | --- |
| `index.html` | The page. Copy, structure and the one script (the `SITE` settings) |
| `site.css` | All styles. Colours are custom properties at the top |
| `privacy.html` | The privacy policy. Cloudflare serves it at `/privacy` |
| `404.html` | The page Cloudflare shows for an unknown address |
| `_headers` | Cloudflare Pages headers: security, Content-Security-Policy, caching |
| `robots.txt`, `sitemap.xml` | For search engines |
| `assets/` | The icon, favicons, the social image `og.png` and the pictures in `assets/screens/` |
| `tools/` | Checks and picture tools. Deployed with the site but not linked or indexed |

The page loads one thing from outside: the Fontshare stylesheet for Panchang. The Panchang files are never committed or self-hosted, because the ITF Free Font License does not allow them to be redistributed from a public repository. Without the stylesheet the page falls back to the system font, expanded.

## Changing the site

1. Edit `site/index.html` (copy and structure) or `site/site.css` (look).
2. Run the checks: `site/tools/check.sh --fix`. It updates the script hash in `_headers` and the `?v=` stamps on the pictures, then checks everything.
3. Preview: `cd site && python3 -m http.server 8000`, then open http://localhost:8000. Opening `site/index.html` straight from Finder also works. Neither preview applies the headers in `_headers`; Cloudflare's preview deployment of `dev` does.
4. Commit on `dev`, then merge to `main` by pull request. Cloudflare deploys `main`.

### The copy follows the README

Every claim on the page comes from the repository's `README.md`. When the README changes (TestFlight goes live, more bikes are tested, turn cues on the cluster ship), the page changes with it, and `docs/design/site/landing/spec.md` is updated first. The page must never claim an App Store release, turn cues on the cluster, support for other bikes, or any affiliation with TVS Motor Company; `check.sh` looks for these.

### The privacy policy

`site/privacy.html` describes what the app really does. When a change adds a permission, a kind of stored data, an outside service or a new record sent to the bike, update it and its "Last updated" date in the same pull request. App Store Connect needs its address, `https://kestrel.aatish.io/privacy`. In the local preview open `/privacy.html`; the address without `.html` works only on Cloudflare.

### The TestFlight link

At the bottom of `site/index.html` is one settings object:

```js
const SITE = {
  github: 'https://github.com/aatishbagal/kestrel-rtr',
  testflight: '',
};
```

While `testflight` is empty, the hero shows the plain text "TestFlight link coming soon". Paste the public TestFlight link between the quotes and the "Join the TestFlight beta" button appears in its place. Then run `site/tools/check.sh --fix`: the script changed, so its hash in `_headers` must change too, or browsers block it.

### Pictures

The pictures are PNG files with a WebP copy. Each is stored at twice its size on the page, and `check.sh` fails when a file and its `width` and `height` disagree.

| File | Shown at | Picture | Source |
| --- | --- | --- | --- |
| `assets/screens/dashboard` | 956 × 440 | Landscape ride dashboard while navigating (hero) | App screenshot, SF Pro Expanded for now |
| `assets/screens/ride` | 300 × 652 | Portrait ride screen | App screenshot, SF Pro Expanded for now |
| `assets/screens/garage` | 300 wide | Garage boxes: fuel, service, documents | App screenshot, SF Pro Expanded for now |
| `assets/screens/widget-small`, `widget-medium` | 170 × 170, 364 × 170 | Home Screen widget, small and medium | Screenshot from the simulator's home screen |
| `assets/screens/watch-nav`, `watch-bike` | 208 × 248 | Watch Navigation and Bike pages, 46 mm | Drawn from the Watch mockups: demo mode does not run on the Watch |

Every picture shows invented demo data only: no real name, place, odometer, registration, device name or notification. The pictures hold no metadata either; `check.sh` fails on EXIF, XMP or text chunks.

#### Screenshots from the app

`site/tools/screenshots/capture.sh` takes them in the iOS Simulator with the app in demo mode, through the UI test target `KestrelScreenshots`. It needs Xcode, Google Chrome, `cwebp` (Homebrew's `webp` package) and the Panchang font file in `Kestrel/Fonts/`; without the font the app falls back to SF Pro Expanded and the pictures would not match the brand.

```sh
site/tools/screenshots/capture.sh
```

What it does:

1. Creates or erases the simulator "Kestrel Screenshots" (iPhone 17 Pro Max, newest iOS), then sets British English (24-hour clock), dark mode, Reduce Motion and a clean status bar with the live time.
2. Runs `SiteScreenshots`: opens the Garage, starts navigation to the demo Home, starts a sortie, then saves frames while the simulated bike rides at 60 to 80 km/h in third or fourth gear: 8 in landscape, 24 in portrait.
3. Writes the widgets' snapshot file with invented values (`widget-snapshot.py`; demo mode itself feeds no widgets), then runs `WidgetScreenshots`, which turns the app icon into the small and then the medium widget.
4. Crops and scales the pictures, removes their metadata, makes the WebP copies, renders `og.png` and runs `check.sh --fix`.

The frames go to a work folder (`$TMPDIR/kestrel-site-screens`, or `KESTREL_SCREENS_WORK`). The script uses the first frame of each burst, which may not be the best: the portrait RPM tile animates every change, so many portrait frames have a blurred digit. Open `frames/index.html` in the work folder, choose sharp frames, and apply them without capturing again:

```sh
PICK_DASHBOARD=02 PICK_RIDE=20 site/tools/screenshots/capture.sh --reuse
```

`--draft` captures without the font check and changes nothing in `site/`. If the Garage picture comes out a different height, set its `height` to what `check.sh` reports; an odd pixel height cannot be halved, so trim one row first.

#### Drawn pictures

`site/tools/screenshots/drawn.html` draws screens from the design mockups; `drawn.sh` renders them with Google Chrome:

```sh
site/tools/screenshots/drawn.sh site/assets/screens watch-nav watch-bike
for f in site/assets/screens/watch-*.png; do cwebp -quiet -q 90 -m 6 "$f" -o "${f%.png}.webp"; done
site/tools/check.sh --fix
```

Keep each picture under about 300 KB; `check.sh` lists the sizes and the page weight.

After the hero picture changes, render the social image again with `site/tools/og.sh` (`capture.sh` does this itself). It draws `site/tools/og.html`, the page's own hero, to `site/assets/og.png` at 1200 × 630.

## Cloudflare Pages setup (owner's manual steps)

Nothing here is automated, and no CI workflow deploys the site.

1. In the Cloudflare dashboard, go to Workers & Pages, Create, Pages, Connect to Git, and choose the GitHub repository `kestrel-rtr`. It can still be private.
2. Production branch: `main`.
3. Framework preset: None. Build command: empty. Build output directory: `site`.
4. Build watch paths: include `site/*` only, so a commit that touches nothing under `site/` does not deploy.
5. Preview deployments: on for `dev` (branch deployments), so a change can be checked at its preview address before it reaches `main`.
6. Custom domains: add `kestrel.aatish.io` in the Pages project. If `aatish.io` is on Cloudflare, the DNS record is added for you; otherwise add the CNAME Cloudflare shows at your DNS host.
7. SSL/TLS: Always Use HTTPS on.
8. Leave Web Analytics and every other tracking feature off. The page promises no analytics.

## Going live, in order

1. Optional: take the iPhone pictures again with Panchang in `Kestrel/Fonts/` (see Pictures). The ones on the page are app screenshots taken without it, so their titles and numbers are in SF Pro Expanded.
2. Merge `dev` to `main` by pull request.
3. Cloudflare deploys `main`. Check https://kestrel.aatish.io: the page, the 404 page, the favicon and the headers (for example `curl -sI https://kestrel.aatish.io`).
4. Make the repository public.
5. Replace the placeholders: the TestFlight link in `SITE.testflight`, the website and TestFlight lines in `README.md`, and the security contact in `SECURITY.md`.

Until the repository is public, every "GitHub" and "View on GitHub" link on the page leads to a 404 on GitHub.
