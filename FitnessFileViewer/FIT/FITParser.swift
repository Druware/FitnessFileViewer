import Foundation
import CoreLocation

// MARK: - Internal binary types

private struct FieldDef {
    let defNum: UInt8
    let size: UInt8
    let baseType: UInt8
}

private struct MessageDef {
    let globalMesgNum: UInt16
    let isBigEndian: Bool
    let fields: [FieldDef]
    let devFields: [FieldDef]  // kept so we can skip their bytes in data messages

    var regularByteCount: Int { fields.reduce(0) { $0 + Int($1.size) } }
    var devByteCount: Int     { devFields.reduce(0) { $0 + Int($1.size) } }
}

// Discriminated union for a decoded field value (before profile-level transformation).
private enum FITValue {
    case uint8(UInt8)
    case uint16(UInt16)
    case uint32(UInt32)
    case sint8(Int8)
    case sint16(Int16)
    case sint32(Int32)
    case float32(Float)
    case float64(Double)
    case uint64(UInt64)
    case string(String)
    case bytes(Data)

    var asUInt8:  UInt8?  { if case .uint8(let v)  = self { v } else { nil } }
    var asUInt16: UInt16? { if case .uint16(let v) = self { v } else { nil } }
    var asUInt32: UInt32? { if case .uint32(let v) = self { v } else { nil } }
    var asSInt32: Int32?  { if case .sint32(let v) = self { v } else { nil } }
    var asFloat32: Float? { if case .float32(let v) = self { v } else { nil } }
}

// MARK: - FITParser

/// Parses a binary FIT file (protocol v1/v2, with optional developer data extensions).
final class FITParser {

    // MARK: - Public entry point

    static func parse(contentsOf url: URL) throws -> FITFile {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let parser = FITParser(data: data)
        return try parser.run()
    }

    // MARK: - State

    private let data: Data
    private var pos: Int = 0
    private var dataEnd: Int = 0

    private var definitions: [UInt8: MessageDef] = [:]

    // Running timestamp used to reconstruct compressed-timestamp records.
    // FIT timestamps are seconds since the FIT epoch (Dec 31 1989 00:00:00 UTC).
    private var rollingTimestamp: UInt32 = 0

    private var fileIDs:   [FITFileID]   = []
    private var activities:[FITActivity] = []
    private var sessions:  [FITSession]  = []
    private var fitLaps:   [FITLap]      = []
    private var records:   [FITRecord]   = []
    private var events:    [FITEvent]    = []

    private init(data: Data) {
        self.data = data
    }

    // MARK: - Top-level

    private func run() throws -> FITFile {
        try parseHeader()
        try parseRecords()
        return FITFile(
            fileID:   fileIDs.first,
            activity: activities.first,
            sessions: sessions,
            fitLaps:  fitLaps,
            records:  records,
            events:   events
        )
    }

    // MARK: - Header (12 or 14 bytes)

    private func parseHeader() throws {
        guard data.count >= 12 else { throw FITParseError.fileTooShort }
        let headerSize = Int(data[0])
        guard data.count >= headerSize else { throw FITParseError.fileTooShort }

        // ".FIT" magic at bytes 8-11
        guard data[8] == 0x2E, data[9] == 0x46, data[10] == 0x49, data[11] == 0x54 else {
            throw FITParseError.invalidHeader
        }

        let dataSize = UInt32(data[4]) | UInt32(data[5]) << 8
                     | UInt32(data[6]) << 16 | UInt32(data[7]) << 24

        pos     = headerSize
        dataEnd = headerSize + Int(dataSize)
        guard dataEnd <= data.count else { throw FITParseError.truncatedData }
    }

    // MARK: - Record loop

    private func parseRecords() throws {
        while pos < dataEnd {
            let header = try readUInt8()

            if header & 0x80 != 0 {
                // ── Compressed timestamp record ──────────────────────────────
                // Bits 6-5: local message type (0-3)
                // Bits 4-0: 5-bit timestamp offset (seconds, relative to rolling timestamp)
                let localType  = UInt8((header >> 5) & 0x03)
                let timeOffset = UInt32(header & 0x1F)
                updateRollingTimestamp(offset: timeOffset)

                guard let def = definitions[localType] else {
                    throw FITParseError.undefinedLocalMessage(localType)
                }
                var fields = try readDataFields(def: def)
                fields[253] = .uint32(rollingTimestamp)
                processMessage(mesgNum: def.globalMesgNum, fields: fields)

            } else {
                // ── Normal record ────────────────────────────────────────────
                let isDefinition = header & 0x40 != 0
                let hasDevData   = header & 0x20 != 0
                let localType    = header & 0x0F

                if isDefinition {
                    let def = try parseDefinition(hasDevData: hasDevData)
                    definitions[localType] = def
                } else {
                    guard let def = definitions[localType] else {
                        throw FITParseError.undefinedLocalMessage(localType)
                    }
                    let fields = try readDataFields(def: def)
                    // Keep the rolling timestamp in sync for later compressed-header records.
                    if case .uint32(let ts) = fields[253] { rollingTimestamp = ts }
                    processMessage(mesgNum: def.globalMesgNum, fields: fields)
                }
            }
        }
    }

