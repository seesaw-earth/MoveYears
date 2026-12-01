// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise viewer: OpenMotionLibrary's page (Library/exercise-library.html) in one web view, offline. The page
// draws the cartoon figure with its depth buffer, plays, slows and scrubs the movement, turns and zooms by touch,
// closes in on the head, neck or shoulders by itself, and draws the motion guides, the start position, the joint
// markers and the measurements. The app gives it, before it runs, the motion data (motions.json, the only copy, as
// window.__MW_LIBRARY__) and the settings (window.__MW_CONFIG__: exercise, language, appearance, text size, Low
// Power Mode), and later changes through window.__mw.configure.
//
// Memory and battery: one web view for the whole app, made the first time an exercise is opened (never at launch,
// never for someone who does not use the library) and moved into whichever screen shows an exercise. While no
// exercise is on screen — another tab, the list, the app in the background — the page draws nothing
// (__mw.setActive(false)); when the screen is lost for good or iOS asks for memory, the web view is let go and is
// made again on the next visit. The page itself draws only while something moves. No pose model is loaded here.
// The page allows no network loads (its Content-Security-Policy), the web view stores nothing and opens nothing
// but the page.
//
// Two modes (ExerciseViewerConfig.mode). Explore: the page's own card, tabs and controls. Follow Along: the page is
// only the figure, and the session (FollowAlongSession) plays it on its own clock: the screen hands the slot a
// FollowAlongFigure — the exercise, playing or still, the rate, and where in the demonstration at which moment — and
// the page is told (window.__mw.playback) whenever that changes, i.e. at each transition and at the start of every
// demonstration, and again after a reload. A Follow Along screen covers the exercise's own screen; when it closes,
// the web view goes back to the screen underneath.
//
// Readiness (UX roadmap 2.5): a finished page load is not a drawn figure. Each time a screen asks for another exercise
// (or the page is loaded again), the request gets a new number and the page is asked to say, after its next drawn
// frame, which exercise it drew (window.__mw.ack → the "mwReady" message). Until the answer for the current number
// comes, ExerciseFigure covers the view with a plain placeholder — the exercise's name and "Preparing the figure…",
// never a picture that could pass for the person or for live data — so the previous exercise is never shown under the
// new one's name. A late answer to an earlier number is ignored. If the page cannot be loaded, the placeholder says so
// and offers Try again; Follow Along pauses (FollowAlongFigureView). Still one web view: nothing is preloaded.

import SwiftUI
import UIKit
import WebKit

/// What the page is told (window.__MW_CONFIG__, then __mw.configure).
struct ExerciseViewerConfig: Equatable, Encodable {
    var exercise: String
    var lang: String
    var theme: String
    var ts: Double
    var lowPower = false
    /// "explore" (the page's own controls) or "follow" (Follow Along: the app plays the figure).
    var mode = "explore"

    var json: String {
        guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}

@MainActor
final class ExerciseViewer: NSObject, WKNavigationDelegate, ObservableObject {
    static let shared = ExerciseViewer()

    /// The exercise the page confirmed it drew for the latest request (nil: none yet, or the page went away).
    @Published private(set) var drawn: String?
    /// The page could not be loaded: the figure cannot be shown until Try again.
    @Published private(set) var unavailable = false

    static var pageURL: URL? { Bundle.main.url(forResource: "exercise-library", withExtension: "html") }

    private var web: WKWebView?
    /// The screen showing an exercise now (nil: none on screen).
    private weak var slot: ExerciseViewerSlot?
    /// Every screen with an exercise that came on screen, the latest last (a Follow Along screen over the
    /// exercise's own): when the top one goes, the web view goes back to the one below if it is still on screen.
    private var stack: [WeakSlot] = []
    private var config: ExerciseViewerConfig?
    private var applied: ExerciseViewerConfig?
    /// Follow Along: where the figure should be, and what the page was last told.
    private var playback: FollowAlongFigure?
    private var appliedPlayback: FollowAlongFigure?
    /// Performance signpost from loading the page to its first finished load (Services/Perf.swift).
    private var loading: Perf.Interval?
    private var loaded = false
    private var appActive = true
    private var observers: [NSObjectProtocol] = []
    /// The latest request's number, the exercise it asked for, and its signpost (ended by the page's answer).
    private var generation: UInt64 = 0
    private var requested: String?
    private var request: Perf.Interval?
    private lazy var readyHandler = ExerciseViewerReadyHandler(viewer: self)

