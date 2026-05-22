import SwiftUI

struct SummaryStatsView: View {
    let activity: (any ActivityDataSource)?

    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Activity name / sport
            VStack(alignment: .leading, spacing: 2) {
                if let name = activity?.activityName {
                    Text(name)
                        .font(.headline)
                        .lineLimit(1)
                }
                if let sport = activity?.sport {
                    Text(sport.capitalized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // Metric chips
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
                StatChip(label: "Distance",    value: distanceText,   icon: "arrow.triangle.swap")
                StatChip(label: "Duration",    value: durationText,   icon: "timer")
                StatChip(label: "Ascent",      value: ascentText,     icon: "arrow.up.right")
                StatChip(label: "Descent",     value: descentText,    icon: "arrow.down.right")
                StatChip(label: "Avg Speed",   value: avgSpeedText,   icon: "speedometer")
                StatChip(label: "Avg HR",      value: avgHRText,      icon: "heart.fill")
                StatChip(label: "Avg Power",   value: avgPowerText,   icon: "bolt.fill")
                StatChip(label: "Avg Cadence", value: avgCadenceText, icon: "circle.dotted.and.circle")
            }
        }
    }

    // MARK: - Formatted values

    private var distanceText: String {
        guard let d = activity?.totalDistance else { return "–" }
        return String(format: "%.2f \(unitSystem.distanceUnit)", d * unitSystem.distanceFactor)
    }

    private var durationText: String {
        guard let s = activity?.totalDuration else { return "–" }
        let h = Int(s) / 3600
        let m = (Int(s) % 3600) / 60
        let sec = Int(s) % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, sec)
            : String(format: "%d:%02d", m, sec)
    }

    private var ascentText: String {
        activity?.totalAscent.map {
            String(format: "+%.0f \(unitSystem.elevationUnit)", $0 * unitSystem.elevationFactor)
        } ?? "–"
    }

    private var descentText: String {
        activity?.totalDescent.map {
            String(format: "−%.0f \(unitSystem.elevationUnit)", $0 * unitSystem.elevationFactor)
        } ?? "–"
    }

    private var avgSpeedText: String {
        let speeds = activity?.samples.compactMap(\.speed) ?? []
        guard !speeds.isEmpty else { return "–" }
        let avgKmh = (speeds.reduce(0, +) / Double(speeds.count)) * 3.6
        return String(format: "%.1f \(unitSystem.speedUnit)", avgKmh * unitSystem.speedFactor)
    }

    private var avgHRText: String {
        let hrs = activity?.samples.compactMap(\.heartRate) ?? []
        guard !hrs.isEmpty else { return "–" }
        let avg = hrs.reduce(0, +) / hrs.count
        return "\(avg) bpm"
    }

    private var avgPowerText: String {
        let powers = activity?.samples.compactMap(\.power) ?? []
        guard !powers.isEmpty else { return "–" }
        let avg = powers.reduce(0, +) / powers.count
        return "\(avg) W"
    }

    private var avgCadenceText: String {
        let cadences = activity?.samples.compactMap(\.cadence) ?? []
        guard !cadences.isEmpty else { return "–" }
        let avg = cadences.reduce(0, +) / cadences.count
        return "\(avg) rpm"
    }
}

// MARK: - Individual chip

private struct StatChip: View {
    let label: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }
}
