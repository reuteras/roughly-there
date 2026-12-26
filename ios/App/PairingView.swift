import CoreImage.CIFilterBuiltins
import RoughlyThereCore
import SwiftUI

struct PairingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("You are told about every check", systemImage: "bell")
                    Label("Each of you chooses how much to share", systemImage: "hand.raised")
                    Label("You agree on how many checks a day", systemImage: "number")
                    Label("Either of you can leave at any time", systemImage: "door.left.hand.open")
                } header: {
                    Text("The same for both of you")
                } footer: {
                    Text("Positions are encrypted on your phone, so only your partner can read them.")
                }

                if let waiting = model.state.pair?.waiting {
                    WaitingSection(waiting: waiting)
                } else {
                    inviteSections
                }

                AboutSection()
            }
            .navigationTitle("Roughly There")
            .disabled(model.busy)
        }
    }

    @ViewBuilder private var inviteSections: some View {
        @Bindable var model = model
        Section("Invite your partner") {
            if let invite = model.invite {
                if let code = qrCode(invite.url.absoluteString) {
                    Image(uiImage: code).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 220).frame(maxWidth: .infinity)
                        .accessibilityLabel("QR code with your invite")
                }
                ShareLink("Send invite", item: invite.url.absoluteString)
                Text("Works once, for 24 hours. Send it only to your partner.")
                    .font(.footnote).foregroundStyle(.secondary)
                ActionButton("Check if they have joined") { await model.refresh(); return true }
            }
            ActionButton(model.invite == nil ? "Create invite" : "Create a new invite") {
                await model.run { try await model.createInvite() }
            }
        }

        Section("Got an invite?") {
            TextField("Paste the link", text: $model.incomingInvite)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            ActionButton("Join") { await model.run { try await model.join(model.incomingInvite) } }
                .disabled(model.incomingInvite.isEmpty)
        }
    }

    private func qrCode(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let image = filter.outputImage,
            let result = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: result)
    }
}

/// Shown on both phones, until the one who sent the invite approves the other.
private struct WaitingSection: View {
    @Environment(AppModel.self) private var model
    let waiting: PairState.Waiting

    var body: some View {
        Section {
            if let code = model.pairingCode {
                Text(code).font(.largeTitle.monospacedDigit().bold())
                    .speechSpellsOutCharacters().frame(maxWidth: .infinity)
                if waiting == .yourApproval {
                    ActionButton("Same code, approve") { await model.run { try await model.approve() } }
                }
            } else {
                Text("The code cannot be made on this phone. Start again with a new invite.")
            }
            ActionButton(waiting == .yourApproval ? "Not my partner" : "Cancel", role: .destructive) {
                await model.run { try await model.unpair() }
            }
        } header: {
            Text(waiting == .yourApproval ? "Your invite was used" : "Waiting for your partner")
        } footer: {
            Text(waiting == .yourApproval
                ? """
                Ask your partner which code their phone shows. Approve only if it is the same. \
                Nothing is shared before that.
                """
                : "Tell your partner this code. They approve you on their phone.")
        }
        .task {
            // The other phone decides, so look now and then.
            while !AppDelegate.isDemo, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { await model.refresh() }
            }
        }
    }
}
