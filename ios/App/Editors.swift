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

    /// To know whether something would be lost by closing.
    @State private var original: Place?

    private var isNew: Bool { model.settings.place(place.id) == nil }
    private var hasChanges: Bool {
        guard let original else { return false }
        // A new place follows the map from the start, and the map moves a saved one by less than a point on the screen.
        let isMoved = original.center != Point(latitude: 0, longitude: 0)
            && original.center.distance(to: place.center) > max(10, original.outerRadius / 20)
        return isMoved || place.label != original.label || place.radius != original.radius
            || place.rectangle != original.rectangle
    }
    private var isLocated: Bool { place.center != Point(latitude: 0, longitude: 0) }
    private var label: String { place.label.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("What \(model.partnerName) sees") {
                    TextField("At work, At the gym, Shopping…", text: $place.label)
                }
                Section {
                    Map(position: $camera) {
                        UserAnnotation()
                        PlaceShape(outline: place.outline)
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
                    Text("Move the map under the marked area")
                }
                PlaceShapeSection(place: $place) { move(to: place.center) }
                if !isNew {
                    Button("Delete place", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle(isNew ? "New place" : "Place").navigationBarTitleDisplayMode(.inline)
            .cancellable(hasChanges: hasChanges)
            .onAppear {
                if original == nil { original = place }
                // Not .automatic as the fallback: it fits the map to the place, the place follows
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

    private func move(to point: Point) {
        guard point != Point(latitude: 0, longitude: 0) else { return }
        place.center = point
        let span = max(400, place.outerRadius * 3)
        camera = .region(MKCoordinateRegion(center: point.coordinate, latitudinalMeters: span,
                                            longitudinalMeters: span))
    }
}

/// Small text, in an area large enough to tap: Apple's smallest is 44 by 44 points.
private struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.footnote).foregroundStyle(.tint).opacity(configuration.isPressed ? 0.5 : 1)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(.rect)
    }
}

struct RouteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var route: Route
    @State private var searching = false
    @State private var confirmingDelete = false

    /// To know whether something would be lost by closing.
    @State private var original: Route?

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
                    HStack { Text("Stations, in order"); Spacer(); EditButton().buttonStyle(HeaderButtonStyle()) }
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
            .onAppear { if original == nil { original = route } }
            .cancellable(hasChanges: original != nil && route != original)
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
