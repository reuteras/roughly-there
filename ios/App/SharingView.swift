import RoughlyThereCore
import SwiftUI

struct SharingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var isApproximate = false
    /// Fetched when the screen opens, so that changing the detail needs no new GPS fix.
    @State private var fix: Fix?
    @State private var editedPlace: Place?
    @State private var editedRoute: Route?

    var body: some View {
        NavigationStack {
            Form {
                if isApproximate {
                    Section {
                        Button("Open iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    } footer: {
                        Text("""
                        Precise Location is off for this app. The area shown can be larger than you chose, \
                        and your places and routes don't work.
                        """)
                    }
                }

                PrivateTimeSection()

                Section {
                    DetailChoice(fix: fix)
                    if now.content != outside.content {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Right now \(model.partnerName) would see").font(.footnote).foregroundStyle(.secondary)
                            AnswerView(answer: now, showsMap: false)
                        }
                    }
                } header: {
                    Text("Outside your places")
                } footer: {
                    Text("This is your choice alone. \(model.partnerNameFirst) chooses separately.")
                }

                Section {
                    ForEach(model.settings.places) { place in
                        Button { editedPlace = place } label: {
                            LabeledContent(place.label, value: size(place))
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
                    Text("""
                        Inside a place, its name and area are shared, never where in it you are. \
                        With the detail "No position", only the name is.
                        """)
                }

                Section {
                    ForEach(model.settings.routes) { route in
                        Button { editedRoute = route } label: {
                            LabeledContent {
                                Text(verbatim: "\(route.usualMinutes) min")
                            } label: {
                                Text(title(route)).accessibilityLabel(spokenTitle(route))
                            }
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
                            if new, !model.askOnceForAlways() { model.location.askPermission(always: false) }
                        }
                    ))
                    if model.settings.answersAutomatically || !model.settings.routes.isEmpty,
                        model.authorization == .authorizedWhenInUse, !AppDelegate.isDemo {
                        ActionButton("Set location to \"Always\"") { await model.askForAlways(); return true }
                    }
                } footer: {
                    Text("""
                    Works with the app closed if location is set to Always, here or in iPhone Settings. \
                    When off, or when notifications are off, you tap Share for each check.
                    """)
                }

                ExactRequestsSetting()
            }
            .navigationTitle("I share")
            .onAppear {
                if AppDelegate.demo == "place" { editedPlace = model.settings.places.first }
                if AppDelegate.demo == "route" { editedRoute = model.settings.routes.first }
            }
            .task(id: phase) {
                // Also after a visit to iPhone Settings.
                guard phase == .active else { return }
                isApproximate = !AppDelegate.isDemo && model.location.isApproximate
                fix = await model.location.currentFix()
            }
            .refreshable { fix = await model.location.currentFix() }
            .sheet(item: $editedPlace) { PlaceEditor(place: $0) }
            .sheet(item: $editedRoute) { RouteEditor(route: $0) }
        }
    }

    private func size(_ place: Place) -> String {
        guard let rectangle = place.rectangle else { return String(localized: "\(Int(place.radius)) m radius") }
        return "\(Int(rectangle.length)) × \(Int(rectangle.width)) m"
    }

    private var outside: Answer { DetailChoice.answer(for: model.settings.precision, fix: fix) }

    /// Exactly what the partner would get, places, routes and private time included.
    private var now: Answer {
        AnswerBuilder.answer(settings: model.settings, fix: fix, departure: model.state.departure, now: Date())
    }

    private func title(_ route: Route) -> String {
        "\(name(route.from)) \(route.bothWays ? "↔" : "→") \(name(route.to))"
    }

    /// Words instead of the arrow, for VoiceOver.
    private func spokenTitle(_ route: Route) -> Text {
        route.bothWays
            ? Text("Between \(name(route.from)) and \(name(route.to))")
            : Text("From \(name(route.from)) to \(name(route.to))")
    }

    private func name(_ place: UUID) -> String { model.settings.place(place)?.label ?? "?" }
}
