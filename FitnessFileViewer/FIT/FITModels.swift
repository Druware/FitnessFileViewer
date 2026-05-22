import Foundation
import CoreLocation

// MARK: - Top-level container

struct FITFile {
    let fileID: FITFileID?
    let activity: FITActivity?
    let sessions: [FITSession]
    /// Use `ActivityDataSource.laps` for format-agnostic access.
    let fitLaps: [FITLap]
    let records: [FITRecord]
    let events: [FITEvent]

    /// Records that carry GPS coordinates.
    var gpsRecords: [FITRecord] { records.filter { $0.coordinate != nil } }
}

// MARK: - FileID

struct FITFileID {
    let type: String         // e.g. "activity"
    let manufacturer: String // e.g. "strava"
    let product: UInt16
    let timeCreated: Date
}

// MARK: - Record (one timestamped data sample)

struct FITRecord {
    let timestamp: Date
    let coordinate: CLLocationCoordinate2D?  // nil when GPS fix unavailable
    let altitude: Double?                     // metres above sea level
    let speed: Double?                        // m/s
    let gpsAccuracy: UInt8?                  // estimated horizontal error in metres
    let heartRate: Int?                       // bpm (field 3)
    let power: Int?                           // watts (field 7)
    let cadence: Int?                         // rpm (field 4)

    /// Minutes per kilometre; nil when speed is zero or unavailable.
    var paceMinPerKm: Double? {
        guard let s = speed, s > 0 else { return nil }
        return 1000.0 / (s * 60.0)
    }
}

// MARK: - Lap

struct FITLap {
    let startTime: Date
    let endTime: Date        // same as the FIT timestamp field (end of lap)
    let sport: String
    let totalElapsedTime: TimeInterval  // seconds (wall clock)
    let totalTimerTime: TimeInterval    // seconds (timer-running only)
    let totalDistance: Double           // metres
    let lapTrigger: String
    let event: String
    let eventType: String
}

// MARK: - Session

struct FITSession {
    let startTime: Date
    let sport: String
    let totalElapsedTime: TimeInterval
    let totalTimerTime: TimeInterval
    let totalDistance: Double    // metres
    let totalStrides: UInt32?
    let totalAscent: UInt16?     // metres
    let totalDescent: UInt16?    // metres
    let numLaps: UInt16?
}

// MARK: - Event

struct FITEvent {
    let timestamp: Date
    let event: String      // e.g. "timer", "lap"
    let eventType: String  // e.g. "start", "stop"
}

// MARK: - Activity

struct FITActivity {
    let timestamp: Date
    let localTimestamp: Date?   // device-local time (no timezone offset)
    let totalTimerTime: TimeInterval
    let numSessions: UInt16
    let event: String
    let eventType: String
}

// MARK: - Parse errors

enum FITParseError: LocalizedError {
    case fileTooShort
    case invalidHeader
    case truncatedData
    case unexpectedEndOfData
    case undefinedLocalMessage(UInt8)

    var errorDescription: String? {
        switch self {
        case .fileTooShort:                    return "FIT file is too short to contain a valid header"
        case .invalidHeader:                   return "FIT file header is invalid (missing .FIT magic bytes)"
        case .truncatedData:                   return "FIT data section is shorter than the header declares"
        case .unexpectedEndOfData:             return "Unexpected end of data while reading FIT records"
        case .undefinedLocalMessage(let t):    return "Encountered data message for undefined local message type \(t)"
        }
    }
}
