import Foundation

// What a column of an imported file can become in Kestrel.
public enum ImportField: String, CaseIterable, Hashable, Sendable, Identifiable {
    case rowType
    case date
    case time
    case odometer
    case volume
    case pricePerUnit
    case totalCost
    case fillType
    case partialFill
    case missedFill
    case brand
    case notes
    case vehicle
    case serviceNames

    public var id: Self { self }

    public var title: String {
        switch self {
        case .rowType: "Row type"
        case .date: "Date"
        case .time: "Time"
        case .odometer: "Odometer"
        case .volume: "Volume"
        case .pricePerUnit: "Price per litre or gallon"
        case .totalCost: "Total cost"
        case .fillType: "Fill type"
        case .partialFill: "Partial fill (yes or no)"
        case .missedFill: "Missed previous fill (yes or no)"
        case .brand: "Brand"
        case .notes: "Notes"
        case .vehicle: "Vehicle"
        case .serviceNames: "Service names"
        }
    }
}

// Every word the import recognises, in one place. Header text is compared after lowercasing, turning
// underscores and hyphens into spaces and collapsing spaces; a unit in brackets at the end is also tried
// without the brackets ("Odometer (mi)" reads as "odometer").
public enum ImportVocabulary {
    public static let headerSynonyms: [ImportField: [String]] = [
        .rowType: ["type", "entry type", "record type", "row type", "kind", "category"],
        .date: ["date", "fill date", "fuelup date", "fuel up date", "service date", "day", "date time", "datetime", "timestamp"],
        .time: ["time", "time of day"],
        .odometer: ["odometer", "odometer km", "odometer mi", "odo", "odometer reading", "kilometres", "kilometers", "km", "miles"],
        .volume: ["litres", "liters", "litre", "liter", "l", "volume", "quantity", "fuel amount", "fuel quantity", "gallons", "gallon", "gal"],
        .pricePerUnit: [
            "cost/liter", "cost/litre", "cost per liter", "cost per litre", "price per liter", "price per litre",
            "price/liter", "price/litre", "price/l", "unit price", "price", "cost/gallon", "cost per gallon",
            "price per gallon", "price/gallon", "price/gal",
        ],
        .totalCost: ["total cost", "total", "cost", "total price", "amount paid", "total amount", "amount"],
        .fillType: ["filled up", "fill type", "full", "full tank", "full fill", "fill"],
        .partialFill: ["partial", "partial fill", "partial fuelup", "partial fuel up", "partial fillup"],
        .missedFill: ["missed", "missed fill", "missed fuelup", "missed fuel up", "missed previous fill", "missed previous fuelup"],
        .brand: ["brand", "gas brand", "fuel brand", "petrol brand", "station brand"],
        .notes: ["notes", "note", "comment", "comments", "memo", "remarks"],
        .vehicle: ["vehicle", "vehicle name", "bike", "motorcycle", "car"],
        .serviceNames: ["services", "service", "service names", "service types", "service items", "work done", "items"],
    ]

    // Columns another app computed from the rest. Kestrel works these out itself, so they are left out
    // without asking.
    public static let computedColumns: Set<String> = [
        "km/l", "kmpl", "km per litre", "km per liter", "mpg", "l/100km", "l/100 km", "economy", "fuel economy", "efficiency",
    ]

    // Row type values.
    public static let fuelTypes: Set<String> = [
        "gas", "fuel", "petrol", "gasoline", "diesel", "fill", "fill up", "fillup", "fill-up", "fuel up", "fuelup",
        "fuel-up", "refuel", "refuelling", "refueling",
    ]
    public static let serviceTypes: Set<String> = ["service", "services", "maintenance", "repair", "servicing"]

    // Fill type values. A break means no previous fill is known: the first entry, a reset or a missed fill.
    public static let fullValues: Set<String> = ["full", "filled", "full tank", "fill", "yes", "y", "true", "1"]
    public static let partialValues: Set<String> = ["partial", "partial fill", "top up", "top-up", "topup", "not full", "no", "n", "false", "0"]
    public static let breakValues: Set<String> = ["reset", "missed", "missed fill", "break", "skipped", "first", "restart"]

    // Yes or no columns.
    public static let trueValues: Set<String> = ["true", "yes", "y", "1", "x"]
    public static let falseValues: Set<String> = ["false", "no", "n", "0"]

    public static func normalisedHeader(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    // The header with a trailing "(...)" removed, when it has one.
    static func withoutBrackets(_ normalised: String) -> String? {
        guard normalised.hasSuffix(")"), let open = normalised.lastIndex(of: "(") else { return nil }
        let stripped = normalised[..<open].trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty ? nil : stripped
    }

    public static func field(forHeader text: String) -> ImportField? {
        let normalised = normalisedHeader(text)
        for candidate in [normalised, withoutBrackets(normalised)].compactMap(\.self) {
            if let field = ImportField.allCases.first(where: { headerSynonyms[$0]?.contains(candidate) ?? false }) {
                return field
            }
        }
        return nil
    }

    public static func isComputedColumn(_ text: String) -> Bool {
        computedColumns.contains(normalisedHeader(text))
    }

    static func isMilesHeader(_ text: String) -> Bool {
        let words = normalisedHeader(text).split { !$0.isLetter }.map(String.init)
        return words.contains("mi") || words.contains("miles") || words.contains("mile")
    }

    static func gallonKind(inHeader text: String) -> VolumeUnit? {
        let words = normalisedHeader(text).split { !$0.isLetter }.map(String.init)
        if words.contains("imp") || words.contains("uk") { return words.contains(where: { $0.hasPrefix("gal") }) ? .ukGallons : nil }
        return words.contains(where: { $0 == "gal" || $0.hasPrefix("gallon") }) ? .usGallons : nil
    }
}
