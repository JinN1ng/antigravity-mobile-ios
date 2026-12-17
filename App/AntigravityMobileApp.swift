import SwiftUI
import UIKit

@main
struct AntigravityMobileApp: App {
    @StateObject private var accountStore: AccountStore
    @StateObject private var webManager: WebContainerManager
    @StateObject private var networkMonitor: NetworkMonitor

    @State private var didBootstrap = false
    @State private var incomingLinkError: String?

    @MainActor
    init() {
        let store = AccountStore()
        let manager = WebContainerManager(accountStore: store)
        let monitor = NetworkMonitor()
        _accountStore = StateObject(wrappedValue: store)
        _webManager = StateObject(wrappedValue: manager)
        _networkMonitor = StateObject(wrappedValue: monitor)
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView(
                accountStore: accountStore,
                webManager: webManager,
                networkMonitor: networkMonitor,
                incomingLinkError: $incomingLinkError
            )
            .task {
                guard !didBootstrap else { return }
                didBootstrap = true
                WebContainerManager.cleanupTemporaryDownloads()
                networkMonitor.start()
                webManager.activateProfile(accountStore.activeProfile)
                await webManager.retryPendingDataStoreDeletions()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.didReceiveMemoryWarningNotification
                )
            ) { _ in
                webManager.handleMemoryWarning()
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.scheme?.lowercased() == RemoteEndpoint.customURLScheme {
            if case .failure(let error) = webManager.handleIncomingCustomURL(url) {
                incomingLinkError = error.localizedDescription
            }
            return
        }

        switch RemoteURLValidator.validateHandoffURL(url.absoluteString) {
        case .success(let validatedURL):
            webManager.load(url: validatedURL)
        case .failure(let error):
            incomingLinkError = error.localizedDescription
        }
    }
}

private struct RootContainerView: View {
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    @ObservedObject var networkMonitor: NetworkMonitor
    @Binding var incomingLinkError: String?

    @Environment(\.colorScheme) private var systemColorScheme

    var body: some View {
        MainBrowserView(
            accountStore: accountStore,
            webManager: webManager,
            networkMonitor: networkMonitor,
            incomingLinkError: $incomingLinkError,
            systemColorScheme: systemColorScheme
        )
    }
}
