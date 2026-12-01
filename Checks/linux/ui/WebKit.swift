// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A stand-in for the part of WebKit the exercise viewer uses, for Checks/linux/exercise-ui-typecheck.sh.
// Signatures follow the iOS 17 SDK (the delegate's methods are optional there); nothing here runs.
import Foundation
import UIKit

public enum WKUserScriptInjectionTime: Sendable { case atDocumentStart, atDocumentEnd }
public final class WKUserScript {
    public init(source: String, injectionTime: WKUserScriptInjectionTime, forMainFrameOnly: Bool) {}
}
public final class WKUserContentController {
    public func addUserScript(_ userScript: WKUserScript) {}
    public func removeAllUserScripts() {}
    public func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
    public func removeScriptMessageHandler(forName name: String) {}
}
@MainActor open class WKScriptMessage: NSObject {
    open var body: Any { 0 }
    open var name: String { "" }
}
@MainActor public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}
public final class WKWebsiteDataStore { public static func nonPersistent() -> WKWebsiteDataStore { WKWebsiteDataStore() } }
public struct WKDataDetectorTypes: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue } }
public struct WKAudiovisualMediaTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let all = WKAudiovisualMediaTypes(rawValue: ~0)
}
public final class WKWebViewConfiguration {
    public init() {}
    public var websiteDataStore = WKWebsiteDataStore()
    public var dataDetectorTypes: WKDataDetectorTypes = []
    public var mediaTypesRequiringUserActionForPlayback: WKAudiovisualMediaTypes = []
    public var userContentController = WKUserContentController()
}
public final class WKNavigation {}
/// Linux's URLRequest is in FoundationNetworking: the stand-in carries its own.
public struct URLRequest { public var url: URL? }
public final class WKNavigationAction { public var request: URLRequest { URLRequest(url: nil) } }
public enum WKNavigationActionPolicy: Sendable { case cancel, allow, download }
@MainActor public protocol WKNavigationDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView)
}
@MainActor open class WKWebView: UIView {
    public init(frame: CGRect, configuration: WKWebViewConfiguration) { self.configuration = configuration; super.init(frame: frame) }
    public required init?(coder: NSCoder) { fatalError("not used") }
    public let configuration: WKWebViewConfiguration
    public weak var navigationDelegate: WKNavigationDelegate?
    public let scrollView = UIScrollView()
    public var allowsLinkPreview = true
    public var allowsBackForwardNavigationGestures = false
    @discardableResult public func loadFileURL(_ URL: URL, allowingReadAccessTo readAccessURL: URL) -> WKNavigation? { nil }
    public func evaluateJavaScript(_ javaScriptString: String, completionHandler: ((Any?, Error?) -> Void)? = nil) {}
    public func stopLoading() {}
}
