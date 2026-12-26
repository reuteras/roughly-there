import RoughlyThereCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = Self.firstTab
    @State private var invitedWhilePaired = false

    /// "home", or the tab of the screen that a screenshot asks for.
    private static var firstTab: String {
        switch AppDelegate.demo {
        case "place", "route": "sharing"
        case "history": "settings"
        case "private", nil: "home"
        case .some(let screen): screen
        }
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.state.ending != nil {
                EndingView()
            } else if model.needsSetup {
                SetupView()
            } else if model.isPaired {
                TabView(selection: $tab) {
                    HomeView().tabItem { Label("Now", systemImage: "location") }.tag("home")
                    SharingView().tabItem { Label("I share", systemImage: "hand.raised") }.tag("sharing")
                    SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag("settings")
                }
            } else {
                PairingView()
            }
        }
        .onOpenURL { url in
            if model.isPaired { invitedWhilePaired = true } else { model.incomingInvite = url.absoluteString }
        }
        .alert("You are already paired", isPresented: $invitedWhilePaired) {
            Button("OK") {}
        } message: {
            Text("To use a new invite, first stop sharing with \(model.partnerName) under Settings.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("Welcome back", isPresented: $model.isReinstalled) {
            Button("OK") {}
        } message: {
            Text("""
                Your sharing settings were removed with the app. Nothing is shared until you choose again under I share.
                """)
        }
    }
}
