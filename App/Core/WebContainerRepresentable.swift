import SwiftUI
import UIKit
import WebKit

struct WebContainerRepresentable: UIViewRepresentable {
    final class HostView: UIView {
        var fallbackColorScheme: ColorScheme = .dark

        override func didMoveToWindow() {
            super.didMoveToWindow()
            syncSystemInterfaceStyle()
        }

        func syncSystemInterfaceStyle() {
            let targetStyle: UIUserInterfaceStyle
            if let screenStyle = window?.windowScene?.screen.traitCollection.userInterfaceStyle,
               screenStyle != .unspecified {
                targetStyle = screenStyle
            } else {
                targetStyle = fallbackColorScheme == .dark ? .dark : .light
            }
            if overrideUserInterfaceStyle != targetStyle {
                overrideUserInterfaceStyle = targetStyle
            }
        }
    }

    let webView: WKWebView?
    let backgroundColor: UIColor
    let systemColorScheme: ColorScheme

    init(
        webView: WKWebView?,
        backgroundColor: UIColor,
        systemColorScheme: ColorScheme = .dark
    ) {
        self.webView = webView
        self.backgroundColor = backgroundColor
        self.systemColorScheme = systemColorScheme
    }

    func makeUIView(context: Context) -> HostView {
        let hostView = HostView(frame: .zero)
        hostView.backgroundColor = backgroundColor
        hostView.clipsToBounds = true
        hostView.fallbackColorScheme = systemColorScheme
        hostView.syncSystemInterfaceStyle()
        attach(webView, to: hostView)
        return hostView
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        uiView.backgroundColor = backgroundColor
        uiView.fallbackColorScheme = systemColorScheme
        uiView.syncSystemInterfaceStyle()
        attach(webView, to: uiView)
    }

    private func attach(_ targetWebView: WKWebView?, to hostView: UIView) {
        let existingWebView = hostView.subviews.compactMap { $0 as? WKWebView }.first

        if existingWebView !== targetWebView {
            for subview in hostView.subviews where subview is WKWebView {
                subview.removeFromSuperview()
            }

            if let targetWebView {
                if targetWebView.superview !== hostView {
                    targetWebView.removeFromSuperview()
                }
                targetWebView.translatesAutoresizingMaskIntoConstraints = false
                targetWebView.scrollView.contentInsetAdjustmentBehavior = .automatic
                hostView.addSubview(targetWebView)

                NSLayoutConstraint.activate([
                    targetWebView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
                    targetWebView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
                    targetWebView.topAnchor.constraint(equalTo: hostView.topAnchor),
                    targetWebView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor)
                ])
            }
        }

        if let targetWebView {
            targetWebView.isOpaque = false
            targetWebView.backgroundColor = .clear
            targetWebView.scrollView.backgroundColor = .clear
            targetWebView.scrollView.contentInsetAdjustmentBehavior = .automatic
        }
    }
}
