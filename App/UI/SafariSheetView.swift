import SafariServices
import SwiftUI
import UIKit

struct SafariSheetView: UIViewControllerRepresentable {
    let request: SafariPresentationRequest
    let barTintColor: UIColor
    let controlTintColor: UIColor
    let onFinish: () -> Void

    init(
        request: SafariPresentationRequest,
        barTintColor: UIColor,
        controlTintColor: UIColor,
        onFinish: @escaping () -> Void
    ) {
        self.request = request
        self.barTintColor = barTintColor
        self.controlTintColor = controlTintColor
        self.onFinish = onFinish
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    private var validatedSafariURL: URL {
        let scheme = request.url.scheme?.lowercased()
        if scheme == "http" || scheme == "https" {
            return request.url
        }
        return RemoteEndpoint.dashboardURL
    }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = request.entersReaderIfAvailable
        configuration.barCollapsingEnabled = true

        let controller = SFSafariViewController(url: validatedSafariURL, configuration: configuration)
        controller.preferredBarTintColor = barTintColor
        controller.preferredControlTintColor = controlTintColor
        controller.dismissButtonStyle = .done
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {
        uiViewController.preferredBarTintColor = barTintColor
        uiViewController.preferredControlTintColor = controlTintColor
        context.coordinator.onFinish = onFinish
    }

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        var onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            onFinish()
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let fileURL: URL
    let onComplete: () -> Void

    init(fileURL: URL, onComplete: @escaping () -> Void) {
        self.fileURL = fileURL
        self.onComplete = onComplete
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
