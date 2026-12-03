import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Cache des jaquettes.
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024)
        TransferManager.shared.reconnect()
        return true
    }

    /// iPadOS réveille l'app quand des téléchargements en arrière-plan se terminent.
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == TransferManager.sessionIdentifier else {
            completionHandler()
            return
        }
        TransferManager.shared.backgroundCompletionHandler = completionHandler
        TransferManager.shared.reconnect()
    }
}

@main
struct LudothequeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var settings = AppSettings.shared
    @StateObject private var library = LibraryStore()
    @StateObject private var local = LocalStore.shared
    @StateObject private var transfers = TransferManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(local)
                .environmentObject(transfers)
        }
    }
}
