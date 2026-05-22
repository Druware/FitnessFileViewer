import Foundation
import CoreLocation

// MARK: - ActivitySample

/// One timestamped data point from a fitness activity.
///
/// Both GPX track points and FIT records conform to this protocol, letting
/// graph and map layers consume samples without knowing the source format.
public protocol ActivitySample {
    /// When this sample was recorded.
    var timestamp: Date { get }
    /// GPS coordinate, or nil when a GPS fix was unavailable at this moment.
    var coordinate: CLLocationCoordinate2D? { get }
    /// Altitude in metres above sea level, or nil when not recorded.
    var altitude: Double? { get }
    /// Speed in m/s, or nil when not recorded (e.g. GPX files without speed data).
    var speed: Double? { get }
    /// Heart rate in beats per minute, or nil when not recorded.
    var heartRate: Int? { get }
    /// Power output in watts, or nil when not recorded.
    var power: Int? { get }
    /// Cadence in revolutions per minute, or nil when not recorded.
    var cadence: Int? { get }
}

public extension ActivitySample {
    var heartRate: Int? { nil }
    var power:     Int? { nil }
    var cadence:   Int? { nil }

    /// Pace in minutes per kilometre; nil when speed is zero or not recorded.
    var paceMinPerKm: Double? {
        guard let s = speed, s > 0 else { return nil }
        return 1000.0 / (s * 60.0)
    }
}

// MARK: - ActivityLap

/// A discrete sub-interval of an activity — a lap (FIT) or track segment (GPX).
///
/// Used to draw dividers on time-series graphs and to annotate map overlays
/// with split markers.
public protocol ActivityLap {
    /// Wall-clock start of this interval.
    var startTime: Date { get }
    /// Wall-clock end of this interval.
    var endTime: Date { get }
    /// Distance covered during this interval, in metres.
    var totalDistance: Double { get }
}

public extension ActivityLap {
    /// Elapsed wall-clock duration of this interval.
    var duration: TimeInterval { endTime.timeIntervalSince(startTime) }
}

// MARK: - ActivityDataSource

/// The unified data contract fulfilled by any fitness file format (GPX, FIT, …).
///
/// Conforming types provide raw summary fields, an ordered sample stream, and
/// lap boundaries. The protocol's default implementations derive the graph
/// series and map route from those primitives, so rendering code is format-agnostic.
public protocol ActivityDataSource {

    // MARK: Summary

    /// Human-readable name of the activity, if available.
    var activityName: String? { get }
    /// Sport or activity type (e.g. "running", "cycling").
    var sport: String? { get }
    /// UTC start time of the activity.
    var startTime: Date? { get }
    /// Total wall-clock duration in seconds, including any paused time.
    var totalDuration: TimeInterval? { get }
    /// Total distance covered, in metres.
    var totalDistance: Double { get }
    /// Total elevation gained, in metres (uphill only).
    var totalAscent: Double? { get }
    /// Total elevation lost, in metres (downhill only, positive value).
    var totalDescent: Double? { get }

    // MARK: Time-series data

    /// Chronologically ordered samples. Not every sample carries every metric
    /// (e.g. GPX samples have no speed; some FIT records lack GPS coordinates).
    var samples: [any ActivitySample] { get }

    // MARK: Sub-intervals

    /// Laps or track segments. Used to draw dividers on graphs and split
    /// markers on the map. May be empty if the format provides no sub-intervals.
    var laps: [any ActivityLap] { get }
}

// MARK: - ActivityDataSource default implementations

public extension ActivityDataSource {

    // MARK: Map overlay

    /// Ordered GPS coordinates for drawing a route polyline on a map.
    /// Samples without a GPS fix are silently skipped.
    var routeCoordinates: [CLLocationCoordinate2D] {
        samples.compactMap(\.coordinate)
    }

    // MARK: Graph series

    // Each series is expressed as `(time: TimeInterval, value: Double)` where
    // `time` is seconds elapsed from `startTime`. This normalised axis lets
    // a single graph view handle any activity regardless of absolute start time.

    /// Altitude (metres) over elapsed time (seconds).
    func elevationSeries() -> [(time: TimeInterval, elevation: Double)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let alt = s.altitude else { return nil }
            return (s.timestamp.timeIntervalSince(origin), alt)
        }
    }

    /// Speed (m/s) over elapsed time (seconds).
    func speedSeries() -> [(time: TimeInterval, speed: Double)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let spd = s.speed else { return nil }
            return (s.timestamp.timeIntervalSince(origin), spd)
        }
    }

    /// Pace (min/km) over elapsed time (seconds). Zero-speed samples are excluded.
    func paceSeries() -> [(time: TimeInterval, paceMinPerKm: Double)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let spd = s.speed, spd > 0 else { return nil }
            return (s.timestamp.timeIntervalSince(origin), 1000.0 / (spd * 60.0))
        }
    }

    /// Cadence (rpm/spm) over elapsed time (seconds).
    func cadenceSeries() -> [(time: TimeInterval, rpm: Int)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let c = s.cadence else { return nil }
            return (s.timestamp.timeIntervalSince(origin), c)
        }
    }

    /// Heart rate (bpm) over elapsed time (seconds).
    func heartRateSeries() -> [(time: TimeInterval, bpm: Int)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let hr = s.heartRate else { return nil }
            return (s.timestamp.timeIntervalSince(origin), hr)
        }
    }

    /// Power (watts) over elapsed time (seconds).
    func powerSeries() -> [(time: TimeInterval, watts: Int)] {
        guard let origin = startTime else { return [] }
        return samples.compactMap { s in
            guard let w = s.power else { return nil }
            return (s.timestamp.timeIntervalSince(origin), w)
        }
    }

    /// Elapsed-time offsets (seconds from start) at which each lap ends.
    /// Overlay these on any graph series to draw lap-split dividers.
    func lapBoundaryTimes() -> [TimeInterval] {
        guard let origin = startTime else { return [] }
        return laps.map { $0.endTime.timeIntervalSince(origin) }
    }
}
