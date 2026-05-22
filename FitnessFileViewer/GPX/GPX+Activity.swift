import Foundation
import CoreLocation

// MARK: - Private wrappers
//
// GPXTrackPoint.timestamp is Date? and GPXTrackSegment derives its times from
// its points, so neither type can satisfy the non-optional requirements of
// ActivitySample / ActivityLap directly. These lightweight wrappers are created
// only when valid timestamps exist; points without timestamps are skipped.

private struct GPXSample: ActivitySample {
    let timestamp: Date
    let coordinate: CLLocationCoordinate2D?
    let altitude: Double?
    let speed: Double? = nil  // standard GPX does not encode speed
    let heartRate: Int?
    let power: Int?
    let cadence: Int?
}

private struct GPXLap: ActivityLap {
    let startTime: Date
    let endTime: Date
    let totalDistance: Double
}

// MARK: - GPXTrackPoint helpers

private extension GPXTrackPoint {
    /// Returns an ActivitySample if the point has a timestamp; otherwise nil.
    var activitySample: GPXSample? {
        guard let ts = timestamp else { return nil }
        return GPXSample(timestamp: ts, coordinate: coordinate, altitude: elevation,
                         heartRate: heartRate, power: power, cadence: cadence)
    }
}

// MARK: - GPXTrackSegment helpers

private extension GPXTrackSegment {
    /// Returns an ActivityLap if the segment's first and last points are
    /// both timestamped; otherwise nil.
    var activityLap: GPXLap? {
        guard let start = points.first?.timestamp,
              let end   = points.last?.timestamp else { return nil }
        return GPXLap(startTime: start, endTime: end, totalDistance: totalDistance)
    }
}

// MARK: - GPX: ActivityDataSource
//
// A GPX file may contain multiple tracks, but in practice (e.g. Strava exports)
// there is exactly one. The conformance uses the first track as the activity;
// all tracks contribute their points to the sample stream.

extension GPX: ActivityDataSource {

    var activityName: String? { tracks.first?.name }

    var sport: String? { tracks.first?.type }

    var startTime: Date? {
        // Prefer the file's <metadata><time> if present; fall back to the
        // first timestamped track point.
        metadata?.time ?? tracks.first?.allPoints.first?.timestamp
    }

    var totalDuration: TimeInterval? {
        guard let start = startTime,
              let end   = tracks.last?.allPoints.last?.timestamp else { return nil }
        return end.timeIntervalSince(start)
    }

    var totalDistance: Double {
        tracks.reduce(0) { $0 + $1.totalDistance }
    }

    var totalAscent: Double? {
        let gain = tracks.flatMap(\.segments).reduce(0.0) { $0 + $1.elevationGain }
        return gain > 0 ? gain : nil
    }

    var totalDescent: Double? {
        let loss = tracks.flatMap(\.segments).reduce(0.0) { total, seg in
            var segLoss = 0.0
            let pts = seg.points
            for i in 1..<pts.count {
                guard let prev = pts[i - 1].elevation,
                      let curr = pts[i].elevation else { continue }
                let delta = prev - curr
                if delta > 0 { segLoss += delta }
            }
            return total + segLoss
        }
        return loss > 0 ? loss : nil
    }

    /// All timestamped track points across every track and segment, in order.
    /// Points without timestamps are excluded because the graph time-axis
    /// requires a known elapsed time for each sample.
    var samples: [any ActivitySample] {
        tracks
            .flatMap(\.allPoints)
            .compactMap { $0.activitySample as (any ActivitySample)? }
    }

    /// Track segments that have valid start and end timestamps.
    var laps: [any ActivityLap] {
        tracks
            .flatMap(\.segments)
            .compactMap { $0.activityLap as (any ActivityLap)? }
    }
}