    // MARK: - Compressed timestamp update

    private func updateRollingTimestamp(offset: UInt32) {
        // Replace the low 5 bits of the rolling timestamp; add 32 on wraparound.
        let base      = rollingTimestamp & ~UInt32(0x1F)
        var candidate = base | offset
        if candidate < rollingTimestamp { candidate &+= 32 }
        rollingTimestamp = candidate
    }

    // MARK: - Definition message body

    private func parseDefinition(hasDevData: Bool) throws -> MessageDef {
        try skip(1)  // reserved byte
        let arch        = try readUInt8()
        let bigEndian   = arch == 1
        let globalMesg  = try readUInt16(bigEndian: bigEndian)
        let numFields   = Int(try readUInt8())

        var fields: [FieldDef] = []
        fields.reserveCapacity(numFields)
        for _ in 0..<numFields {
            let defNum   = try readUInt8()
            let size     = try readUInt8()
            let baseType = try readUInt8()
            fields.append(FieldDef(defNum: defNum, size: size, baseType: baseType))
        }

        var devFields: [FieldDef] = []
        if hasDevData {
            let numDev = Int(try readUInt8())
            devFields.reserveCapacity(numDev)
            for _ in 0..<numDev {
                let defNum = try readUInt8()
                let size   = try readUInt8()
                try skip(1)  // dev_data_index
                devFields.append(FieldDef(defNum: defNum, size: size, baseType: 0x0D))
            }
        }

        return MessageDef(
            globalMesgNum: globalMesg,
            isBigEndian:   bigEndian,
            fields:        fields,
            devFields:     devFields
        )
    }

    // MARK: - Data message body

    private func readDataFields(def: MessageDef) throws -> [UInt8: FITValue] {
        var result: [UInt8: FITValue] = Dictionary(minimumCapacity: def.fields.count)
        for field in def.fields {
            let raw = try readBytes(Int(field.size))
            if let value = decode(raw, baseType: field.baseType, bigEndian: def.isBigEndian) {
                result[field.defNum] = value
            }
        }
        // Skip developer-field bytes; we don't use developer fields.
        try skip(def.devByteCount)
        return result
    }

    // MARK: - Base-type decoding

    // Returns nil when the value equals the FIT "invalid" sentinel for its type.
    private func decode(_ bytes: Data, baseType: UInt8, bigEndian: Bool) -> FITValue? {
        let base = bytes.startIndex
        // The FIT base type byte encodes the type number in bits 4-0; bit 7 signals
        // endian-sensitivity. Mask to the lower 5 bits to get the type identifier.
        switch baseType & 0x1F {
        case 0x00, 0x02, 0x0A:  // enum, uint8, uint8z
            let v = bytes[base]
            return v == 0xFF ? nil : .uint8(v)

        case 0x01:  // sint8
            let v = Int8(bitPattern: bytes[base])
            return v == 0x7F ? nil : .sint8(v)

        case 0x04, 0x0B:  // uint16, uint16z
            let v = u16(bytes, bigEndian: bigEndian)
            return v == 0xFFFF ? nil : .uint16(v)

        case 0x03:  // sint16
            let v = Int16(bitPattern: u16(bytes, bigEndian: bigEndian))
            return v == 0x7FFF ? nil : .sint16(v)

        case 0x06, 0x0C:  // uint32, uint32z
            let v = u32(bytes, bigEndian: bigEndian)
            return v == 0xFFFF_FFFF ? nil : .uint32(v)

        case 0x05:  // sint32
            let v = Int32(bitPattern: u32(bytes, bigEndian: bigEndian))
            return v == 0x7FFF_FFFF ? nil : .sint32(v)

        case 0x08:  // float32
            let bits = u32(bytes, bigEndian: bigEndian)
            let f = Float(bitPattern: bits)
            return f.isNaN ? nil : .float32(f)

        case 0x09:  // float64
            let bits = u64(bytes, bigEndian: bigEndian)
            let d = Double(bitPattern: bits)
            return d.isNaN ? nil : .float64(d)

        case 0x07, 0x0D:  // string, byte[]
            let chars = bytes.prefix(while: { $0 != 0 })
            guard !chars.isEmpty else { return nil }
            return .string(String(bytes: chars, encoding: .utf8) ?? "")

        case 0x0E, 0x0F, 0x10:  // sint64, uint64, uint64z
            let v = u64(bytes, bigEndian: bigEndian)
            return v == 0xFFFF_FFFF_FFFF_FFFF ? nil : .uint64(v)

        default:
            return .bytes(bytes)
        }
    }