    private override init() {
        super.init()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ExerciseViewer.shared.appActive = true; ExerciseViewer.shared.pushActive() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ExerciseViewer.shared.appActive = false; ExerciseViewer.shared.pushActive() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ExerciseViewer.shared.releaseIfUnused() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ExerciseViewer.shared.releaseIfUnused() }
        })
        observers.append(nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ExerciseViewer.shared.apply() }
        })
    }

    // MARK: screens

    /// A screen showing an exercise came on screen: the web view moves into it.
    func attach(_ slot: ExerciseViewerSlot) {
        stack.removeAll { $0.slot == nil || $0.slot === slot }
        stack.append(WeakSlot(slot: slot))
        self.slot = slot
        config = slot.config ?? config
        playback = slot.playback
        guard let web = webView() else { return }
        if web.superview !== slot {
            web.removeFromSuperview()
            web.frame = slot.bounds
            web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            slot.addSubview(web)
        }
        apply()
        pushActive()
        relayout(slot)
    }

    /// The screen's size changed — the web view moved between the TV and the phone, the phone turned, split view: the
    /// web view takes the slot's whole bounds and the page measures its canvas again on its next frame. Without it the
    /// page could keep drawing at the TV's shape and the phone would show the figure stretched.
    func relayout(_ slot: ExerciseViewerSlot) {
        guard slot === self.slot, let web, web.superview === slot else { return }
        if web.frame != slot.bounds { web.frame = slot.bounds }
        web.evaluateJavaScript("window.__mw && window.__mw.relayout && window.__mw.relayout();", completionHandler: nil)
    }

    /// The screen's exercise or settings changed (another exercise on iPad, the language, dark mode, text size).
    func update(_ slot: ExerciseViewerSlot) {
        guard slot === self.slot else { return }
        config = slot.config ?? config
        playback = slot.playback
        apply()
    }

    /// The screen went off screen (or away): stop drawing. The web view stays inside it until another screen needs it.
    func detach(_ slot: ExerciseViewerSlot) {
        stack.removeAll { $0.slot == nil || $0.slot === slot }
        guard slot === self.slot else { return }
        self.slot = nil
        playback = nil
        if let below = stack.last(where: { $0.slot?.window != nil })?.slot {
            attach(below)
            return
        }
        pushActive()
    }

    // MARK: the web view

    private func webView() -> WKWebView? {
        if let web { return web }
        guard let page = Self.pageURL, let scripts = startScripts() else { return nil }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.dataDetectorTypes = []
        c.mediaTypesRequiringUserActionForPlayback = .all
        scripts.forEach { c.userContentController.addUserScript($0) }
        // The page's one message: "this exercise is drawn" (no data, nothing loaded).
        c.userContentController.add(readyHandler, name: ExerciseViewerReadyHandler.name)
        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = self
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false          // the page fits the screen; its card scrolls by itself
        w.scrollView.bounces = false
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.allowsLinkPreview = false
        w.allowsBackForwardNavigationGestures = false
        loaded = false
        applied = nil
        appliedPlayback = nil
        // Read access to the page alone: it loads nothing else.
        loading = Perf.begin("Exercise page load")
        w.loadFileURL(page, allowingReadAccessTo: page)
        web = w
        return w
    }

    /// The motion data and the settings, set before the page's own script runs.
    private func startScripts() -> [WKUserScript]? {
        guard let url = ExerciseLibrary.dataURL, let data = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var c = config ?? ExerciseViewerConfig(exercise: "", lang: TestGuide.language, theme: "light", ts: 1)
        c.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        // JSON is a JavaScript expression: the file goes in as it is, so the list and the page read the same bytes.
        return [WKUserScript(source: "window.__MW_LIBRARY__ = \(data);", injectionTime: .atDocumentStart, forMainFrameOnly: true),
                WKUserScript(source: "window.__MW_CONFIG__ = \(c.json);", injectionTime: .atDocumentStart, forMainFrameOnly: true)]
    }

    /// Sends the settings, and in Follow Along the figure's playback, that changed since the page last heard them
    /// (in one script, settings first: a new exercise is shown before it is played).
    private func apply() {
        guard loaded, let web, var c = config else { return }
        c.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var script = ""
        if c != applied {
            applied = c
            script += "window.__mw.configure(\(c.json));"
        }
        let figure = c.mode == "follow" ? playback : nil
        if let figure, figure != appliedPlayback {
            appliedPlayback = figure
            script += "window.__mw.playback(\(Self.json(figure)));"
        } else if figure == nil {
            appliedPlayback = nil
        }
        // Another exercise asked for: a new request number, and the page answers after its next drawn frame.
        let target = figure?.exerciseID ?? c.exercise
        if !target.isEmpty, target != requested {
            generation &+= 1
            requested = target
            request?.cancelled()
            request = Perf.begin("UX renderer request")
            script += "window.__mw.ack && window.__mw.ack(\(generation));"
        }
        guard !script.isEmpty else { return }
        web.evaluateJavaScript("if (window.__mw) { \(script) }", completionHandler: nil)
    }

    /// The figure where it is now on the session's clock (ProcessInfo's system uptime).
    private static func json(_ f: FollowAlongFigure) -> String {
        struct Command: Encodable { let exercise: String; let t: Double; let rate: Double; let playing: Bool }
        let now = ProcessInfo.processInfo.systemUptime
        let c = Command(exercise: f.exerciseID, t: (f.position(at: now) * 1000).rounded() / 1000, rate: f.rate, playing: f.playing)
        guard let data = try? JSONEncoder().encode(c), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// Draw only while an exercise is on screen and the app is in front.
    private func pushActive() {
        guard loaded, let web else { return }
        let on = slot != nil && appActive
        web.evaluateJavaScript("window.__mw && window.__mw.setActive(\(on));", completionHandler: nil)
    }

    /// Off screen and in the background, or iOS is short of memory: let the page's process go.
    private func releaseIfUnused() {
        guard slot == nil, let web else { return }
        web.stopLoading()
        web.navigationDelegate = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName: ExerciseViewerReadyHandler.name)
        web.removeFromSuperview()
        self.web = nil
        loaded = false
        applied = nil
        appliedPlayback = nil
        forgetRequest { $0.cancelled() }
    }

    /// No request is pending any more (the page went away or loads again): the next apply asks afresh.
    private func forgetRequest(_ end: (Perf.Interval) -> Void) {
        if let request { end(request) }
        request = nil
        requested = nil
        drawn = nil
    }

    /// The page's answer: the exercise it drew for request `gen`. An answer to an earlier request is ignored.
    fileprivate func ready(_ body: Any) {
        guard let d = body as? [String: Any], let gen = (d["gen"] as? NSNumber)?.uint64Value, gen == generation,
              let exercise = d["exercise"] as? String, exercise == requested else { return }
        drawn = exercise
        request?.end()
        request = nil
        Perf.event("UX renderer ready")
    }

    /// Try again after the page could not be loaded: a fresh web view on the screen showing an exercise.
    func retry() {
        unavailable = false
        guard let slot else { return }
        if let web {
            web.stopLoading()
            web.navigationDelegate = nil
            web.configuration.userContentController.removeScriptMessageHandler(forName: ExerciseViewerReadyHandler.name)
            web.removeFromSuperview()
            self.web = nil
        }
        loaded = false
        applied = nil
        appliedPlayback = nil
        forgetRequest { $0.cancelled() }
        attach(slot)
    }

    // MARK: WKNavigationDelegate

    /// Only the page itself loads; anything else is refused, never handed to Safari.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let page = Self.pageURL, let target = navigationAction.request.url else { return .cancel }
        return target.isFileURL && target.standardizedFileURL.path == page.standardizedFileURL.path ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web else { return }
        loaded = true
        unavailable = false
        loading?.end()
        loading = nil
        applied = nil
        appliedPlayback = nil
        forgetRequest { $0.cancelled() }
        apply()
        pushActive()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        pageFailed()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        pageFailed()
    }

    private func pageFailed() {
        loaded = false
        loading?.failed()
        loading = nil
        forgetRequest { $0.failed() }
        unavailable = true
    }

    /// iOS ended the page's process to free memory: load it again if it is on screen, else let it go.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web else { return }
        loaded = false
        applied = nil
        appliedPlayback = nil
        // The figure on screen is gone until the page is back and has drawn again.
        forgetRequest { $0.failed() }
        guard slot != nil, let page = Self.pageURL, let scripts = startScripts() else { releaseIfUnused(); return }
        webView.configuration.userContentController.removeAllUserScripts()
        scripts.forEach { webView.configuration.userContentController.addUserScript($0) }
        webView.loadFileURL(page, allowingReadAccessTo: page)
    }
}

