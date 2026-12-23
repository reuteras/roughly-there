import RoughlyThereCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.checks) { check in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(check.direction == .incoming
                                        ? "\(model.partnerName) checked you" : "You checked \(model.partnerName)",
                                    systemImage: check.direction == .incoming ? "arrow.down.left" : "arrow.up.right")
                                Spacer()
                                Text(check.createdAt, format: .dateTime.month().day().hour().minute())
                            }
                            .font(.footnote).foregroundStyle(.secondary)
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
}
