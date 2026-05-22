import SwiftUI
import MapKit

struct MapRouteView: View {
    let coordinates: [CLLocationCoordinate2D]
    let region: MKCoordinateRegion

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position) {
            if coordinates.count >= 2 {
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        .blue,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                    )
            }

            if let start = coordinates.first {
                Annotation("Start", coordinate: start, anchor: .center) {
                    RouteMarker(color: .green, symbol: "figure.walk")
                }
            }

            if let end = coordinates.last, coordinates.count > 1 {
                Annotation("Finish", coordinate: end, anchor: .center) {
                    RouteMarker(color: .red, symbol: "flag.checkered")
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
#if os(macOS)
            MapZoomStepper()
#endif
        }
        .task(id: coordinates.count) {
            withAnimation(.easeInOut(duration: 0.6)) {
                position = coordinates.isEmpty ? .automatic : .region(region)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if coordinates.isEmpty {
                Label("No GPS data", systemImage: "location.slash")
                    .font(.caption)
                    .padding(8)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding(12)
            }
        }
    }
}

// MARK: - Marker callout

private struct RouteMarker: View {
    let color: Color
    let symbol: String

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
                .frame(width: 26, height: 26)
                .shadow(radius: 2)
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