private struct WeakSlot {
    weak var slot: ExerciseViewerSlot?
}

/// Receives the page's "drawn" message; holds the viewer weakly (the content controller keeps its handlers).
@MainActor final class ExerciseViewerReadyHandler: NSObject, WKScriptMessageHandler {
    static let name = "mwReady"
    private weak var viewer: ExerciseViewer?

    init(viewer: ExerciseViewer) { self.viewer = viewer }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        viewer?.ready(message.body)
    }
}

/// Where the shared web view sits while a screen shows an exercise.
final class ExerciseViewerSlot: UIView {
    var config: ExerciseViewerConfig?
    /// Follow Along: where the figure should be (nil in explore).
    var playback: FollowAlongFigure?
    private var laidOutSize: CGSize = .zero

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { ExerciseViewer.shared.attach(self) } else { ExerciseViewer.shared.detach(self) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize, bounds.width > 0, bounds.height > 0 else { return }
        laidOutSize = bounds.size
        ExerciseViewer.shared.relayout(self)
    }
}

/// The viewer in SwiftUI. Off screen (another tab, back to the list, a full-screen cover) it stops drawing.
struct ExerciseViewerView: UIViewRepresentable {
    let config: ExerciseViewerConfig
    /// Follow Along: where the figure should be.
    var playback: FollowAlongFigure? = nil

