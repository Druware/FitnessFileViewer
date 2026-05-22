import Foundation
import CoreLocation

// SAX-style parser — handles large GPX files without loading the full XML tree into memory.
final class GPXParser: NSObject {

    // MARK: - Public API

    /// Parses a GPX file at the given URL and returns a `GPX` model, or throws on failure.
    static func parse(contentsOf url: URL) throws -> GPX {
        let parser = GPXParser()
        return try parser.run(url: url)
    }

    // MARK: - Private state

    private var xmlParser: XMLParser?

    // Accumulated results
    private var creator: String?
    private var version: String?
    private var metadata: GPXMetadata?
    private var tracks: [GPXTrack] = []

    // In-progress track / segment / point
    private var currentTrackName: String?
    private var currentTrackType: String?
    private var currentSegments: [GPXTrackSegment] = []
    private var currentPoints: [GPXTrackPoint] = []
    private var currentLat: Double?
    private var currentLon: Double?
    private var currentElevation: Double?
    private var currentTimestamp: Date?
    private var currentHeartRate: Int?
    private var currentPower: Int?
    private var currentCadence: Int?

    // Metadata
    private var metadataTime: Date?

    // Element context
    private var elementStack: [String] = []
    private var currentText: String = ""

    // Error surfaced from the delegate
    private var parseError: Error?

    // MARK: - Date parsing

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    // MARK: - Entry point

    private func run(url: URL) throws -> GPX {
        guard let parser = XMLParser(contentsOf: url) else {
            throw GPXParseError.unreadableFile(url)
        }
        xmlParser = parser
        parser.delegate = self
        parser.parse()

        if let error = parseError { throw error }
        if let xmlError = parser.parserError { throw xmlError }

        return GPX(
            metadata: metadata,
            tracks: tracks,
            creator: creator,
            version: version
        )
    }
}

// MARK: - XMLParserDelegate

extension GPXParser: XMLParserDelegate {

    func parser(
        _ parser: XMLParser,
        didStartElement element: String,
        namespaceURI: String?,
        qualifiedName _: String?,
        attributes: [String: String] = [:]
    ) {
        elementStack.append(element)
        currentText = ""

        switch element {
        case "gpx":
            creator = attributes["creator"]
            version = attributes["version"]

        case "trkpt":
            guard let latStr = attributes["lat"], let lonStr = attributes["lon"],
                  let lat = Double(latStr), let lon = Double(lonStr) else { return }
            currentLat = lat
            currentLon = lon
            currentElevation = nil
            currentTimestamp = nil
            currentHeartRate = nil
            currentPower = nil
            currentCadence = nil

        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement element: String,
        namespaceURI: String?,
        qualifiedName _: String?
    ) {
        defer {
            _ = elementStack.popLast()
            currentText = ""
        }

        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch element {
        case "time":
            let date = Self.iso8601Formatter.date(from: text)
            if parentElement() == "metadata" {
                metadataTime = date
            } else {
                currentTimestamp = date
            }

        case "metadata":
            metadata = GPXMetadata(time: metadataTime)

        case "ele":
            currentElevation = Double(text)

        case "power":
            currentPower = Int(text)

        case "gpxtpx:hr":
            currentHeartRate = Int(text)

        case "gpxtpx:cad":
            currentCadence = Int(text)

        case "name":
            if parentElement() == "trk" {
                currentTrackName = text
            }

        case "type":
            if parentElement() == "trk" {
                currentTrackType = text
            }

        case "trkpt":
            guard let lat = currentLat, let lon = currentLon else { return }
            let point = GPXTrackPoint(
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                elevation: currentElevation,
                timestamp: currentTimestamp,
                heartRate: currentHeartRate,
                power: currentPower,
                cadence: currentCadence
            )
            currentPoints.append(point)

        case "trkseg":
            currentSegments.append(GPXTrackSegment(points: currentPoints))
            currentPoints = []

        case "trk":
            tracks.append(GPXTrack(
                name: currentTrackName,
                type: currentTrackType,
                segments: currentSegments
            ))
            currentTrackName = nil
            currentTrackType = nil
            currentSegments = []

        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }

    // MARK: - Helpers

    private func parentElement() -> String? {
        elementStack.dropLast().last
    }
}

// MARK: - Errors

enum GPXParseError: LocalizedError {
    case unreadableFile(URL)

    var errorDescription: String? {
        switch self {
        case .unreadableFile(let url):
            return "Could not open GPX file at \(url.path)"
        }
    }
}
