# Security policy

## Reporting a vulnerability

Please report security problems privately, not in a public issue:

- GitHub private vulnerability reporting on this repository (Security tab, Report a vulnerability), or
- Email: PLACEHOLDER: security contact address

Include what you found, how to reproduce it and which version or commit you used. Leave out personal data, serials and captures from a real bike unless they are needed, and redact them if they are.

You can expect an acknowledgement within PLACEHOLDER: response time. Kestrel is maintained by one person in their spare time; there is no bug bounty.

## Scope

In scope:

- The Kestrel iOS app, widgets extension and Apple Watch app in this repository
- The Swift packages in `Packages/`
- Anything that could make Kestrel write something other than the documented records to a motorcycle, leak a rider's data (location, rides, documents, identifiers) or expose it to other apps

Out of scope:

- The motorcycle, its cluster firmware and the official manufacturer app
- Apple frameworks and services (Core Bluetooth, MapKit, CloudKit, iCloud)
- Problems that need a jailbroken or otherwise modified device

## What Kestrel writes to the bike

Kestrel writes only the typed records listed in the README (device name, phone status, start of telemetry, time, rider name), through one function that refuses anything else. It never sends firmware, OTA updates or reset commands, and never replays captured or unknown bytes. A way around this is a security problem; please report it.

## Supported versions

Only the latest tagged release on `main` and the current `dev` branch receive fixes.
