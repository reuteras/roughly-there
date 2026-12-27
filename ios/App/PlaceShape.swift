import MapKit
import RoughlyThereCore
import SwiftUI

/// The circle or rectangle of a place, on the map.
struct PlaceShape: MapContent {
    let outline: PlaceOutline

    var body: some MapContent {
        if outline.rectangle == nil {
            MapCircle(center: outline.center.coordinate, radius: outline.radius)
                .foregroundStyle(.tint.opacity(0.2)).stroke(.tint, lineWidth: 2)
        } else {
            MapPolygon(coordinates: outline.corners.map(\.coordinate))
                .foregroundStyle(.tint.opacity(0.2)).stroke(.tint, lineWidth: 2)
        }
    }
}

/// The form of a place, and its size.
struct PlaceShapeSection: View {
    @Binding var place: Place
    /// Shows the whole place on the map again.
    let showAll: () -> Void
    /// So that a look at the circle doesn't lose the rectangle.
    @State private var lastRectangle: Place.Rectangle?

    var body: some View {
        Section {
            Picker("Shape", selection: isRectangle) {
                Text("Circle").tag(false)
                Text("Rectangle").tag(true)
            }
            .pickerStyle(.segmented)
            if let rectangle = place.rectangle {
                LengthSlider(name: "Length", meters: side(\.length, of: rectangle), range: Place.sideRange)
                LengthSlider(name: "Width", meters: side(\.width, of: rectangle), range: Place.sideRange)
                LabeledContent("Angle", value: degrees(rectangle.angle))
                Slider(value: side(\.angle, of: rectangle), in: 0...179, step: 1) { Text("Angle") }
                    .accessibilityValue(degrees(rectangle.angle))
            } else {
                LengthSlider(name: "Radius", meters: $place.radius, range: Place.radiusRange)
                // On more lines when they don't fit on one, such as with large text.
                ViewThatFits(in: .horizontal) {
                    HStack { smallPresets; largePresets }
                    VStack(alignment: .leading) { HStack { smallPresets }; HStack { largePresets } }
                    VStack(alignment: .leading) { smallPresets; largePresets }
                }
            }
        } footer: {
            Text("""
                Cover the whole building with some margin, since GPS is less exact indoors. \
                For several buildings, add several places with the same name.
                """)
        }
    }

    private var isRectangle: Binding<Bool> {
        Binding(get: { place.rectangle != nil }, set: { new in
            guard new != (place.rectangle != nil) else { return }
            if new {
                place.rectangle = lastRectangle ?? .covering(place.radius)
            } else {
                lastRectangle = place.rectangle
                place.rectangle = nil
            }
            showAll()
        })
    }

    private func side(_ path: WritableKeyPath<Place.Rectangle, Double>, of rectangle: Place.Rectangle)
        -> Binding<Double> {
        Binding(get: { rectangle[keyPath: path] }, set: { place.rectangle?[keyPath: path] = $0 })
    }

    private func degrees(_ value: Double) -> String {
        Measurement(value: value, unit: UnitAngle.degrees).formatted(.measurement(width: .narrow))
    }

    @ViewBuilder private var smallPresets: some View {
        preset("Shop", 60)
        preset("Office", 150)
    }
    @ViewBuilder private var largePresets: some View {
        preset("Large office", 400)
        preset("Campus", 1_000)
    }

    private func preset(_ name: LocalizedStringKey, _ radius: Double) -> some View {
        // Not blue, which is hard to read on the gray of the button.
        Button { place.radius = radius; showAll() } label: { Text(name).foregroundStyle(Color.primary) }
            .buttonStyle(.bordered).font(.footnote)
    }
}

private struct LengthSlider: View {
    let name: LocalizedStringKey
    @Binding var meters: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(name, value: "\(Int(meters)) m")
        // Doubling steps feel even, from a small shop to a campus.
        Slider(value: Binding(get: { log2(meters) }, set: { meters = (pow(2, $0) / 10).rounded() * 10 }),
            in: log2(range.lowerBound)...log2(range.upperBound)) { Text(name) }
            // Otherwise VoiceOver reads how far along the slider is, in percent.
            .accessibilityValue(Measurement(value: meters, unit: UnitLength.meters)
                .formatted(.measurement(width: .wide, usage: .asProvided)))
    }
}
