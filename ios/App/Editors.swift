import MapKit
import RoughlyThereCore
import SwiftUI

struct PlaceEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var place: Place
    @State private var camera: MapCameraPosition = .automatic
    @State private var searching = false
    @State private var confirmingDelete = false

    private var isNew: Bool { model.settings.place(place.id) == nil }
    private var isLocated: Bool { place.center != Point(latitude: 0, longitude: 0) }
    private var label: String { place.label.trimmingCharacters(in: .whitespacesAndNewlines) }

    // Doubling steps feel even, from a small shop to a campus.
    private var size: Binding<Double> {
        Binding(get: { log2(place.radius) }, set: { place.radius = (pow(2, $0) / 10).rounded() * 10 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What \(model.partnerName) sees") {
                    TextField("At work, At the gym, Shopping…", text: $place.label)
                }
                Section {
                    Map(position: $camera) {
                        UserAnnotation()
                        MapCircle(center: place.center.coordinate, radius: place.radius)
                            .foregroundStyle(.tint.opacity(0.2)).stroke(.tint, lineWidth: 2)
                    }
                    .onMapCameraChange(frequency: .continuous) { context in
                        // Until a start is chosen the map shows a whole country or more.
                        if isLocated || context.camera.distance < 50_000 {
                            place.center = Point(context.camera.centerCoordinate)
                        }
                    }
                    .frame(height: 280).listRowInsets(EdgeInsets())
                    Button("Search for an address") { searching = true }
                    Button("Use my position") {
                        Task {
                            if let fix = await model.location.currentFix() {
                                move(to: fix.point)
                            } else {
                                model.location.askPermission(always: false)
                            }
                        }
                    }
                } header: {
                    Text("Move the map to place the circle")
                }
                Section {
                    LabeledContent("Radius", value: "\(Int(place.radius)) m")
                    Slider(value: size, in: log2(Place.radiusRange.lowerBound)...log2(Place.radiusRange.upperBound)) {
                        Text("Radius")
                    }
                    // Otherwise VoiceOver reads how far along the slider is, in percent.
                    .accessibilityValue(spokenRadius)
                    // On more lines when they don't fit on one, such as with large text.
                    ViewThatFits(in: .horizontal) {
                        HStack { smallPresets; largePresets }
                        VStack(alignment: .leading) { HStack { smallPresets }; HStack { largePresets } }
                        VStack(alignment: .leading) { smallPresets; largePresets }
                    }
                } footer: {
                    Text("""
                    Cover the whole building with some margin, since GPS is less exact indoors. \
                    For several buildings, add several places with the same name.
                    """)
                }
                if !isNew {
                    Button("Delete place", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle(isNew ? "New place" : "Place").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // Not .automatic as the fallback: it fits the map to the circle, the circle follows
                // the map, and the two chase each other for good when the phone has no position.
                if isLocated { move(to: place.center) } else { camera = .userLocation(fallback: .rect(.world)) }
            }
            .sheet(isPresented: $searching) { SearchSheet { _, point in move(to: point) } }
            .confirmationDialog("Delete this place?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete place", role: .destructive) {
                    model.update { $0.removePlace(place.id) }
                    dismiss()
                }
            } message: { Text("Routes to and from it are deleted too.") }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        place.label = label
                        model.update { settings in
                            if let index = settings.places.firstIndex(where: { $0.id == place.id }) {
                                settings.places[index] = place
                            } else {
                                settings.places.append(place)
                            }
                        }
                        dismiss()
                    }
                    .disabled(label.isEmpty || !isLocated)
                }
            }
        }
    }

    private var spokenRadius: String {
        Measurement(value: place.radius, unit: UnitLength.meters)
            .formatted(.measurement(width: .wide, usage: .asProvided))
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
        Button(name) { place.radius = radius; move(to: place.center) }
            .buttonStyle(.bordered).font(.footnote)
    }

    private func move(to point: Point) {
        guard point != Point(latitude: 0, longitude: 0) else { return }
        place.center = point
        let span = max(400, place.radius * 3)
        camera = .region(MKCoordinateRegion(center: point.coordinate, latitudinalMeters: span,
                                            longitudinalMeters: span))
    }
}

struct RouteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var route: Route
    @State private var searching = false
    @State private var confirmingDelete = false

    private var isNew: Bool { !model.settings.routes.contains { $0.id == route.id } }

    private var updated: SharingSettings {
        var settings = model.settings
        if let index = settings.routes.firstIndex(where: { $0.id == route.id }) {
            settings.routes[index] = route
        } else {
            settings.routes.append(route)
        }
        return settings
    }
    private var watched: Int { WatchedRegion.needed(for: updated).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    picker("From", $route.from)
                    picker("To", $route.to)
                    Toggle("Also the other way", isOn: $route.bothWays)
                    Stepper("Usually \(route.usualMinutes) min", value: $route.usualMinutes, in: 5...240, step: 5)
                }
                Section {
                    ForEach(route.stations) { Text($0.name) }
                        .onDelete { route.stations.remove(atOffsets: $0) }
                        .onMove { route.stations.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add station") { searching = true }
                } header: {
                    HStack { Text("Stations, in order"); Spacer(); EditButton().font(.footnote) }
                } footer: {
                    if watched > WatchedRegion.limit {
                        Text("""
                        iPhone can follow \(WatchedRegion.limit) points for all your routes, \
                        and this makes \(watched). Remove some stations.
                        """).foregroundStyle(.red)
                    } else {
                        Text("""
                        Optional. A station above ground, or one where you change, works best. \
                        Without one, the app can only say "Probably on route".
                        """)
                    }
                }
                if !isNew {
                    Button("Delete route", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle("Route").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $searching) {
                SearchSheet { name, point in route.stations.append(Station(name: name, center: point)) }
            }
            .confirmationDialog("Delete this route?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete route", role: .destructive) {
                    model.update { settings in settings.routes.removeAll { $0.id == route.id } }
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let settings = updated
                        model.update { $0 = settings }
                        model.location.askPermission(always: true)
                        dismiss()
                    }
                    .disabled(route.from == route.to || watched > WatchedRegion.limit)
                }
            }
        }
    }

    private func picker(_ title: LocalizedStringKey, _ selection: Binding<UUID>) -> some View {
        Picker(title, selection: selection) { ForEach(model.settings.places) { Text($0.label).tag($0.id) } }
    }
}

struct SearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (String, Point) -> Void
    @State private var text = ""
    @State private var results: [MKMapItem] = []

    var body: some View {
        NavigationStack {
            List(results, id: \.self) { item in
                Button {
                    onPick(item.name ?? text, Point(item.placemark.coordinate))
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.name ?? String(localized: "Unnamed"))
                        Text(item.placemark.title ?? "").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
            .task(id: text) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, text.count > 2 else { return }
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = text
                if let response = try? await MKLocalSearch(request: request).start(), !Task.isCancelled {
                    results = response.mapItems
                }
            }
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
