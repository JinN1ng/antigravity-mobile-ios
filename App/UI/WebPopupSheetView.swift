import SwiftUI
import UIKit
import WebKit

struct WebPopupSheetView: View {
    @ObservedObject var webManager: WebContainerManager
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(
            for: systemColorScheme,
            webThemeColor: webManager.snapshot.themeColor
        )
    }

    private var canvasUIColor: UIColor {
        if let webTheme = webManager.snapshot.themeColor {
            return UIColor(webTheme.swiftUIColor)
        }
        return UIColor(palette.canvasBackground)
    }

    private var popupTitle: String {
        if let host = webManager.popupWebView?.url?.host, !host.isEmpty {
            return host
        }
        return "授权窗口"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvasBackground
                    .ignoresSafeArea()

                if let popupWebView = webManager.popupWebView {
                    WebContainerRepresentable(
                        webView: popupWebView,
                        backgroundColor: canvasUIColor,
                        systemColorScheme: systemColorScheme
                    )
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(palette.accent)
                        Text("正在关闭弹窗...")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
            .navigationTitle(popupTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image(systemName: "lock.shield")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        webManager.dismissPopup()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .onDisappear {
            if webManager.popupWebView != nil {
                webManager.dismissPopup()
            }
        }
    }
}
