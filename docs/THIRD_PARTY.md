# Third-party material

Kestrel's code has no third-party dependencies. The Swift packages in `Packages/` are part of this repository. This file lists the material from others that the app uses or refers to.

## Fonts

| Font | Use | Source | Licence | In this repository |
| --- | --- | --- | --- | --- |
| Panchang (Semibold) | Titles and large numbers | [Fontshare](https://www.fontshare.com/fonts/panchang) | [ITF Free Font License 2.0](https://www.fontshare.com/licenses/itf-ffl): free to use and embed in apps, no credit required; the font files may not be changed or published here | No. `Kestrel/Fonts/` is git-ignored; without the file the app uses SF Pro Expanded |
| SF Pro | All other text | Apple, part of iOS and watchOS | Apple's terms for system fonts | No, provided by the system |

## Icons and images

| Material | Source | Licence |
| --- | --- | --- |
| SF Symbols | Apple, used through the system | Apple's SF Symbols licence terms |
| `kestrel.mark` custom symbol, Kestrel mark and app icon (`Kestrel/AppIcon.icon`, `Kestrel/Assets.xcassets`, `docs/design/shared/kestrel-mark`, `docs/images/kestrel-icon.png`) | Made for this project | Apache License 2.0, as the rest of the repository |
| `DeveloperBackground` image, also `site/assets/atsh-card-bg` | Made by the author | Apache License 2.0 |
| ATSH monogram (`ATSHMark.swift`, `site/assets/atsh-symbol.svg`) | The author's personal mark | Apache License 2.0 |

The two Kestrel mark SVG files carry an embedded content credentials (C2PA) manifest from the tool used to create them.

## Maps and services

Maps, search, routes and map imagery come from Apple MapKit at run time. Their attribution is shown by MapKit in the app. Nothing from MapKit is stored in this repository.

## Sounds

Kestrel currently has no sound files. Sounds added later will be listed here with their source and licence.

## Protocol information

The cluster protocol notes in `docs/PROTOCOL.md` are written in this project's own words, from the author's own Bluetooth scans and captures and from analysis of the official app for interoperability. No code, text, images or other assets of the official app are included in this repository.
