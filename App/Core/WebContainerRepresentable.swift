import SwiftUI
import UIKit
import WebKit

struct WebContainerRepresentable: UIViewRepresentable {
    let webView: WKWebView?
    let backgroundColor: UIColor

    init(webView: WKWebView?, backgroundColor: UIColor) {
        self.webView = webView
        self.backgroundColor = backgroundColor
    }

    func makeUIView(context: Context) -> UIView {
        let hostView = UIView(frame: .zero)
        hostView.backgroundColor = backgroundColor
        hostView.clipsToBounds = true
        attach(webView, to: hostView)
        return hostView
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        uiView.backgroundColor = backgroundColor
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
            targetWebView.underPageBackgroundColor = backgroundColor
            targetWebView.scrollView.contentInsetAdjustmentBehavior = .automatic
        }
    }
}
