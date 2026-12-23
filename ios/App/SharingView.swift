import RoughlyThereCore
import SwiftUI

struct SharingView: View {
    @Environment(AppModel.self) private var model
    @State private var preview: Answer?
    @State private var loadingPreview = false
    @State private var editedPlace: Place?
    @State private var editedRoute: Route?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Detail", selection: Binding(
                        get: { model.settings.precision },
                        set: { new in model.update { $0.precision = new } }
                    )) {
                        ForEach(Precision.allCases, id: \.self) { Text($0.title) }
                    }
                    Button("See what \(model.partnerName) would see now") {
                        Task {
                            loadingPreview = true
                            preview = await model.preview()
                            loadingPreview = false
                        }
                    }
                    .disabled(loadingPreview)
                    if let preview { AnswerView(answer: preview) }
                } header: {
                    Text("Outside your places")
                } footer: {
                    Text("This is your choice alone. \(model.partnerName) chooses separately.")
                }

                Section {
                    ForEach(model.settings.places) { place in
                        Button { editedPlace = place } label: {
                            LabeledContent(place.label, value: String(localized: "\(Int(place.radius)) m radius"))
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { model.settings.places[$0].id }
                        model.update { settings in ids.forEach { settings.removePlace($0) } }
                    }
                    Button("Add place") {
                        editedPlace = Place(label: "", center: Point(latitude: 0, longitude: 0), radius: 150)
                    }
                } header: {
                    Text("Places")
                } footer: {
                    Text("Inside a place, only its name is shared, never where in it you are.")
                }

                Section {
                    ForEach(model.settings.routes) { route in
                        Button { editedRoute = route } label: {
                            LabeledContent(title(route), value: "\(route.usualMinutes) min")
                        }
                    }
                    .onDelete { offsets in model.update { $0.routes.remove(atOffsets: offsets) } }
                    Button("Add route") {
                        let places = model.settings.places
                        editedRoute = Route(from: places[0].id, to: places[1].id, usualMinutes: 30)
                    }
                    .disabled(model.settings.places.count < 2)
                } header: {
                    Text("Routes")
                } footer: {
                    Text(model.settings.places.count < 2
                        ? "Add two places first, such as home and work."
                        : """
                        Shows "On route" where there is no signal, such as the subway. \
                        Needs location set to Always.
                        """)
                }

                Section {
                    Toggle("Answer automatically", isOn: Binding(
                        get: { model.settings.answersAutomatically },
                        set: { new in
                            model.update { $0.answersAutomatically = new }
                            if new { model.location.askPermission(always: true) }
                        }
                    ))
                    if model.settings.answersAutomatically || !model.settings.routes.isEmpty,
                        model.authorization == .authorizedWhenInUse, !AppDelegate.isDemo {
                        Button("Allow location \"Always\"") { model.location.askPermission(always: true) }
                    }
                } footer: {
                    Text("""
                    Works with the app closed if location is set to Always, here or in iPhone Settings. \
                    When off, or when notifications are off, you tap Share for each check.
                    """)
                }
            }
            .buttonStyle(.borderless)
            .navigationTitle("I share")
            .onAppear {
                if AppDelegate.demo == "place" { editedPlace = model.settings.places.first }
                if AppDelegate.demo == "route" { editedRoute = model.settings.routes.first }
            }
            .onChange(of: model.settings) { preview = nil }
            .sheet(item: $editedPlace) { PlaceEditor(place: $0) }
            .sheet(item: $editedRoute) { RouteEditor(route: $0) }
        }
    }

    private func title(_ route: Route) -> String {
        let name = { (id: UUID) in model.settings.place(id)?.label ?? "?" }
        return "\(name(route.from)) \(route.bothWays ? "↔" : "→") \(name(route.to))"
    }
}
