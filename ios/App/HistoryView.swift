import RoughlyThereCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                ForEach(model.checks) { check in
                    VStack(alignment: .leading, spacing: 4) {
                        CheckHeader(check: check)
                        switch check.state {
                        case .pending: Text("Waiting for an answer")
                        case .expired: Text("No answer")
                        case .answered:
                            if let answer = model.answer(to: check) {
                                AnswerView(answer: answer, showsMap: false)
                            } else {
                                Text("Cannot be read on this phone")
                            }
                        }
                    }
                }
                if model.hasOlderChecks {
                    ActionButton("Show older checks") { await model.run { try await model.loadOlderChecks() } }
                }
            } footer: {
                Text("""
                Both of you see the same list, with exactly what was shown. \
                Checks are removed after 30 days.
                """)
            }
        }
        .overlay { if model.checks.isEmpty { ContentUnavailableView("No checks yet", systemImage: "clock") } }
        .navigationTitle("History")
        .refreshable { await model.refresh() }
    }
}

/// Who checked whom, and when. On two lines when one is too short, such as with large text.
private struct CheckHeader: View {
    @Environment(AppModel.self) private var model
    let check: Check

    private var title: LocalizedStringKey {
        switch (check.direction, check.kind) {
        case (.incoming, .exact): "\(model.partnerNameFirst) asked for your exact position"
        case (.outgoing, .exact): "You asked \(model.partnerName) for the exact position"
        case (.incoming, _): "\(model.partnerNameFirst) checked you"
        case (.outgoing, _): "You checked \(model.partnerName)"
        }
    }

    private var who: some View {
        Label(title, systemImage: check.direction == .incoming ? "arrow.down.left" : "arrow.up.right")
    }
    private var time: some View {
        Text(check.createdAt, format: .dateTime.month().day().hour().minute())
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { who; Spacer(); time }
            VStack(alignment: .leading) { who; time }
        }
        .font(.footnote).foregroundStyle(.secondary)
    }
}
