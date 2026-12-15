# Importing fuel and service history

Kestrel can bring in fill-ups and service entries from a CSV file exported by another fuel-tracking app, or from Kestrel's own exports. The import lives on the Fuel log screen in the Garage tab: **Import**, then **Import from CSV file**.

The file is read on the phone only. It is never uploaded, kept, logged or written to the traffic log, the capture export or any analytics. Logs record counts only.

## Supported files

- Comma, semicolon or tab separated text, detected from the header row.
- RFC 4180 quoting: quoted cells, doubled quotes inside them and line breaks inside quoted cells.
- UTF-8 with or without a byte order mark, UTF-16 with a byte order mark, or Windows Latin 1. CRLF or LF line ends.
- Up to 5 MB. Larger files are refused with a plain message.
- One file may hold both fill-ups and service entries when a column gives each row's type (`Type`, `Kind`, `Category` and similar). Rows whose type reads as fuel (`Gas`, `Fuel`, `Petrol` and similar) become fill-ups, rows that read as service (`Service`, `Maintenance`, `Repair`) become service entries, and other rows are skipped and counted. Without a type column Kestrel asks whether the file holds fill-ups or service entries.
- Rows need not be in date order; they are sorted after reading.

## Mapping columns

Each column is matched to a Kestrel field from its header, case-insensitively, using the synonym table in `Packages/FuelKit/Sources/FuelKit/Import/ImportVocabulary.swift`. The fields are: row type, date, time, odometer, volume, price per litre or gallon, total cost, fill type, partial fill (yes or no), missed previous fill (yes or no), brand, notes, vehicle and service names.

The mapping screen lists every column with its detected field, which can be changed or set to **Ignore**, and previews the first five rows. It says which columns will not be imported, by their own header names.

A column of economy computed by the other app (`km/L`, `MPG`, `L/100km` and similar) is never imported: Kestrel works out economy itself.

## Options

Detected from the data and editable before anything is saved:

- **Date format:** year first (`2030-01-31`, also full ISO 8601 timestamps), day first (`31/01/2030`) or month first (`01/31/2030`). When every date fits both day first and month first, Kestrel asks rather than guess. A date without a time is placed at midday.
- **Time format:** 12 hour (`7:00 PM`; 12 AM is midnight, 12 PM is noon) or 24 hour. The time can come from its own column or from the date cell.
- **Numbers:** the decimal mark, dot or comma, detected from the data; the other mark is read as a thousands separator. Currency symbols, unit letters and spaces are stripped. Negative values are refused.
- **Odometer:** kilometres or miles. One mile is 1.609344 km.
- **Volume:** litres, US gallons (3.785411784 L) or UK gallons (4.54609 L).
- **Vehicle:** when a vehicle column holds more than one name, which one to import (the most frequent by default), or all. The name only chooses rows and is not saved.

Money is read as a plain number in the currency set in Settings, Fuel. A currency symbol in the file is only a label.

### Fill type

`Full` is a full tank, `Partial` is a partial fill. `Reset`, `Missed` or another word for a break (no previous fill is known) becomes a full tank with **Missed previous fill-up** on, so the tank before it is left out of the economy figures. Yes or no columns for partial or missed fills are read too. When there is no total cost, it is worked out from the price per litre or gallon and the volume.

### Service names

One service row becomes one service entry with all its names and the row's total cost. The names cell is read with this rule:

1. A cell holding a semicolon is split on semicolons only. Kestrel's own service export uses them.
2. Otherwise it is split on commas, and a piece is joined back to the one before it, with ", ", when the piece is a qualifier (Front, Rear, Left, Right) or the joined text is a known name that contains a comma. "Brake Pads, Front" stays one name.
3. Each name becomes Kestrel's preset when it matches one or a synonym case-insensitively (tyre and tire spellings, for example). Any other name is kept exactly as written and offered again in the service sheet.

The presets and synonyms are in `Packages/FuelKit/Sources/FuelKit/Service/ServiceNames.swift`.

## Checks

Rows are skipped, and listed with their row number, the reason and the cell that failed (shortened), when:

- the date is missing or cannot be read;
- the odometer is missing, cannot be read or is below zero;
- a fill-up's volume is missing or not above zero;
- a cost is below zero or cannot be read;
- a fill type or yes or no value is not recognised;
- a service row has no service names.

An odometer that goes backwards against the entry before it is imported with a warning: the economy figures already leave such a tank out.

## Duplicates

A row matching a record already in the log, or an earlier row of the same file, is skipped and counted. Fill-ups match on date and time to the minute, odometer and volume; service entries on date, odometer and the same set of names. Existing records are never changed.

## Preview, import and undo

Before anything is saved, the preview shows the fill-ups and service entries to be added, the duplicates and skipped rows, the date and odometer ranges, the columns not imported and the first rows as they will appear. **Import** saves in the background. Every record of one import carries the same batch id. A failed or cancelled import saves nothing.

The result sheet offers **Undo this import**, which, after a confirmation, removes only that import's records. The last import can also be undone from the Import menu on the Fuel log screen, including after Kestrel restarts, until another import is made. Only the batch id is kept for that.

## Never imported

Location, tags, payment type, tyre pressure, octane, the vehicle name, computed economy, and any column set to Ignore. Only fill-ups and service entries are imported. The documents list Kestrel exports (see `EXPORT.md`) is for reading elsewhere and cannot be imported back.

## Round trip

Kestrel's own fuel export (all fields) and service export can be imported back and give the same records.
