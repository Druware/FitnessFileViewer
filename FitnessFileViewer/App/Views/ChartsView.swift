import SwiftUI
import Charts

// MARK: - X-axis mode

enum ChartXAxis: String {
    case time     = "time"
    case distance = "distance"
}

// MARK: - Split segment

private struct SplitSegment: Identifiable {
    let id: Int
    let start: Double   // minutes OR display-distance, matching the active X-axis mode
    let end: Double
    let avg: Double     // in the chart's display units
}

// MARK: - Split helpers

/// Compute minute-based split boundaries by integrating speed over time.
/// Interpolates linearly to find the exact minute each distance threshold is crossed.
private func computeTimeSplitBoundaries(speedPoints: [SpeedPoint], splitKm: Double) -> [(start: Double, end: Double)] {
    guard speedPoints.count >= 2, splitKm > 0 else { return [] }
    var result: [(Double, Double)] = []
    var cumKm = 0.0
    var splitStart = speedPoints[0].minutes
    var nextBoundaryKm = splitKm

    for i in 1 ..< speedPoints.count {
        let dtHours = (speedPoints[i].minutes - speedPoints[i-1].minutes) / 60.0
        guard dtHours > 0 else { continue }
        let segKm = max(speedPoints[i-1].speedKmh * dtHours, 0)
        cumKm += segKm
        while cumKm >= nextBoundaryKm, segKm > 0 {
            let excess = cumKm - nextBoundaryKm
            let frac = min(excess / segKm, 1.0)
            let crossMin = speedPoints[i].minutes
                         - frac * (speedPoints[i].minutes - speedPoints[i-1].minutes)
            result.append((splitStart, crossMin))
            splitStart = crossMin
            nextBoundaryKm += splitKm
        }
    }
    return result
}

/// Average the series value inside each split window, using a caller-supplied X extractor.
private func computeSplitSegments<T>(
    boundaries: [(start: Double, end: Double)],
    points: [T],
    xOf: (T) -> Double,
    valueOf: (T) -> Double
) -> [SplitSegment] {
    boundaries.enumerated().compactMap { idx, seg in
        let slice = points.filter { xOf($0) >= seg.start && xOf($0) <= seg.end }
        guard !slice.isEmpty else { return nil }
        let avg = slice.map(valueOf).reduce(0, +) / Double(slice.count)
        return SplitSegment(id: idx, start: seg.start, end: seg.end, avg: avg)
    }
}

// MARK: - Container

struct ChartsView: View {
    let elevationPoints:    [ElevationPoint]
    let speedPoints:        [SpeedPoint]
    let heartRatePoints:    [HeartRatePoint]
    let powerPoints:        [PowerPoint]
    let cadencePoints:      [CadencePoint]
    let lapMinutes:         [Double]
    let lapDistancesKm:     [Double]

    @AppStorage("unitSystem")    private var unitSystem:   UnitSystem = .metric
    @AppStorage("chartXAxis")    private var xAxisMode:    ChartXAxis = .time
    @AppStorage("splitLength")   private var splitLength:  Double = 1.0

    private static let splitOptions: [Double] = [0.25, 0.5, 1.0, 2.0, 5.0, 10.0]

    private func splitLabel(_ val: Double) -> String {
        let num: String
        switch val {
        case 0.25: num = "¼"
        case 0.5:  num = "½"
        default:   num = String(format: "%.0f", val)
        }
        return "\(num) \(unitSystem.distanceUnit)"
    }

    private var hasAnyData: Bool {
        !elevationPoints.isEmpty || !speedPoints.isEmpty ||
        !heartRatePoints.isEmpty || !powerPoints.isEmpty || !cadencePoints.isEmpty
    }

    private var xDomain: ClosedRange<Double> {
        switch xAxisMode {
        case .time:
            let end = [
                elevationPoints.last?.minutes,
                speedPoints.last?.minutes,
                heartRatePoints.last?.minutes,
                powerPoints.last?.minutes,
                cadencePoints.last?.minutes,
                lapMinutes.last,
            ].compactMap { $0 }.max() ?? 1
            return 0...end
        case .distance:
            let f = unitSystem.kmDisplayFactor
            let end = [
                elevationPoints.last?.distanceKm,
                speedPoints.last?.distanceKm,
                heartRatePoints.last?.distanceKm,
                powerPoints.last?.distanceKm,
                cadencePoints.last?.distanceKm,
            ].compactMap { $0 }.max() ?? 1
            return 0...max(end * f, 0.1)
        }
    }

