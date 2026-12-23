# App review notes (draft)

Draft text for App Store Connect. Replace the placeholders before submitting; keep personal details out of this file, the repository is public.

## What Kestrel is

Kestrel is a companion app for the TVS Apache RTR 200 4V motorcycle. It connects over Bluetooth Low Energy to the bike's own instrument cluster, shows what the bike reports (speed, RPM, gear, fuel level, odometer, riding mode), records rides, keeps a fuel, service and document log, and gives turn by turn navigation on the phone and Apple Watch.

It is an independent project, not affiliated with or endorsed by TVS Motor Company. There is no account, no sign-in, no purchase and no server of ours. Records are stored on the phone and in the user's private iCloud.

## What it needs

Live data needs that specific motorcycle with its Bluetooth cluster, ignition on, next to the phone. No other accessory works. **Everything can be reviewed without the bike, in demo mode.**

## How to look around without a bike

1. Open Kestrel. iOS asks for Bluetooth and location. Either answer is fine, demo mode needs neither.
2. On **Home**, tap **Try without a bike**. The same button is in Settings > Pair bike, and there is a **Demo mode** switch in Settings > Try without a bike.
3. A "Demo" bar stays at the top of every tab. **Exit demo** in it ends demo mode after a confirmation.

| Tab | In demo mode |
| --- | --- |
| Home | A simulated bike, connected, with odometer, fuel, riding mode, range and efficiency. Start sortie, then Slide to start, records a simulated ride: the speed, RPM and gear move on the ride screen. Turn the phone sideways for the landscape dashboard. Slide to end ride saves it. |
| Rides | Ten sample rides and any simulated ride, with a map, charts, share image and export. The route is an invented loop in the open ocean, so the map behind it is plain blue. |
| Settings | Works. Pairing, cluster settings, reminders, the scan lock and Apple Watch say "Not available in demo". |
| Garage | Sample fill-ups, a service entry and two documents. Entries can be added and edited. Scans say "Not available in demo". |
| Navigate | Sample places, search among them, a made-up route and turn by turn guidance with voice. The phone's location, Apple Maps search and walking directions are not available. |

Demo mode does not use Bluetooth and asks for no permission. Its data is made again each time it starts, is kept apart from the user's records, and is removed on exit. Widgets, notifications, Live Activities and the Watch app do not show it.

## Permissions and when they are asked for

| Permission | When | Why |
| --- | --- | --- |
| Bluetooth | First launch | To find and reconnect to the paired bike, also in the background |
| Location | First launch when Detect rides automatically is on (the default), otherwise at the first sortie or route. iOS asks for While Using first and offers Always later | To record the route and guide the rider, also with the phone locked. Always lets Kestrel record a ride that starts while it is in the background |
| Notifications | When the user turns reminders on | Ride recorded, document and service reminders. Local only |
| Camera | When the user scans a document | Photo of a document the user keeps in the app |
| Face ID | When the user opens a document scan | Keeps scans private |
| Health, on Apple Watch | When a ride starts with the Watch app open | Runs a workout so that the Watch stays awake for turn cues. Discarded at the end, nothing is saved to Health |

Background modes: Bluetooth (the bike connection), location (recording and guidance) and remote notifications (iCloud sync of the user's own records; Kestrel sends no push notifications).

## Privacy policy

https://kestrel.aatish.io/privacy

## Contact

- Name: PLACEHOLDER
- Email: kestrel@aatish.io
- Phone: PLACEHOLDER
