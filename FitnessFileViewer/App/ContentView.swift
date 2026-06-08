import SwiftUI
import UniformTypeIdentifiers

// MARK: - Root view

struct ContentView: View {
    @StateObject private var vm = ActivityViewModel()
    @State  private var showPicker = false

    var body: some View {
        platformRoot
            // Shared file importer — triggered by both WelcomeView and toolbar buttons
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: [.gpxFile, .fitFile],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { vm.load(url: url) }
                case .failure(let err):
                    vm.errorMessage = err.localizedDescription
                }
            }
            .alert("Could Not Open File",
                   isPresented: Binding(
                       get: { vm.errorMessage != nil },
                       set: { if !$0 { vm.errorMessage = nil } }
                   )
            ) {
                Button("OK") { vm.errorMessage = nil }
            } message: {
                Text(vm.errorMessage ?? "")
            }
    }

    // MARK: - Platform layouts

#if os(macOS)
    @ViewBuilder
    private var platformRoot: some View {
        Group {
            if vm.activity == nil {
                WelcomeView { showPicker = true }
            } else {
                MacActivityView(vm: vm, showPicker: $showPicker)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        // ⌘O shortcut — belt-and-suspenders with the toolbar button
        .keyboardShortcut("o", modifiers: .command)
        .onAppear {
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.modifierFlags.contains(.command),
                   event.charactersIgnoringModifiers == "o" {
                    showPicker = true
                    return nil
                }
                return event
            }
        }
    }
#elseif os(visionOS)
    @ViewBuilder
    private var platformRoot: some View {
        if vm.activity == nil {
            WelcomeView { showPicker = true }
        } else {
            VisionOSActivityView(vm: vm, showPicker: $showPicker)
        }
    }
#else
    @ViewBuilder
    private var platformRoot: some View {
        if vm.activity == nil {
            WelcomeView { showPicker = true }
        } else {
            iOSActivityView(vm: vm, showPicker: $showPicker)
        }
    }
#endif
}

// MARK: - Welcome screen (shared)

struct WelcomeView: View {
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "figure.run.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.blue)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 6) {
                Text("Fitness File Viewer")
                    .font(.largeTitle.bold())
                Text("Open a .gpx or .fit file to view your activity on the map and charts.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            Button(action: onOpen) {
                Label("Open File…", systemImage: "folder.badge.plus")
                    .padding(.horizontal, 8)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}

// MARK: - macOS layout (HSplitView)

#if os(macOS)
struct MacActivityView: View {
    @ObservedObject var vm: ActivityViewModel
    @Binding var showPicker: Bool

    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    var body: some View {
        HSplitView {
            MapRouteView(coordinates: vm.routeCoordinates, region: vm.mapRegion)
                .frame(minWidth: 420)

            VStack(alignment: .leading, spacing: 0) {
                SummaryStatsView(activity: vm.activity)
                    .padding([.horizontal, .top], 16)
                    .padding(.bottom, 12)

                Divider()

                ScrollView {
                    ChartsView(
                        elevationPoints:  vm.elevationPoints,
                        speedPoints:      vm.speedPoints,
                        heartRatePoints:  vm.heartRatePoints,
                        powerPoints:      vm.powerPoints,
                        cadencePoints:    vm.cadencePoints,
                        lapMinutes:       vm.lapBoundaryMinutes,
                        lapDistancesKm:   vm.lapBoundaryDistancesKm
                    )
                    .padding(16)
                }
            }
            .frame(minWidth: 340)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Units", selection: $unitSystem) {
                    Text("km").tag(UnitSystem.metric)
                    Text("mi").tag(UnitSystem.imperial)
                }
                .pickerStyle(.segmented)
                .frame(width: 80)
                .help("Switch between metric and imperial units")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Open File…") { showPicker = true }
            }
        }
    }
}
#endif

// MARK: - visionOS layout (NavigationSplitView)

#if os(visionOS)
struct VisionOSActivityView: View {
    @ObservedObject var vm: ActivityViewModel
    @Binding var showPicker: Bool

    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    var body: some View {
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SummaryStatsView(activity: vm.activity)
                        .padding([.horizontal, .top], 16)
                        .padding(.bottom, 12)
                    Divider()
                    ChartsView(
                        elevationPoints:  vm.elevationPoints,
                        speedPoints:      vm.speedPoints,
                        heartRatePoints:  vm.heartRatePoints,
                        powerPoints:      vm.powerPoints,
                        cadencePoints:    vm.cadencePoints,
                        lapMinutes:       vm.lapBoundaryMinutes,
                        lapDistancesKm:   vm.lapBoundaryDistancesKm
                    )
                    .padding(16)
                }
            }
            .navigationTitle(vm.activity?.activityName ?? "Activity")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Picker("Units", selection: $unitSystem) {
                        Text("km").tag(UnitSystem.metric)
                        Text("mi").tag(UnitSystem.imperial)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 80)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showPicker = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                }
            }
        } detail: {
            MapRouteView(coordinates: vm.routeCoordinates, region: vm.mapRegion)
        }
    }
}
#endif

// MARK: - iOS layout (TabView)

#if os(iOS)
struct iOSActivityView: View {
    @ObservedObject var vm: ActivityViewModel
    @Binding var showPicker: Bool

    @AppStorage("unitSystem") private var unitSystem: UnitSystem = .metric

    var body: some View {
        TabView {
            // ── Map tab ──────────────────────────────────────────────────────
            MapRouteView(coordinates: vm.routeCoordinates, region: vm.mapRegion)
                .ignoresSafeArea(edges: .bottom)
                .tabItem { Label("Map", systemImage: "map.fill") }

            // ── Details tab ──────────────────────────────────────────────────
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        SummaryStatsView(activity: vm.activity)
                            .padding([.horizontal, .top], 16)
                            .padding(.bottom, 12)
                        Divider()
                        ChartsView(
                            elevationPoints:  vm.elevationPoints,
                            speedPoints:      vm.speedPoints,
                            heartRatePoints:  vm.heartRatePoints,
                            powerPoints:      vm.powerPoints,
                            cadencePoints:    vm.cadencePoints,
                            lapMinutes:       vm.lapBoundaryMinutes,
                            lapDistancesKm:   vm.lapBoundaryDistancesKm
                        )
                        .padding(16)
                    }
                }
                .navigationTitle(vm.activity?.activityName ?? "Activity")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Picker("Units", selection: $unitSystem) {
                            Text("km").tag(UnitSystem.metric)
                            Text("mi").tag(UnitSystem.imperial)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 80)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showPicker = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                    }
                }
            }
            .tabItem { Label("Details", systemImage: "chart.line.uptrend.xyaxis") }
        }
    }
}
#endif
