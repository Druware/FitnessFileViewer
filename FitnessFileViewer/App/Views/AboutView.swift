#if os(macOS)
import SwiftUI

struct AboutView: View {
    private let appName    = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Fitness File Viewer"
    private let version    = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private let build      = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    private let copyright  = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? ""

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "figure.run.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(.blue)
                .symbolRenderingMode(.hierarchical)
                .padding(.top, 28)
                .padding(.bottom, 16)

            Text(appName)
                .font(.title2.bold())

            Text("Version \(version) (\(build))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            Divider()
                .padding(.vertical, 16)

            Text("View GPS and FIT activity files.\nInspect routes, stats, and charts.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Divider()
                .padding(.vertical, 16)

            Text(copyright)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 24)
        }
        .frame(width: 320)
        .fixedSize()
    }
}

// Wrapper used by the Commands block — lets @Environment(\.openWindow) work inside a menu item.
struct AboutCommandButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About Fitness File Viewer") {
            openWindow(id: "about")
        }
    }
}
#endif
