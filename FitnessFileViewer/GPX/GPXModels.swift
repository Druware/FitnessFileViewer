import Foundation
import CoreLocation

// MARK: - Models

struct GPXTrackPoint {
    let coordinate: CLLocationCoordinate2D
    let elevation: Double?
    let timestamp: Date?
    let heartRate: Int?   // bpm — from gpxtpx:hr
    let power: Int?       // watts — from <power> extension
    let cadence: Int?     // rpm — from gpxtpx:cad

    var location: CLLocation? {
        guard let elevation, let timestamp else {
            return CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
        return CLLocation(
            coordinate: coordinate,
            altitude: elevation,
            horizontalAccuracy: kCLLocationAccuracyBest,
            verticalAccuracy: kCLLocationAccuracyBest,
            timestamp: timestamp
        )
    }
}

struct GPXTrackSegment {
    let points: [GPXTrackPoint]

    var duration: TimeInterval? {
        guard let start = points.first?.timestamp,
              let end = points.last?.timestamp else { return nil }
        return end.timeIntervalSince(start)
    }

    var totalDistance: CLLocationDistance {
        guard points.count > 1 else { return 0 }
        var total: CLLocationDistance = 0
        for i in 1..<points.count {
            let prev = points[i - 1].coordinate
            let curr = points[i].coordinate
            let prevLoc = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
            let currLoc = CLLocation(latitude: curr.latitude, longitude: curr.longitude)
            total += currLoc.distance(from: prevLoc)
        }
        return total
    }

    var elevationGain: Double {
        var gain = 0.0
        for i in 1..<points.count {
            guard let prev = points[i - 1].elevation,
                  let curr = points[i].elevation else { continue }
            let delta = curr - prev
            if delta > 0 { gain += delta }
        }
        return gain
    }
}

struct GPXTrack {
    let name: String?
    let type: String?
    let segments: [GPXTrackSegment]

    var allPoints: [GPXTrackPoint] { segments.flatMap(\.points) }

    var totalDistance: CLLocationDistance {
        segments.reduce(0) { $0 + $1.totalDistance }
    }

    var duration: TimeInterval? {
        guard let start = segments.first?.points.first?.timestamp,
              let end = segments.last?.points.last?.timestamp else { return nil }
        return end.timeIntervalSince(start)
    }
}

struct GPXMetadata {
    let time: Date?
}

struct GPX {
    let metadata: GPXMetadata?
    let tracks: [GPXTrack]
    let creator: String?
    let version: String?
}