    func makeUIView(context: Context) -> ExerciseViewerSlot {
        let slot = ExerciseViewerSlot()
        slot.backgroundColor = .clear
        slot.config = config
        slot.playback = playback
        return slot
    }

    func updateUIView(_ slot: ExerciseViewerSlot, context: Context) {
        slot.config = config
        slot.playback = playback
        ExerciseViewer.shared.update(slot)
    }

    static func dismantleUIView(_ slot: ExerciseViewerSlot, coordinator: ()) {
        ExerciseViewer.shared.detach(slot)
    }
}

/// The figure with its placeholder (see "Readiness" above): the shared web view, covered until the page confirms it
/// drew the exercise asked for, or with Try again if the page could not be loaded. The placeholder stays within the
/// figure's own bounds and says what it is.
struct ExerciseFigure: View {
    let config: ExerciseViewerConfig
    var playback: FollowAlongFigure? = nil
    /// The exercise's name, for the placeholder and VoiceOver.
    var name: String = ""
    @ObservedObject private var viewer = ExerciseViewer.shared

    var body: some View {
        let wanted = playback?.exerciseID ?? config.exercise
        ExerciseViewerView(config: config, playback: playback)
            .overlay {
                if viewer.unavailable {
                    placeholder(text: tr("The figure could not be shown."), retry: true)
                } else if !wanted.isEmpty, viewer.drawn != wanted {
                    placeholder(text: tr("Preparing the figure…"), retry: false)
                }
            }
    }

    private func placeholder(text: String, retry: Bool) -> some View {
        ZStack {
            Color.mgPaper
            VStack(spacing: UXSpace.m) {
                Image(systemName: retry ? "exclamationmark.triangle" : "figure.mind.and.body")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.uxExercise)
                    .accessibilityHidden(true)
                if !name.isEmpty {
                    Text(name).font(.headline).foregroundStyle(Color.uxText).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(text).font(.subheadline).foregroundStyle(Color.uxSupportingText).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if retry {
                    Button { viewer.retry() } label: {
                        Text(tr("Try again")).font(.headline).frame(minWidth: 120, minHeight: 44)
                    }
                    .buttonStyle(.uxFilled)
                }
            }
            .padding(UXSpace.l)
        }
        .accessibilityElement(children: retry ? .contain : .combine)
    }
}
