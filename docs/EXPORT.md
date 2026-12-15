# Ride log export

Kestrel exports recorded rides as files the rider can open in a spreadsheet, a text editor or a map app. Exports start only from the rider's own tap, are built on the phone and go to the system share sheet. Nothing is uploaded, and export contents are never written to the app's logs, the traffic log or the capture export. Logs record counts only.

## Where

- **Ride detail, More menu:** Export GPX, Export ride log (CSV), Export ride log (JSON). The section reads "The export contains your route and ride data." The CSV and JSON files are built off the main thread when the share sheet asks for them.
- **Settings, Rides, Export all rides:** one zip of every ride, oldest first, with each ride as CSV, JSON and GPX (GPX only when the ride has GPS positions), the documents list (`documents.csv`) when there are documents, and a `README.txt` describing the files and columns. It shows progress ("12 of 140") with a Cancel button, then **Share all rides**. With no rides it says so. Rides are read and written one at a time, so memory use does not grow with the number of rides.

- **Garage, Documents, Export menu:** Export documents list (CSV), the same list as a file of its own (`Kestrel documents.csv`).

Files are written to the app's temporary folder and replaced by later exports.

## File names

The ride's name with `/ \ : ? % * | " < >`, line breaks and control characters replaced by hyphens, leading dots removed, cut to 80 characters (`Ride · 8-50 AM.csv`). When nothing is left, the start date and time: `2030-01-01 12.00.csv`. In the zip every file starts with the start date and time in the phone's time zone (`2030-01-01 12.00 Ride · 12-00.csv`), with ` 2`, ` 3` added to repeated names. The zip is `Kestrel rides <date>.zip`.

## Common rules

- Times are ISO 8601 in UTC with milliseconds (`2030-01-01T12:00:01.250Z`), so daylight saving changes do not affect them.
- Numbers use a dot for decimals and no thousands separator whatever the phone's language, rounded to the places below with trailing zeros dropped.
- Speeds are km/h, distances and altitude metres, angles degrees. Gear 0 is neutral.
- Samples are sorted by time.
- A value that was not recorded is an empty CSV cell or a JSON `null`. Rides recorded without the bike have no RPM, gear or bike speed; altitude, lean, acceleration and heart rate are empty unless they were recorded.

## Sample columns

The CSV header and the JSON `samples.columns`, in this fixed order. New columns are only ever added at the end.

| # | Column | Unit and notes | Decimals |
| --- | --- | --- | --- |
| 1 | `time_utc` | Sample time, UTC | ms |
| 2 | `elapsed_s` | Seconds since the ride's first sample | 3 |
| 3 | `latitude` | Degrees, WGS 84; empty without a GPS fix | 7 |
| 4 | `longitude` | Degrees, WGS 84; empty without a GPS fix | 7 |
| 5 | `altitude_m` | Metres | 1 |
| 6 | `speed_kmh` | The bike's speed, or GPS when the bike was not connected (as the app shows it) | 2 |
| 7 | `gps_speed_kmh` | GPS speed | 2 |
| 8 | `bike_speed_kmh` | Speed reported by the bike | 2 |
| 9 | `rpm` | Engine RPM | 0 |
| 10 | `gear` | 0 is neutral | 0 |
| 11 | `riding_mode` | Mode name in force at the sample (from the mode changes); empty before the first report or when the value is unknown | |
| 12 | `riding_mode_code` | The mode byte the bike sent | 0 |
| 13 | `heart_rate_bpm` | Beats per minute | 0 |
| 14 | `course_deg` | GPS direction of travel from true north | 1 |
| 15 | `gps_accuracy_m` | Horizontal accuracy of the fix | 1 |
| 16 | `lean_deg` | Lean angle (phone mounted only) | 1 |
| 17 | `longitudinal_g` | Acceleration along the bike (phone mounted only) | 3 |
| 18 | `lateral_g` | Acceleration across the bike (phone mounted only) | 3 |

## CSV

UTF-8, comma separated, one header row then one row per sample, CRLF line ends, quoted per RFC 4180 (cells with commas, quotes or line breaks are quoted, quotes doubled). A ride with no samples is the header row alone.

## JSON

One object, keys in this order:

| Key | Contents |
| --- | --- |
| `format` | `"kestrel-ride-log"` |
| `schema_version` | `1`; raised only when a key changes meaning or is removed |
| `app_version` | Kestrel's version and build, for example `"0.24.0 (30)"` |
| `ride` | `name`, `kind` (`auto` or `sortie`), `start_utc`, `end_utc`, `elapsed_s`, `moving_time_s`, `distance_m`, `average_speed_kmh`, `top_speed_kmh`, `max_rpm`, `best_0_to_60_s`, `max_lean_deg`, `max_g`, `altitude_gain_m`, `max_altitude_m`, `average_heart_rate_bpm`, `max_heart_rate_bpm` (null when not stored), `phone_mounted`, `sample_count` |
| `mode_changes` | `[{ "time_utc", "mode", "mode_code" }]`, oldest first; the first is the mode when recording started; `mode` is null for an unknown value |
| `samples` | `{ "columns": [...], "rows": [[...], ...] }`, one array per sample in the column order above |
| `heart_rate` | Only when samples have heart rate: `average_bpm`, `min_bpm`, `max_bpm`, `sample_count`, `columns` (`time_utc`, `heart_rate_bpm`) and `rows` |

## GPX

Unchanged GPX 1.1: track name, and per point latitude, longitude, elevation when recorded and time. Bike data (speed, RPM, gear, mode, heart rate) is not added as GPX extensions, because readers that validate against the GPX schema can reject unknown elements; the CSV and JSON files carry it.

## Documents list

`documents.csv`: UTF-8, comma separated, CRLF line ends and RFC 4180 quoting like the other files. One header row, then one row per document, the first to expire first, archived ones included.

| Column | Contents |
| --- | --- |
| `kind` | `puc`, `insurance` or `custom` |
| `custom_name` | The rider's name for a custom document, otherwise empty |
| `issue_date` | `2030-01-01`, or empty |
| `expiry_date` | `2030-01-01` |
| `cost` | Number with a dot for decimals, or empty |
| `currency` | Currency code from Settings, empty without a cost |
| `has_notes` | `true` or `false`; the text itself is not exported |

Dates are calendar days in the phone's time zone.

## Not exported

Document numbers, providers, the text of document notes, and scans. A scan leaves the app only when the rider opens it and shares that one scan.

The bike's unique ID, advertised name, Bluetooth peripheral identifier and serial, raw Bluetooth traffic, the rider name sent to the cluster, account or iCloud details, the navigation destination (which can be an address), the route thumbnail and the app's internal ride ID. The capture export stays in Developer mode.

The formatting code is in FuelKit (`Sources/FuelKit/RideLog/`), with tests in `RideLogTests.swift`.