    /// Split time (or display-distance) boundaries, expressed in the current X-axis coordinate space.
    /// All segment ends are clamped to xDomain.upperBound so no bar overshoots the data.
    private var splitBounds: [(start: Double, end: Double)] {
        let maxX = xDomain.upperBound

        let raw: [(Double, Double)]
        switch xAxisMode {
        case .time:
            // Convert the chosen display-unit split length back to km for the time integrator
            let splitKm = splitLength / unitSystem.kmDisplayFactor
            raw = computeTimeSplitBoundaries(speedPoints: speedPoints, splitKm: splitKm)
        case .distance:
            let f = unitSystem.kmDisplayFactor
            let maxKm = [
                elevationPoints.last?.distanceKm,
                speedPoints.last?.distanceKm,
                heartRatePoints.last?.distanceKm,
                powerPoints.last?.distanceKm,
                cadencePoints.last?.distanceKm,
            ].compactMap { $0 }.max() ?? 0
            guard maxKm > 0 else { return [] }
            let maxDisplay = maxKm * f
            var result: [(Double, Double)] = []
            var pos = 0.0
            while pos < maxDisplay {
                result.append((pos, pos + splitLength))
                pos += splitLength
            }
            raw = result
        }

        return raw.compactMap { (start, end) in
            guard start < maxX else { return nil }
            return (start, min(end, maxX))
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            // Controls row: split length (left) + x-axis mode (right)
            HStack {
                HStack(spacing: 4) {
                    Text("Split")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("Split length", selection: $splitLength) {
                        ForEach(Self.splitOptions, id: \.self) { val in
                            Text(splitLabel(val)).tag(val)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Spacer()
                Picker("X Axis", selection: $xAxisMode) {
                    Text("Time").tag(ChartXAxis.time)
                    Text("Distance").tag(ChartXAxis.distance)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
            }

            if !elevationPoints.isEmpty {
                ElevationChart(points: elevationPoints, lapMinutes: lapMinutes, lapDistancesKm: lapDistancesKm,
                               xDomain: xDomain, splits: splitBounds)
            }
            if !heartRatePoints.isEmpty {
                HeartRateChart(points: heartRatePoints, lapMinutes: lapMinutes, lapDistancesKm: lapDistancesKm,
                               xDomain: xDomain, splits: splitBounds)
            }
            if !powerPoints.isEmpty {
                PowerChart(points: powerPoints, lapMinutes: lapMinutes, lapDistancesKm: lapDistancesKm,
                           xDomain: xDomain, splits: splitBounds)
            }
            if !cadencePoints.isEmpty {
                CadenceChart(points: cadencePoints, lapMinutes: lapMinutes, lapDistancesKm: lapDistancesKm,
                             xDomain: xDomain, splits: splitBounds)
            }
            if !speedPoints.isEmpty {
                SpeedChart(points: speedPoints, lapMinutes: lapMinutes, lapDistancesKm: lapDistancesKm,
                           xDomain: xDomain, splits: splitBounds)
            }
            if !hasAnyData {
                ContentUnavailableView(
                    "No Chart Data",
                    systemImage: "chart.line.uptrend.xyaxis",
                    description: Text("The loaded file contains no time-series metrics.")
                )
                .frame(height: 200)
            }
        }
    }
}

// MARK: - Elevation chart

struct ElevationChart: View {
    let points:          [ElevationPoint]
    let lapMinutes:      [Double]
    let lapDistancesKm:  [Double]
    let xDomain:         ClosedRange<Double>
    let splits:          [(start: Double, end: Double)]

    @State private var selectedMinute: Double? = nil
    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric
    @AppStorage("chartXAxis") private var xAxisMode:  ChartXAxis = .time

    var elevationRange: ClosedRange<Double> {
        let lo = points.map(\.elevation).min() ?? 0
        let hi = points.map(\.elevation).max() ?? 100
        let pad = max((hi - lo) * 0.15, 5)
        let f = unitSystem.elevationFactor
        return (lo - pad) * f ... (hi + pad) * f
    }

    private func xValue(_ pt: ElevationPoint) -> Double {
        xAxisMode == .time ? pt.minutes : pt.distanceKm * unitSystem.kmDisplayFactor
    }

    private var splitSegs: [SplitSegment] {
        let f = unitSystem.elevationFactor
        return computeSplitSegments(boundaries: splits, points: points,
                                    xOf: xValue, valueOf: { $0.elevation * f })
    }

    var body: some View {
        let f    = unitSystem.elevationFactor
        let unit = unitSystem.elevationUnit
        let xLabel = xAxisMode == .time ? "min" : unitSystem.distanceUnit

        ChartCard(title: "Elevation", unit: unit, icon: "mountain.2") {
            Chart {
                ForEach(points) { pt in
                    AreaMark(
                        x: .value("X",    xValue(pt)),
                        yStart: .value("Base", elevationRange.lowerBound),
                        yEnd:   .value("Elev", pt.elevation * f)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.blue.opacity(0.12), .blue.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)
                }
                ForEach(points) { pt in
                    LineMark(
                        x: .value("X",    xValue(pt)),
                        y: .value("Elev", pt.elevation * f)
                    )
                    .foregroundStyle(.blue.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .interpolationMethod(.catmullRom)
                }
                ForEach(splitSegs) { seg in
                    RuleMark(
                        xStart: .value("Split Start", seg.start),
                        xEnd:   .value("Split End",   seg.end),
                        y:      .value("Split Avg",   seg.avg)
                    )
                    .foregroundStyle(.blue)
                    .lineStyle(StrokeStyle(lineWidth: 3.5))
                }
                if xAxisMode == .time {
                    ForEach(lapMinutes, id: \.self) { t in
                        RuleMark(x: .value("Lap", t))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                } else {
                    let f2 = unitSystem.kmDisplayFactor
                    ForEach(lapDistancesKm, id: \.self) { d in
                        RuleMark(x: .value("Lap", d * f2))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                if let sel = selectedMinute {
                    RuleMark(x: .value("Cursor", sel))
                        .foregroundStyle(.gray.opacity(0.4))
                }
            }
            .chartXScale(domain: xDomain)
            .chartYScale(domain: elevationRange)
            .chartXAxisLabel(xLabel, alignment: .trailing)
            .chartYAxisLabel(unit,   alignment: .top)
            .chartXAxis { xAxisMarks() }
            .chartYAxis {
                AxisMarks(preset: .automatic, position: .leading) {
                    AxisGridLine(); AxisValueLabel()
                }
            }
#if os(macOS)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - (proxy.plotFrame.map { geo[$0].origin.x } ?? 0)
                                selectedMinute = proxy.value(atX: x, as: Double.self)
                            case .ended:
                                selectedMinute = nil
                            }
                        }
                }
            }
#endif
            .frame(height: 160)
        }
    }
}

// MARK: - Speed chart

struct SpeedChart: View {
    let points:          [SpeedPoint]
    let lapMinutes:      [Double]
    let lapDistancesKm:  [Double]
    let xDomain:         ClosedRange<Double>
    let splits:          [(start: Double, end: Double)]

    @State private var selectedMinute: Double? = nil
    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric
    @AppStorage("chartXAxis") private var xAxisMode:  ChartXAxis = .time

    private var avgSpeed: Double {
        guard !points.isEmpty else { return 0 }
        return (points.map(\.speedKmh).reduce(0, +) / Double(points.count)) * unitSystem.speedFactor
    }

    private func xValue(_ pt: SpeedPoint) -> Double {
        xAxisMode == .time ? pt.minutes : pt.distanceKm * unitSystem.kmDisplayFactor
    }

    private var splitSegs: [SplitSegment] {
        let f = unitSystem.speedFactor
        return computeSplitSegments(boundaries: splits, points: points,
                                    xOf: xValue, valueOf: { $0.speedKmh * f })
    }

    var body: some View {
        let f    = unitSystem.speedFactor
        let unit = unitSystem.speedUnit
        let xLabel = xAxisMode == .time ? "min" : unitSystem.distanceUnit

        ChartCard(title: "Speed", unit: unit, icon: "speedometer") {
            Chart {
                ForEach(points) { pt in
                    LineMark(
                        x: .value("X",     xValue(pt)),
                        y: .value("Speed", pt.speedKmh * f)
                    )
                    .foregroundStyle(.orange.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .interpolationMethod(.catmullRom)
                }
                ForEach(splitSegs) { seg in
                    RuleMark(
                        xStart: .value("Split Start", seg.start),
                        xEnd:   .value("Split End",   seg.end),
                        y:      .value("Split Avg",   seg.avg)
                    )
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 3.5))
                }
                RuleMark(y: .value("Avg", avgSpeed))
                    .foregroundStyle(.orange.opacity(0.2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .trailing, alignment: .center) {
                        Text(String(format: "avg %.1f", avgSpeed))
                            .font(.caption2)
                            .foregroundStyle(.orange.opacity(0.4))
                    }
                if xAxisMode == .time {
                    ForEach(lapMinutes, id: \.self) { t in
                        RuleMark(x: .value("Lap", t))
                            .foregroundStyle(.purple.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                } else {
                    let f2 = unitSystem.kmDisplayFactor
                    ForEach(lapDistancesKm, id: \.self) { d in
                        RuleMark(x: .value("Lap", d * f2))
                            .foregroundStyle(.purple.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                if let sel = selectedMinute {
                    RuleMark(x: .value("Cursor", sel))
                        .foregroundStyle(.gray.opacity(0.4))
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxisLabel(xLabel, alignment: .trailing)
            .chartYAxisLabel(unit,   alignment: .top)
            .chartXAxis { xAxisMarks() }
            .chartYAxis {
                AxisMarks(preset: .automatic, position: .leading) {
                    AxisGridLine(); AxisValueLabel()
                }
            }
#if os(macOS)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - (proxy.plotFrame.map { geo[$0].origin.x } ?? 0)
                                selectedMinute = proxy.value(atX: x, as: Double.self)
                            case .ended:
                                selectedMinute = nil
                            }
                        }
                }
            }
#endif
            .frame(height: 140)
        }
    }
}

// MARK: - Heart rate chart

struct HeartRateChart: View {
    let points:          [HeartRatePoint]
    let lapMinutes:      [Double]
    let lapDistancesKm:  [Double]
    let xDomain:         ClosedRange<Double>
    let splits:          [(start: Double, end: Double)]

    @State private var selectedMinute: Double? = nil
    @AppStorage("chartXAxis") private var xAxisMode: ChartXAxis = .time
    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    private var avgBpm: Double {
        guard !points.isEmpty else { return 0 }
        return Double(points.map(\.bpm).reduce(0, +)) / Double(points.count)
    }

    private func xValue(_ pt: HeartRatePoint) -> Double {
        xAxisMode == .time ? pt.minutes : pt.distanceKm * unitSystem.kmDisplayFactor
    }

    private var splitSegs: [SplitSegment] {
        computeSplitSegments(boundaries: splits, points: points,
                             xOf: xValue, valueOf: { Double($0.bpm) })
    }

    var body: some View {
        let xLabel = xAxisMode == .time ? "min" : unitSystem.distanceUnit

        ChartCard(title: "Heart Rate", unit: "bpm", icon: "heart.fill") {
            Chart {
                ForEach(points) { pt in
                    LineMark(
                        x: .value("X",  xValue(pt)),
                        y: .value("HR", pt.bpm)
                    )
                    .foregroundStyle(.red.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .interpolationMethod(.catmullRom)
                }
                ForEach(splitSegs) { seg in
                    RuleMark(
                        xStart: .value("Split Start", seg.start),
                        xEnd:   .value("Split End",   seg.end),
                        y:      .value("Split Avg",   seg.avg)
                    )
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 3.5))
                }
                RuleMark(y: .value("Avg", avgBpm))
                    .foregroundStyle(.red.opacity(0.2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .trailing, alignment: .center) {
                        Text(String(format: "avg %.0f", avgBpm))
                            .font(.caption2)
                            .foregroundStyle(.red.opacity(0.4))
                    }
                if xAxisMode == .time {
                    ForEach(lapMinutes, id: \.self) { t in
                        RuleMark(x: .value("Lap", t))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                } else {
                    let f = unitSystem.kmDisplayFactor
                    ForEach(lapDistancesKm, id: \.self) { d in
                        RuleMark(x: .value("Lap", d * f))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                if let sel = selectedMinute {
                    RuleMark(x: .value("Cursor", sel))
                        .foregroundStyle(.gray.opacity(0.4))
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxisLabel(xLabel,  alignment: .trailing)
            .chartYAxisLabel("bpm",   alignment: .top)
            .chartXAxis { xAxisMarks() }
            .chartYAxis {
                AxisMarks(preset: .automatic, position: .leading) {
                    AxisGridLine(); AxisValueLabel()
                }
            }
#if os(macOS)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - (proxy.plotFrame.map { geo[$0].origin.x } ?? 0)
                                selectedMinute = proxy.value(atX: x, as: Double.self)
                            case .ended:
                                selectedMinute = nil
                            }
                        }
                }
            }
#endif
            .frame(height: 140)
        }
    }
}

// MARK: - Power chart

struct PowerChart: View {
    let points:          [PowerPoint]
    let lapMinutes:      [Double]
    let lapDistancesKm:  [Double]
    let xDomain:         ClosedRange<Double>
    let splits:          [(start: Double, end: Double)]

    @State private var selectedMinute: Double? = nil
    @AppStorage("chartXAxis") private var xAxisMode: ChartXAxis = .time
    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    private var avgWatts: Double {
        guard !points.isEmpty else { return 0 }
        return Double(points.map(\.watts).reduce(0, +)) / Double(points.count)
    }

    private func xValue(_ pt: PowerPoint) -> Double {
        xAxisMode == .time ? pt.minutes : pt.distanceKm * unitSystem.kmDisplayFactor
    }

    private var splitSegs: [SplitSegment] {
        computeSplitSegments(boundaries: splits, points: points,
                             xOf: xValue, valueOf: { Double($0.watts) })
    }

    var body: some View {
        let xLabel = xAxisMode == .time ? "min" : unitSystem.distanceUnit

        ChartCard(title: "Power", unit: "W", icon: "bolt.fill") {
            Chart {
                ForEach(points) { pt in
                    LineMark(
                        x: .value("X",     xValue(pt)),
                        y: .value("Power", pt.watts)
                    )
                    .foregroundStyle(.yellow.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .interpolationMethod(.catmullRom)
                }
                ForEach(splitSegs) { seg in
                    RuleMark(
                        xStart: .value("Split Start", seg.start),
                        xEnd:   .value("Split End",   seg.end),
                        y:      .value("Split Avg",   seg.avg)
                    )
                    .foregroundStyle(.yellow)
                    .lineStyle(StrokeStyle(lineWidth: 3.5))
                }
                RuleMark(y: .value("Avg", avgWatts))
                    .foregroundStyle(.yellow.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .trailing, alignment: .center) {
                        Text(String(format: "avg %.0f W", avgWatts))
                            .font(.caption2)
                            .foregroundStyle(.yellow.opacity(0.4))
                    }
                if xAxisMode == .time {
                    ForEach(lapMinutes, id: \.self) { t in
                        RuleMark(x: .value("Lap", t))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                } else {
                    let f = unitSystem.kmDisplayFactor
                    ForEach(lapDistancesKm, id: \.self) { d in
                        RuleMark(x: .value("Lap", d * f))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                if let sel = selectedMinute {
                    RuleMark(x: .value("Cursor", sel))
                        .foregroundStyle(.gray.opacity(0.4))
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxisLabel(xLabel, alignment: .trailing)
            .chartYAxisLabel("W",    alignment: .top)
            .chartXAxis { xAxisMarks() }
            .chartYAxis {
                AxisMarks(preset: .automatic, position: .leading) {
                    AxisGridLine(); AxisValueLabel()
                }
            }
#if os(macOS)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - (proxy.plotFrame.map { geo[$0].origin.x } ?? 0)
                                selectedMinute = proxy.value(atX: x, as: Double.self)
                            case .ended:
                                selectedMinute = nil
                            }
                        }
                }
            }
#endif
            .frame(height: 140)
        }
    }
}

// MARK: - Cadence chart

struct CadenceChart: View {
    let points:          [CadencePoint]
    let lapMinutes:      [Double]
    let lapDistancesKm:  [Double]
    let xDomain:         ClosedRange<Double>
    let splits:          [(start: Double, end: Double)]

    @State private var selectedMinute: Double? = nil
    @AppStorage("chartXAxis") private var xAxisMode: ChartXAxis = .time
    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    private var avgRpm: Double {
        guard !points.isEmpty else { return 0 }
        return Double(points.map(\.rpm).reduce(0, +)) / Double(points.count)
    }

    private func xValue(_ pt: CadencePoint) -> Double {
        xAxisMode == .time ? pt.minutes : pt.distanceKm * unitSystem.kmDisplayFactor
    }

    private var splitSegs: [SplitSegment] {
        computeSplitSegments(boundaries: splits, points: points,
                             xOf: xValue, valueOf: { Double($0.rpm) })
    }

    var body: some View {
        let xLabel = xAxisMode == .time ? "min" : unitSystem.distanceUnit

        ChartCard(title: "Cadence", unit: "rpm", icon: "circle.dotted.and.circle") {
            Chart {
                ForEach(points) { pt in
                    LineMark(
                        x: .value("X",       xValue(pt)),
                        y: .value("Cadence", pt.rpm)
                    )
                    .foregroundStyle(.teal.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .interpolationMethod(.catmullRom)
                }
                ForEach(splitSegs) { seg in
                    RuleMark(
                        xStart: .value("Split Start", seg.start),
                        xEnd:   .value("Split End",   seg.end),
                        y:      .value("Split Avg",   seg.avg)
                    )
                    .foregroundStyle(.teal)
                    .lineStyle(StrokeStyle(lineWidth: 3.5))
                }
                RuleMark(y: .value("Avg", avgRpm))
                    .foregroundStyle(.teal.opacity(0.2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .trailing, alignment: .center) {
                        Text(String(format: "avg %.0f", avgRpm))
                            .font(.caption2)
                            .foregroundStyle(.teal.opacity(0.4))
                    }
                if xAxisMode == .time {
                    ForEach(lapMinutes, id: \.self) { t in
                        RuleMark(x: .value("Lap", t))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                } else {
                    let f = unitSystem.kmDisplayFactor
                    ForEach(lapDistancesKm, id: \.self) { d in
                        RuleMark(x: .value("Lap", d * f))
                            .foregroundStyle(.orange.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                if let sel = selectedMinute {
                    RuleMark(x: .value("Cursor", sel))
                        .foregroundStyle(.gray.opacity(0.4))
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxisLabel(xLabel,  alignment: .trailing)
            .chartYAxisLabel("rpm",   alignment: .top)
            .chartXAxis { xAxisMarks() }
            .chartYAxis {
                AxisMarks(preset: .automatic, position: .leading) {
                    AxisGridLine(); AxisValueLabel()
                }
            }
#if os(macOS)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - (proxy.plotFrame.map { geo[$0].origin.x } ?? 0)
                                selectedMinute = proxy.value(atX: x, as: Double.self)
                            case .ended:
                                selectedMinute = nil
                            }
                        }
                }
            }
#endif
            .frame(height: 140)
        }
    }
}

// MARK: - Shared card wrapper

private struct ChartCard<Content: View>: View {
    let title:   String
    let unit:    String
    let icon:    String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.callout.bold())
                .foregroundStyle(.primary)
            content()
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Shared X-axis marks

/// Reads the active axis mode from AppStorage and returns appropriate tick formatting.
@AxisContentBuilder
private func xAxisMarks() -> some AxisContent {
    // Each chart reads chartXAxis independently; this helper is called from within
    // .chartXAxis{} where the view's @AppStorage state is in scope — but since
    // it's a free function we read UserDefaults directly.
    let isTime = (UserDefaults.standard.string(forKey: "chartXAxis") ?? "time") == "time"
    if isTime {
        AxisMarks(preset: .automatic) { value in
            AxisGridLine()
            AxisTick()
            AxisValueLabel {
                if let minutes = value.as(Double.self) {
                    let h = Int(minutes) / 60
                    let m = Int(minutes) % 60
                    Text(h > 0 ? "\(h)h\(m)m" : "\(m)m")
                        .font(.caption2)
                }
            }
        }
    } else {
        AxisMarks(preset: .automatic) { value in
            AxisGridLine()
            AxisTick()
            AxisValueLabel {
                if let d = value.as(Double.self) {
                    Text(d >= 1 ? String(format: "%.0f", d) : String(format: "%.1f", d))
                        .font(.caption2)
                }
            }
        }
    }
}
