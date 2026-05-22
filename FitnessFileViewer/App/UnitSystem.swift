import Foundation

/// Selects between metric (SI) and imperial (US/UK) display units.
/// Stored as a raw `String` so it works directly with `@AppStorage`.
enum UnitSystem: String {
    case metric   = "metric"
    case imperial = "imperial"

    // MARK: - Conversion factors

    /// Metres → display distance unit.
    var distanceFactor: Double { self == .imperial ? 1 / 1609.344 : 1 / 1000 }
    /// Metres → display elevation unit.
    var elevationFactor: Double { self == .imperial ? 3.28084 : 1 }
    /// km/h → display speed unit.
    var speedFactor: Double { self == .imperial ? 0.621371 : 1 }
    /// km → display distance unit (1.0 for metric; km → mi for imperial).
    var kmDisplayFactor: Double { self == .imperial ? 0.621371 : 1.0 }

    // MARK: - Unit labels

    var distanceUnit: String  { self == .imperial ? "mi"   : "km"   }
    var elevationUnit: String { self == .imperial ? "ft"   : "m"    }
    var speedUnit: String     { self == .imperial ? "mph"  : "km/h" }
}
