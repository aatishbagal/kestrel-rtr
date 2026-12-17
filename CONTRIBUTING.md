# Contributing

Kestrel is not open to code contributions. Development is handled by the author, often with the help of AI coding agents, so pull requests from others will generally not be merged.

Bug reports, bike compatibility reports and suggestions are welcome through [GitHub Issues](https://github.com/aatishbagal/kestrel-rtr/issues). Security problems go through [SECURITY.md](SECURITY.md), not public issues.

Other owners are welcome to fork the repository and build their own copy by following the [README](README.md).

## Branches and commits

- `dev` is the working branch. Every commit lands there first.
- `main` changes only through a pull request from `dev`, merged with a merge commit. Each merge to `main` is a release and gets a tag ([docs/RELEASING.md](docs/RELEASING.md)).
- Commit messages are one line in [Conventional Commits](https://www.conventionalcommits.org/) style (`feat:`, `fix:`, `docs:`, `chore:`, `test:`), with no body and no emojis.
- Files are not deleted. Replaced files move to `deprecated/`.
- Versions only go up: `MARKETING_VERSION` plus a build number, bumped in a separate `chore:` commit.

## No real data in the repository

Nothing from a real bike, rider or phone goes into the repository, its history, an issue or a pull request. That includes:

- Bluetooth captures, traffic logs, HCI snoop logs and capture exports
- Serial numbers, VINs, registration numbers, unique ID bytes, Bluetooth names with digits and peripheral identifiers
- Coordinates of real places, ride routes, odometer readings, costs, fuel exports and document scans
- Names, phone numbers and email addresses
- Code, text or assets from the official app, and font files
- Signing material: certificates, keys, provisioning profiles, team IDs in project files (they belong in `Config/Local.xcconfig`)

Tests and previews use invented values that are obviously made up, such as sequential digits or public landmarks.

## Sharing a traffic log safely

A traffic log helps with protocol questions, but it can identify a bike and its rider.

1. Only share a capture exported with identifiers redacted (the default in Kestrel's Developer tools). Check that `identifiersRedacted` is `true` in the file.
2. Remove anything else that is yours: rider name, odometer values, times and dates you would rather keep private.
3. Do not attach the file to a public issue. Describe what you saw in the issue and say that you have a redacted capture; the author will ask for it privately if it is needed.

## Compatibility reports

Use the **Bike compatibility report** issue template. It asks for the model, model year, cluster type, iOS version and what worked. It does not ask for, and should not contain, serials, VINs, registration numbers, Bluetooth names, locations or ride data.
