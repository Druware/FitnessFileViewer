import Foundation
import MapKit
import CoreLocation
import UniformTypeIdentifiers

// MARK: - Chart data points (Identifiable for Swift Charts)

struct ElevationPoint: Identifiable {
    let id: Int
    let minutes: Double
    let distanceKm: Double
    let elevation: Double    // metres
}

struct SpeedPoint: Identifiable {
    let id: Int
    let minutes: Double
    let distanceKm: Double
    let speedKmh: Double
}

struct HeartRatePoint: Identifiable {
    let id: Int
    let minutes: Double
    let distanceKm: Double
    let bpm: Int
}

struct PowerPoint: Identifiable {
    let id: Int
    let minutes: Double
    let distanceKm: Double
    let watts: Int
}

struct CadencePoint: Identifiable {
    let id: Int
    let minutes: Double
    let distanceKm: Double
    let rpm: Int
}

// MARK: - ViewModel

@MainActor
final class ActivityViewModel: ObservableObject {

    @Published private(set) var activity: (any ActivityDataSource)?
    @Published private(set) var routeCoordinates: [CLLocationCoordinate2D] = []
    @Published private(set) var mapRegion = MKCoordinateRegion.world
    @Published private(set) var elevationPoints: [ElevationPoint] = []
    @Published private(set) var speedPoints: [SpeedPoint] = []
    @Published private(set) var heartRatePoints: [HeartRatePoint] = []
    @Published private(set) var powerPoints: [PowerPoint] = []
    @Published private(set) var cadencePoints: [CadencePoint] = []
    @Published private(set) var lapBoundaryMinutes: [Double] = []
    @Published private(set) var lapBoundaryDistancesKm: [Double] = []
    @Published var errorMessage: String?

    // MARK: - Loading

    func load(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            let source: any ActivityDataSource
            switch url.pathExtension.lowercased() {
            case "gpx": source = try GPXParser.parse(contentsOf: url)
            case "fit": source = try FITParser.parse(contentsOf: url)
            default:
                errorMessage = "'\(url.pathExtension)' is not a supported format. Open a .gpx or .fit file."
                return
            }
            apply(source)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Derived data

    private func apply(_ source: any ActivityDataSource) {
        activity = source

        let coords = source.routeCoordinates
        routeCoordinates = coords
        mapRegion = boundingRegion(for: coords)

        let distLookup = buildDistanceLookup(source: source)

        elevationPoints = downsample(source.elevationSeries(), to: 600)
            .enumerated()
            .map { i, pt in ElevationPoint(
                id: i,
                minutes: pt.time / 60,
                distanceKm: interpolatedDistanceKm(at: pt.time, lookup: distLookup),
                elevation: pt.elevation
            )}

        speedPoints = downsample(source.speedSeries(), to: 600)
            .enumerated()
            .map { i, pt in SpeedPoint(
                id: i,
                minutes: pt.time / 60,
                distanceKm: interpolatedDistanceKm(at: pt.time, lookup: distLookup),
                speedKmh: pt.speed * 3.6
            )}

        heartRatePoints = downsample(source.heartRateSeries(), to: 600)
            .enumerated()
            .map { i, pt in HeartRatePoint(
                id: i,
                minutes: pt.time / 60,
                distanceKm: interpolatedDistanceKm(at: pt.time, lookup: distLookup),
                bpm: pt.bpm
            )}

        powerPoints = downsample(source.powerSeries(), to: 600)
            .enumerated()
            .map { i, pt in PowerPoint(
                id: i,
                minutes: pt.time / 60,
                distanceKm: interpolatedDistanceKm(at: pt.time, lookup: distLookup),
                watts: pt.watts
            )}

        cadencePoints = downsample(source.cadenceSeries(), to: 600)
            .enumerated()
            .map { i, pt in CadencePoint(
                id: i,
                minutes: pt.time / 60,
                distanceKm: interpolatedDistanceKm(at: pt.time, lookup: distLookup),
                rpm: pt.rpm
            )}

        lapBoundaryMinutes = source.lapBoundaryTimes().map { $0 / 60 }
        lapBoundaryDistancesKm = source.lapBoundaryTimes()
            .map { interpolatedDistanceKm(at: $0, lookup: distLookup) }
    }

    // MARK: - Distance helpers

    /// Builds a sorted array of (elapsedSeconds, cumulativeKm) from samples.
    /// Prefers GPS coordinate distances; falls back to speed integration.
    private func buildDistanceLookup(source: any ActivityDataSource) -> [(time: Double, cumKm: Double)] {
        guard let origin = source.startTime else { return [] }
        let samples = source.samples
        guard !samples.isEmpty else { return [] }

        var result: [(Double, Double)] = [(0.0, 0.0)]
        var cumM = 0.0

        for i in 1 ..< samples.count {
            let s0 = samples[i - 1]
            let s1 = samples[i]
            let dt = s1.timestamp.timeIntervalSince(s0.timestamp)
            guard dt >= 0 else { continue }

            if let c0 = s0.coordinate, let c1 = s1.coordinate,
               CLLocationCoordinate2DIsValid(c0), CLLocationCoordinate2DIsValid(c1) {
                let loc0 = CLLocation(latitude: c0.latitude, longitude: c0.longitude)
                let loc1 = CLLocation(latitude: c1.latitude, longitude: c1.longitude)
                cumM += loc0.distance(from: loc1)
            } else if let spd = s0.speed {
                cumM += spd * max(dt, 0)
            }

            result.append((s1.timestamp.timeIntervalSince(origin), cumM / 1000.0))
        }
        return result
    }

    /// Linearly interpolates cumulative km for an arbitrary elapsed-seconds value.
    private func interpolatedDistanceKm(at timeSeconds: Double,
                                        lookup: [(time: Double, cumKm: Double)]) -> Double {
        guard !lookup.isEmpty else { return 0 }
        guard timeSeconds > 0 else { return 0 }
        guard timeSeconds < lookup.last!.time else { return lookup.last!.cumKm }

        var lo = 0, hi = lookup.count - 1
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if lookup[mid].time <= timeSeconds { lo = mid } else { hi = mid }
        }
        let dt = lookup[hi].time - lookup[lo].time
        guard dt > 0 else { return lookup[lo].cumKm }
        let t = (timeSeconds - lookup[lo].time) / dt
        return lookup[lo].cumKm + t * (lookup[hi].cumKm - lookup[lo].cumKm)
    }

    // MARK: - Map helpers

    private func boundingRegion(for coords: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard !coords.isEmpty else { return .world }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        let latSpan = (lats.max()! - lats.min()!) * 1.4
        let lonSpan = (lons.max()! - lons.min()!) * 1.4
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude:  (lats.min()! + lats.max()!) / 2,
                longitude: (lons.min()! + lons.max()!) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta:  max(latSpan, 0.002),
                longitudeDelta: max(lonSpan, 0.002)
            )
        )
    }

    private func downsample<T>(_ array: [T], to maxCount: Int) -> [T] {
        guard array.count > maxCount else { return array }
        let step = array.count / maxCount
        return Swift.stride(from: 0, to: array.count, by: step).map { array[$0] }
    }
}

// MARK: - UTType extensions

extension UTType {
    static let gpxFile = UTType(tag: "gpx", tagClass: .filenameExtension, conformingTo: .xml)!
    static let fitFile = UTType(tag: "fit", tagClass: .filenameExtension, conformingTo: .data)!
}

extension MKCoordinateRegion {
    static let world = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 20, longitude: 0),
        span: MKCoordinateSpan(latitudeDelta: 120, longitudeDelta: 120)
    )
}