    // MARK: - Message dispatch

    private func processMessage(mesgNum: UInt16, fields: [UInt8: FITValue]) {
        switch mesgNum {
        case 0:  fileIDs.append(buildFileID(fields))
        case 18: sessions.appendIfNotNil(buildSession(fields))
        case 19: fitLaps.appendIfNotNil(buildLap(fields))
        case 20: records.appendIfNotNil(buildRecord(fields))
        case 21: events.appendIfNotNil(buildEvent(fields))
        case 34: activities.appendIfNotNil(buildActivity(fields))
        default: break
        }
    }

    // MARK: - Model builders

    // FIT epoch: seconds since Dec 31 1989 00:00:00 UTC (= Unix 631 065 600).
    private static let fitEpochOffset: TimeInterval = 631_065_600

    private func date(_ fitTimestamp: UInt32) -> Date {
        Date(timeIntervalSince1970: Double(fitTimestamp) + Self.fitEpochOffset)
    }

    private func buildFileID(_ f: [UInt8: FITValue]) -> FITFileID {
        FITFileID(
            type:        f[0]?.asUInt8.map(fileTypeName)    ?? "unknown",
            manufacturer:f[1]?.asUInt16.map(manufacturerName) ?? "unknown",
            product:     f[2]?.asUInt16 ?? 0,
            timeCreated: f[4]?.asUInt32.map(date) ?? Date()
        )
    }

    private func buildRecord(_ f: [UInt8: FITValue]) -> FITRecord? {
        guard let ts = f[253]?.asUInt32 else { return nil }

        let lat = f[0]?.asSInt32
        let lon = f[1]?.asSInt32
        let coordinate: CLLocationCoordinate2D? = lat.flatMap { la in
            lon.map { lo in
                // semicircles → degrees: value × (180 / 2³¹)
                let factor = 180.0 / pow(2.0, 31.0)
                return CLLocationCoordinate2D(
                    latitude:  Double(la) * factor,
                    longitude: Double(lo) * factor
                )
            }
        }

        // Prefer enhanced_altitude (field 78, uint32, scale=5, offset=500)
        // over altitude (field 2, uint16, same scale/offset).
        let altitude: Double?
        if let raw = f[78]?.asUInt32 {
            altitude = Double(raw) / 5.0 - 500.0
        } else if let raw = f[2]?.asUInt16 {
            altitude = Double(raw) / 5.0 - 500.0
        } else {
            altitude = nil
        }

        // Prefer enhanced_speed (field 73, float32, m/s) over speed (field 6, uint16, scale=1000).
        let speed: Double?
        if let raw = f[73]?.asFloat32 {
            speed = Double(raw)
        } else if let raw = f[6]?.asUInt16 {
            speed = Double(raw) / 1000.0
        } else {
            speed = nil
        }

        return FITRecord(
            timestamp:   date(ts),
            coordinate:  coordinate,
            altitude:    altitude,
            speed:       speed,
            gpsAccuracy: f[31]?.asUInt8,
            heartRate:   f[3]?.asUInt8.map(Int.init),
            power:       f[7]?.asUInt16.map(Int.init),
            cadence:     f[4]?.asUInt8.map(Int.init)
        )
    }

    private func buildSession(_ f: [UInt8: FITValue]) -> FITSession? {
        guard let startRaw = f[2]?.asUInt32 else { return nil }
        return FITSession(
            startTime:         date(startRaw),
            sport:             f[5]?.asUInt8.map(sportName) ?? "unknown",
            totalElapsedTime:  f[7]?.asUInt32.map { Double($0) / 1000.0 } ?? 0,
            totalTimerTime:    f[8]?.asUInt32.map { Double($0) / 1000.0 } ?? 0,
            totalDistance:     f[9]?.asUInt32.map { Double($0) / 100.0  } ?? 0,
            totalStrides:      f[10]?.asUInt32,
            totalAscent:       f[22]?.asUInt16,
            totalDescent:      f[23]?.asUInt16,
            numLaps:           f[26]?.asUInt16
        )
    }

    private func buildLap(_ f: [UInt8: FITValue]) -> FITLap? {
        guard let startRaw = f[2]?.asUInt32,
              let tsRaw    = f[253]?.asUInt32 else { return nil }
        return FITLap(
            startTime:        date(startRaw),
            endTime:          date(tsRaw),
            sport:            f[25]?.asUInt8.map(sportName) ?? "unknown",
            totalElapsedTime: f[7]?.asUInt32.map { Double($0) / 1000.0 } ?? 0,
            totalTimerTime:   f[8]?.asUInt32.map { Double($0) / 1000.0 } ?? 0,
            totalDistance:    f[9]?.asUInt32.map { Double($0) / 100.0  } ?? 0,
            lapTrigger:       f[24]?.asUInt8.map(lapTriggerName) ?? "unknown",
            event:            f[0]?.asUInt8.map(eventName)  ?? "unknown",
            eventType:        f[1]?.asUInt8.map(eventTypeName) ?? "unknown"
        )
    }

