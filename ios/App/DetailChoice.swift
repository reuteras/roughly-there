import RoughlyThereCore
import SwiftUI

/// How exact a position the partner gets outside the owner's places, with a map that shows it.
struct DetailChoice: View {
    @Environment(AppModel.self) private var model
    let fix: Fix?

    var body: some View {
        AnswerMap(content: Self.answer(for: model.settings.precision, fix: fix).content)
        DetailPicker()
    }

    /// What the detail alone shows, outside places and private time.
    static func answer(for precision: Precision, fix: Fix?) -> Answer {
        var settings = SharingSettings()
        settings.precision = precision
        return AnswerBuilder.answer(settings: settings, fix: fix, departure: nil, now: Date())
    }
}

struct DetailPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Picker("Detail", selection: Binding(
            get: { model.settings.precision },
            set: { new in model.update { $0.precision = new } }
        )) {
            ForEach(Precision.allCases, id: \.self) { Text($0.title) }
        }
    }
}
