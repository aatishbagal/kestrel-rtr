import Foundation

// Every service name Kestrel knows, and the rules for reading names typed elsewhere. Kept in one place so the
// picker, the schedule and the import agree. Coolant is left out: the bike is oil cooled.
public enum ServiceNames {
    // In the order the picker shows them.
    public static let presets = [
        "Engine oil",
        "Oil filter",
        "Air filter",
        "Spark plug",
        "Chain lubrication",
        "Chain and sprockets",
        "Brake pads, front",
        "Brake pads, rear",
        "Brake fluid",
        "Clutch and throttle cables",
        "Tyre, front",
        "Tyre, rear",
        "Tyre pressure",
        "Battery",
        "General inspection",
        "Washing",
    ]

    // Other spellings of a preset, lowercased with single spaces. Matching is case-insensitive.
    public static let synonyms: [String: String] = [
        "oil": "Engine oil",
        "oil change": "Engine oil",
        "engine oil change": "Engine oil",
        "motor oil": "Engine oil",
        "oil filter change": "Oil filter",
        "air filter change": "Air filter",
        "air cleaner": "Air filter",
        "spark plugs": "Spark plug",
        "chain lube": "Chain lubrication",
        "chain lubricant": "Chain lubrication",
        "chain cleaning and lubrication": "Chain lubrication",
        "chain and sprocket": "Chain and sprockets",
        "chain sprocket kit": "Chain and sprockets",
        "chain and sprocket kit": "Chain and sprockets",
        "front brake pads": "Brake pads, front",
        "front brake pad": "Brake pads, front",
        "brake pad, front": "Brake pads, front",
        "brake pads front": "Brake pads, front",
        "rear brake pads": "Brake pads, rear",
        "rear brake pad": "Brake pads, rear",
        "brake pad, rear": "Brake pads, rear",
        "brake pads rear": "Brake pads, rear",
        "brake fluid change": "Brake fluid",
        "clutch and throttle cable": "Clutch and throttle cables",
        "throttle and clutch cables": "Clutch and throttle cables",
        "cables": "Clutch and throttle cables",
        "clutch cable, throttle cable": "Clutch and throttle cables",
        "tyres, front": "Tyre, front",
        "tire, front": "Tyre, front",
        "tires, front": "Tyre, front",
        "front tyre": "Tyre, front",
        "front tire": "Tyre, front",
        "front tyres": "Tyre, front",
        "front tires": "Tyre, front",
        "tyres, rear": "Tyre, rear",
        "tire, rear": "Tyre, rear",
        "tires, rear": "Tyre, rear",
        "rear tyre": "Tyre, rear",
        "rear tire": "Tyre, rear",
        "rear tyres": "Tyre, rear",
        "rear tires": "Tyre, rear",
        "tire pressure": "Tyre pressure",
        "tyre pressures": "Tyre pressure",
        "tire pressures": "Tyre pressure",
        "tyre inflation": "Tyre pressure",
        "tire inflation": "Tyre pressure",
        "battery replacement": "Battery",
        "inspection": "General inspection",
        "checkup": "General inspection",
        "check up": "General inspection",
        "check-up": "General inspection",
        "wash": "Washing",
        "bike wash": "Washing",
    ]

    // A word that only says which side or end a part is on. Joined to the name before it when a list of names
    // is split on commas.
    public static let qualifiers: Set<String> = ["front", "rear", "left", "right", "both", "front and rear"]

    // What separates names in Kestrel's own service export. Lists that contain it are split on it alone.
    public static let exportSeparator = ";"

    // The preset a name stands for, or the name as written, with outer and doubled spaces removed.
    public static func canonical(_ name: String) -> String {
        let tidy = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let key = tidy.lowercased()
        if let preset = presets.first(where: { $0.lowercased() == key }) {
            return preset
        }
        return synonyms[key] ?? tidy
    }

    public static func matches(_ lhs: String, _ rhs: String) -> Bool {
        canonical(lhs).lowercased() == canonical(rhs).lowercased()
    }

    public static func isPreset(_ name: String) -> Bool {
        presets.contains(canonical(name))
    }

    // Reads a list of names from one cell. The rule:
    // 1. A list holding a semicolon is split on semicolons only (Kestrel's own export).
    // 2. Otherwise it is split on commas, and a piece is joined back to the one before it, with ", ", when the
    //    piece is a qualifier (Front, Rear, Left, Right) or the joined text is a known name with a comma in it.
    // 3. Each name becomes its preset when it matches one or a synonym, case-insensitively, and otherwise is
    //    kept exactly as written. Repeated names are kept once.
    public static func parseList(_ text: String) -> [String] {
        let names: [String]
        if text.contains(exportSeparator) {
            names = text.split(separator: Character(exportSeparator)).map { tidy(String($0)) }.filter { !$0.isEmpty }
        } else {
            names = text.split(separator: ",").map { tidy(String($0)) }.filter { !$0.isEmpty }.reduce(into: []) { joined, piece in
                if let last = joined.last, qualifiers.contains(piece.lowercased()) || isKnownCompound("\(last), \(piece)") {
                    joined[joined.count - 1] = "\(last), \(piece)"
                } else {
                    joined.append(piece)
                }
            }
        }
        return names.map(canonical).reduce(into: []) { unique, name in
            if !unique.contains(where: { matches($0, name) }) {
                unique.append(name)
            }
        }
    }

    // A name that is safe to store one per line.
    public static func tidy(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isKnownCompound(_ text: String) -> Bool {
        let key = tidy(text).lowercased()
        return presets.contains { $0.lowercased() == key } || synonyms[key] != nil
    }
}