    private func buildEvent(_ f: [UInt8: FITValue]) -> FITEvent? {
        guard let tsRaw = f[253]?.asUInt32 else { return nil }
        return FITEvent(
            timestamp: date(tsRaw),
            event:     f[0]?.asUInt8.map(eventName)     ?? "unknown",
            eventType: f[1]?.asUInt8.map(eventTypeName) ?? "unknown"
        )
    }

    private func buildActivity(_ f: [UInt8: FITValue]) -> FITActivity? {
        guard let tsRaw = f[253]?.asUInt32 else { return nil }
        return FITActivity(
            timestamp:      date(tsRaw),
            localTimestamp: f[5]?.asUInt32.map(date),
            totalTimerTime: f[0]?.asUInt32.map { Double($0) / 1000.0 } ?? 0,
            numSessions:    f[1]?.asUInt16 ?? 0,
            event:          f[3]?.asUInt8.map(eventName)     ?? "unknown",
            eventType:      f[4]?.asUInt8.map(eventTypeName) ?? "unknown"
        )
    }

    // MARK: - FIT profile enum lookups

    private func fileTypeName(_ v: UInt8) -> String {
        switch v { case 4: "activity"; case 6: "workout"; default: "unknown(\(v))" }
    }

    private func manufacturerName(_ v: UInt16) -> String {
        switch v { case 1: "garmin"; case 255: "development"; case 265: "strava"; default: "unknown(\(v))" }
    }

    private func sportName(_ v: UInt8) -> String {
        switch v {
        case 0: "generic"; case 1: "running"; case 2: "cycling"
        case 5: "swimming"; case 10: "hiking"
        default: "unknown(\(v))"
        }
    }

    private func eventName(_ v: UInt8) -> String {
        switch v {
        case 0: "timer"; case 8: "session"; case 9: "lap"; case 26: "activity"
        default: "unknown(\(v))"
        }
    }

    private func eventTypeName(_ v: UInt8) -> String {
        switch v { case 0: "start"; case 1: "stop"; default: "unknown(\(v))" }
    }

    private func lapTriggerName(_ v: UInt8) -> String {
        switch v { case 0: "manual"; case 7: "session_end"; default: "unknown(\(v))" }
    }

    // MARK: - Low-level reads (operating on self.data / self.pos)

    private func readUInt8() throws -> UInt8 {
        guard pos < dataEnd else { throw FITParseError.unexpectedEndOfData }
        let v = data[pos]; pos += 1; return v
    }

    private func readUInt16(bigEndian: Bool) throws -> UInt16 {
        guard pos + 2 <= dataEnd else { throw FITParseError.unexpectedEndOfData }
        let v = u16(data[pos..<pos+2], bigEndian: bigEndian); pos += 2; return v
    }

    private func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, pos + count <= dataEnd else { throw FITParseError.unexpectedEndOfData }
        let slice = data[pos..<pos+count]; pos += count; return Data(slice)
    }

    private func skip(_ count: Int) throws {
        guard count >= 0, pos + count <= dataEnd else { throw FITParseError.unexpectedEndOfData }
        pos += count
    }

    // MARK: - Inline byte-order helpers (operate on Data slices)

    private func u16(_ b: Data, bigEndian: Bool) -> UInt16 {
        let i = b.startIndex
        return bigEndian
            ? UInt16(b[i]) << 8 | UInt16(b[i+1])
            : UInt16(b[i]) | UInt16(b[i+1]) << 8
    }

    private func u32(_ b: Data, bigEndian: Bool) -> UInt32 {
        let i = b.startIndex
        return bigEndian
            ? UInt32(b[i]) << 24 | UInt32(b[i+1]) << 16 | UInt32(b[i+2]) << 8 | UInt32(b[i+3])
            : UInt32(b[i]) | UInt32(b[i+1]) << 8 | UInt32(b[i+2]) << 16 | UInt32(b[i+3]) << 24
    }

    private func u64(_ b: Data, bigEndian: Bool) -> UInt64 {
        let lo = u32(Data(b.prefix(4)), bigEndian: bigEndian)
        let hi = u32(Data(b.dropFirst(4)), bigEndian: bigEndian)
        return bigEndian
            ? UInt64(lo) << 32 | UInt64(hi)
            : UInt64(lo) | UInt64(hi) << 32
    }
}

// MARK: - Convenience

private extension Array {
    mutating func appendIfNotNil(_ element: Element?) {
        if let element { append(element) }
    }
}
