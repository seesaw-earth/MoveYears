// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The visual guide to a test: a faceless 3D figure acts it out in a room (Movement), shows where the chair, the
// tape and the phone go and what the phone will see (Setup), and puts the right way beside a common mistake (Key
// points). The page is Guide/test-guide.html, bundled with the app and shown in a web view: offline (its own
// Content-Security-Policy allows no loads), nothing stored, no link followed. It follows the app's language,
// appearance and text size, and opens on the test and tab asked for. Its wording follows CheckCatalog: change both
// together. The same file opens in a browser on its own, with a test picker (Research/test-guide-prototype).

import SwiftUI
import WebKit

/// The guide page's three tabs.
enum GuideTab: String, Identifiable {
    case move, setup, points
    var id: String { rawValue }
}

enum TestGuide {
    static var pageURL: URL? { Bundle.main.url(forResource: "test-guide", withExtension: "html") }

    /// Every test filmed on video has a guide; questionnaires and measurements do not.
    static func has(_ kind: CheckKind) -> Bool { kind.isTest }

    /// The page's language code for the app's language.
    static var language: String {
        switch L10n.language {
        case .chinese: return "zh"
        case .spanish: return "es"
        default: return "en"
        }
    }

    /// The text size as a factor of the default (body text 17 pt); the page caps it so the figure keeps its room.
    static func textScale(_ size: DynamicTypeSize) -> Double {
        switch size {
        case .xSmall: return 14.0 / 17
        case .small: return 15.0 / 17
        case .medium: return 16.0 / 17
        case .large: return 1
        case .xLarge: return 19.0 / 17
        case .xxLarge: return 21.0 / 17
        case .xxxLarge: return 23.0 / 17
        default: return 28.0 / 17                      // the accessibility sizes
        }
    }
}

/// What the page is told before it runs (window.__MW_CONFIG__) and again when a setting changes.
struct GuideConfig: Equatable, Encodable {
    let test: String
    let tab: String
    let lang: String
    let theme: String
    let ts: Double

    var json: String {
        guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}

struct TestGuideView: View {
    let kind: CheckKind
    var tab: GuideTab = .move
    /// Shown as a sheet in the middle of a test: a Done button closes it.
    var showsDone = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let url = TestGuide.pageURL {
                GuideWebView(url: url, config: GuideConfig(test: kind.rawValue, tab: tab.rawValue, lang: TestGuide.language,
                                                           theme: colorScheme == .dark ? "dark" : "light",
                                                           ts: TestGuide.textScale(typeSize)))
            } else {
                ContentUnavailableView(tr("The guide could not be opened."), systemImage: "exclamationmark.triangle")
            }
        }
        .background(Color.mgPaper)
        .navigationTitle(CheckCatalog.info(kind).title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
            }
        }
    }
}

/// The bundled guide page in a web view that never leaves it.
struct GuideWebView: UIViewRepresentable {
    let url: URL
    let config: GuideConfig

    func makeCoordinator() -> Coordinator { Coordinator(page: url) }

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.dataDetectorTypes = []
        c.userContentController.addUserScript(WKUserScript(source: "window.__MW_CONFIG__ = \(config.json);",
                                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: c)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false          // the page fits the screen; its text panel scrolls by itself
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        context.coordinator.applied = config
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        // Language, appearance or text size changed while the guide is open: the page redraws in place.
        guard config != context.coordinator.applied else { return }
        context.coordinator.applied = config
        web.evaluateJavaScript("window.__mw && window.__mw.configure(\(config.json));", completionHandler: nil)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        let page: URL
        var applied: GuideConfig?
        init(page: URL) { self.page = page }

        /// Only the guide page itself loads; anything else is refused, never handed to Safari.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            let target = navigationAction.request.url
            let isPage = target?.isFileURL == true && target?.standardizedFileURL.path == page.standardizedFileURL.path
            return isPage ? .allow : .cancel
        }

        /// iOS may end the page's process to free memory while the guide is in the background: load it again.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
    }
}
