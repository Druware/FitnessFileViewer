import Foundation
import CoreLocation

// MARK: - FITRecord: ActivitySample
//
// FITRecord maps directly — every required property exists with a matching
// type and optionality, so no wrapper is needed.

extension FITRecord: ActivitySample {}

// MARK: - FITLap: ActivityLap

extension FITLap: ActivityLap {}

// MARK: - FITFile: ActivityDataSource

extension FITFile: ActivityDataSource {

    var activityName: String? {
        // FIT's standard profile has no free-text activity name; compose one
        // from the manufacturer and file-type strings when available.
        fileID.map { "\($0.manufacturer) – \($0.type)" }
    }

    var sport: String? { sessions.first?.sport }

    var startTime: Date? { sessions.first?.startTime }

    var totalDuration: TimeInterval? { sessions.first?.totalElapsedTime }

    var totalDistance: Double { sessions.first?.totalDistance ?? 0 }

    var totalAscent: Double? { sessions.first?.totalAscent.map(Double.init) }

    var totalDescent: Double? { sessions.first?.totalDescent.map(Double.init) }

    /// All records — GPS and non-GPS alike — so that graph series cover the
    /// full timeline, including paused segments where coordinate is nil.
    var samples: [any ActivitySample] {
        records.map { $0 as any ActivitySample }
    }

    var laps: [any ActivityLap] {
        fitLaps.map { $0 as any ActivityLap }
    }
}
