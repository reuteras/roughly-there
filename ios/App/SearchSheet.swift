import MapKit
import RoughlyThereCore
import SwiftUI

struct SearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (String, Point) -> Void
    @State private var text = ""
    @State private var results: [MKMapItem] = []
    @State private var problem: Problem?

    private enum Problem { case nothingFound, failed }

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
            .overlay {
                switch problem {
                case .nothingFound: ContentUnavailableView.search(text: text)
                case .failed:
                    ContentUnavailableView("Search doesn't work right now", systemImage: "wifi.slash",
                        description: Text("Check that you are online, and try again."))
                case nil: EmptyView()
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
            .task(id: text) { await search() }
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func search() async {
        problem = nil
        guard text.count > 2 else {
            results = []
            return
        }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        var found: [MKMapItem] = []
        var newProblem: Problem?
        do {
            found = try await MKLocalSearch(request: request).start().mapItems
            if found.isEmpty { newProblem = .nothingFound }
        } catch {
            // Apple reports that nothing matches as an error.
            newProblem = (error as? MKError)?.code == .placemarkNotFound ? .nothingFound : .failed
        }
        // The text has changed, and another search has taken over.
        guard !Task.isCancelled else { return }
        (results, problem) = (found, newProblem)
    }
}
