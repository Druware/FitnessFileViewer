import SwiftUI

@main
struct FitnessFileViewerApp: App {
    var body: some Scene {
#if os(macOS)
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1200, height: 750)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) {
                AboutCommandButton()
            }
        }

        Window("About Fitness File Viewer", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
#else
        WindowGroup {
            ContentView()
        }
#endif
    }
}
