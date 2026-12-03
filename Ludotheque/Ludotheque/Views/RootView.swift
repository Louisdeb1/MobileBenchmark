import SwiftUI

struct RootView: View {
    private enum RootTab: Hashable {
        case library
        case device
        case transfers
        case server
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var local: LocalStore
    @EnvironmentObject private var transfers: TransferManager
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: RootTab = .library

    var body: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Bibliothèque", systemImage: "square.grid.2x2.fill") }
                .tag(RootTab.library)
            LocalView()
                .tabItem { Label("Sur l'iPad", systemImage: "ipad") }
                .tag(RootTab.device)
            TransfersView()
                .tabItem { Label("Transferts", systemImage: "arrow.up.arrow.down.circle.fill") }
                .badge(transfers.activeCount)
                .tag(RootTab.transfers)
            SettingsView()
                .tabItem { Label("Serveur", systemImage: "server.rack") }
                .tag(RootTab.server)
        }
        .task {
            transfers.reconnect()
            local.refresh()
            if settings.isConfigured {
                await library.refresh(using: settings.client)
            } else {
                tab = .server
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                local.refresh()
            }
        }
    }
}
