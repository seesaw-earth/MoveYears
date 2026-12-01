// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's own screen on a TV. With a TV connected by AirPlay Screen Mirroring (Control Center › Screen Mirroring)
// or a cable (USB-C or Lightning Digital AV adapter to HDMI: almost no delay), the screens that have something for
// the TV — the tests done on your own (Features/Unattended) and Follow Along (Features/Exercise) — give it its own
// landscape screen instead of a copy of the phone: big instructions, the 3D demonstration, the setup check, the count,
// the result, big buttons you point at from across the room. The phone keeps its own small screen (a remote).
// Adapted from Bopstep 2.7's TV mode (Features/TV/TVDisplay.swift).
//
// Only those screens. Everywhere else the TV shows a copy of the phone, as iOS does by itself: the camera's picture
// while recording a test, the exercise page's figure. (Until 2026-11-27 the app's root offered the TV screen too, so
// the TV showed a still "Tests on the TV" page in every part of the app and never the phone's picture.)
//
// Two code paths, one rule ("a screen of its own while a TV-aware screen is up, not on the phone, and the setting
// on"):
// - built with the iOS 27 SDK and running on iOS 27: each TV-aware screen registers a scene accessory
//   (`.tvAccessory(_:)`); the system connects the TV's scene while that screen is presented, and the topmost,
//   most recently presented registration wins. The app delegate has no role-specific logic then (Apple: "remove that
//   role-specific logic and register a scene accessory instead").
// - iOS 26 and earlier, or the iOS 26 SDK: the system offers every connected TV a scene
//   (`application(_:configurationForConnecting:options:)`, role windowExternalDisplayNonInteractive); TVSceneDelegate
//   puts a window on it only while TVDisplay.wanted, and takes it away otherwise — a scene without a window mirrors
//   the phone.
// `#if compiler(>=6.4)` picks the iOS 27 code where the SDK has it. Neither path has run with a TV yet
// (VALIDATION.md §2).

import SwiftUI
import UIKit

/// Which screen a view is on: the phone, or the TV.
enum DisplaySurface: Sendable {
    case phone, tv
}

private struct DisplaySurfaceKey: EnvironmentKey {
    static let defaultValue: DisplaySurface = .phone
}

extension EnvironmentValues {
    var displaySurface: DisplaySurface {
        get { self[DisplaySurfaceKey.self] }
        set { self[DisplaySurfaceKey.self] = newValue }
    }
}

/// What the TV shows before anything runs on it, by the screen that offers it.
enum TVReady: String, Sendable {
    /// The tests done on your own.
    case tests
    /// Follow Along.
    case exercise
}

/// Which code path gave the TV its screen (Debug builds show it in a corner of the TV; also a signpost).
enum TVPath: String, Sendable {
    /// iOS 27 SDK on iOS 27: a scene accessory registered by the TV-aware screen.
    case accessory
    /// iOS 26 and earlier (or the iOS 26 SDK): TVSceneDelegate's window on the scene the system offered.
    case scene
}

enum TVContent {
    case idle
    case session(UnattendedSession)
    case followAlong(FollowAlongSession)
    /// Follow Along filmed, chosen by hand (Features/RecordedExercise; experimental).
    case recorded(RecordedExerciseSession)

    func holds(_ object: AnyObject) -> Bool {
        switch self {
        case .idle: return false
        case .session(let s): return s === object
        case .followAlong(let s): return s === object
        case .recorded(let s): return s === object
        }
    }

    var name: String {
        switch self {
        case .idle: return "idle"
        case .session: return "tests"
        case .followAlong: return "follow-along"
        case .recorded: return "recorded-exercise"
        }
    }
}

/// A TV-aware screen on show.
struct TVOffer: Equatable, Sendable {
    let id: UUID
    let ready: TVReady
}

@MainActor
@Observable
final class TVDisplay {
    static let shared = TVDisplay()

    /// A TV is showing MoveWell's TV screen.
    private(set) var connected = false
    private(set) var content: TVContent = .idle
    private(set) var revision = 0
    /// Show the person like a mirror on the TV (their right hand on the right).
    var mirror = true
    /// The person chose the phone's own screen for now ("Use this phone's screen"): no TV screen of MoveWell's (the
    /// TV mirrors the phone) until "Show on the TV", or until the last TV-aware screen closes.
    private(set) var onPhone = false
    /// TV-aware screens on show, the latest last. Only while there is one does MoveWell give the TV its own screen.
    private(set) var offers: [TVOffer] = []
    /// The path that gave the TV its current screen, if one did.
    private(set) var path: TVPath?
    @ObservationIgnored private var screens = 0
    @ObservationIgnored private var scenes: [WeakTVScene] = []

    /// TV mode can be turned off in Settings (the TV then always mirrors the phone).
    nonisolated static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "tvMode") as? Bool ?? true
    }

    /// MoveWell should have a screen of its own on a connected TV now.
    var wanted: Bool { !offers.isEmpty && !onPhone && Self.isEnabled }

    /// What the TV shows while nothing runs on it: the latest TV-aware screen's.
    var ready: TVReady { offers.last?.ready ?? .tests }

    func show(_ content: TVContent) {
        self.content = content
        revision += 1
        sync()
    }

    func clear(_ owner: AnyObject) {
        guard content.holds(owner) else { return }
        content = .idle
        revision += 1
        sync()
    }

    // MARK: TV-aware screens (`.tvAccessory(_:)`)

    func offer(_ id: UUID, _ ready: TVReady) {
        offers.removeAll { $0.id == id }
        offers.append(TVOffer(id: id, ready: ready))
        refreshScenes()
    }

    func withdraw(_ id: UUID) {
        offers.removeAll { $0.id == id }
        // The choice of the phone's screen lasts as long as the screens it was made on.
        if offers.isEmpty { onPhone = false }
        refreshScenes()
    }

    /// "Use this phone's screen": the TV goes back to a copy of the phone.
    func usePhone() {
        guard !onPhone else { return }
        onPhone = true
        refreshScenes()
    }

    /// "Show on the TV".
    func useTV() {
        guard onPhone else { return }
        onPhone = false
        refreshScenes()
    }

    // MARK: the screens on the TV

    func screenAppeared(_ path: TVPath) {
        screens += 1
        self.path = path
        if !connected { connected = true }
        Perf.event("TV screen appeared")
        sync()
    }

    func screenDisappeared() {
        screens = max(0, screens - 1)
        // When the system swaps one TV screen for another, the new one may appear just after the old one goes.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard self.screens == 0, self.connected else { return }
            self.connected = false
            self.path = nil
            Perf.event("TV screen gone")
            self.sync()
        }
    }

    /// The iOS 26 path: scenes the system offered, told when `wanted` may have changed.
    func attach(_ scene: TVSceneDelegate) {
        scenes.removeAll { $0.scene == nil || $0.scene === scene }
        scenes.append(WeakTVScene(scene: scene))
    }

    func detach(_ scene: TVSceneDelegate) {
        scenes.removeAll { $0.scene == nil || $0.scene === scene }
    }

    private func refreshScenes() {
        scenes.removeAll { $0.scene == nil }
        scenes.forEach { $0.scene?.refresh() }
    }

    /// The big buttons and the pointing cursor are on the TV while it shows a session: that is where the person looks.
    private func sync() {
        if case .session(let s) = content { s.remote.surface = connected ? .tv : .phone }
    }
}

private struct WeakTVScene {
    weak var scene: TVSceneDelegate?
}

// MARK: - Giving the TV its screen

extension View {
    /// This screen has a screen for the TV: while it is on show (and a TV is connected, the setting is on, and the
    /// person has not chosen the phone's screen), MoveWell gives the TV its own screen. Only on the TV-aware screens —
    /// the unattended mode and Follow Along — never on the app's root: everywhere else the TV mirrors the phone.
    func tvAccessory(_ ready: TVReady) -> some View {
        modifier(TVAccessoryModifier(ready: ready))
    }
}

private struct TVAccessoryModifier: ViewModifier {
    let ready: TVReady
    @AppStorage("tvMode") private var tvMode = true
    @State private var tv = TVDisplay.shared
    @State private var id = UUID()

    func body(content: Content) -> some View {
        offered(content)
            .onAppear { tv.offer(id, ready) }
            .onDisappear { tv.withdraw(id) }
    }

    @ViewBuilder
    private func offered(_ content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            content.sceneAccessory {
                // On while the setting is on and the person has not chosen the phone's screen.
                ExternalNonInteractiveAccessory(isEnabled: Binding(get: { tvMode && !tv.onPhone },
                                                                   set: { on in if !tv.onPhone { tvMode = on } })) {
                    TVRootView(ready: ready, path: .accessory)
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// The app delegate: scene configurations (and, on iOS 26 and earlier, MoveWell's TV screen).
final class MoveWellAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive, Self.offersTVScenes {
            // Taken for every TV: TVSceneDelegate shows MoveWell's screen only while a TV-aware screen is up and
            // leaves the scene without a window — a copy of the phone — otherwise.
            let config = UISceneConfiguration(name: "MoveWell TV", sessionRole: connectingSceneSession.role)
            config.delegateClass = TVSceneDelegate.self
            return config
        }
        // A new configuration with no delegate class: SwiftUI puts in its own scene delegate. Never the session's
        // own configuration — it already names SwiftUI's delegate, which SwiftUI then wraps as if it were ours and
        // forwards `responds(to:)` to itself without end: a stack overflow before the first frame (black screen).
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }

    /// The iOS 26 path. Built with the iOS 27 SDK and running on iOS 27, TV scenes come from the scene accessories
    /// alone, and the delegate keeps no role-specific logic.
    static var offersTVScenes: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return false }
        #endif
        return true
    }
}

/// The iOS 26 path's TV scene: a window with MoveWell's TV screen while TVDisplay.wanted, none otherwise.
@MainActor
final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var windowScene: UIWindowScene?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        self.windowScene = windowScene
        Perf.event("TV scene offered (iOS 26 path)")
        TVDisplay.shared.attach(self)
        refresh()
    }

    /// Put up or take away the window as TVDisplay.wanted says.
    func refresh() {
        let want = TVDisplay.shared.wanted
        if want, window == nil, let windowScene {
            let window = UIWindow(windowScene: windowScene)
            let host = UIHostingController(rootView: TVRootView(ready: nil, path: .scene))
            host.view.backgroundColor = .black
            window.rootViewController = host
            window.isHidden = false
            self.window = window
        } else if !want, window != nil {
            removeWindow()
        }
    }

    /// Without a window the scene shows a copy of the phone again.
    private func removeWindow() {
        window?.isHidden = true
        window?.rootViewController = nil
        window?.windowScene = nil
        window = nil
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        removeWindow()
        TVDisplay.shared.detach(self)
        windowScene = nil
    }
}

struct TVRootView: View {
    /// The offering screen's (the accessory path); nil: the latest TV-aware screen's (the iOS 26 path).
    var ready: TVReady?
    var path: TVPath
    @State private var tv = TVDisplay.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                switch tv.content {
                case .idle: TVIdleView(ready: ready ?? tv.ready)
                case .session(let s): UnattendedStage(session: s)
                case .followAlong(let s): TVFollowAlongView(session: s)
                case .recorded(let s): TVRecordedExerciseView(session: s)
                }
            }
            .id(tv.revision)
            .transition(.opacity)
            #if DEBUG
            // Which path, what content: the first thing to read when the TV shows something unexpected.
            Text(verbatim: "TV \(path.rawValue) · \(tv.content.name) · r\(tv.revision)")
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .allowsHitTesting(false)
            #endif
        }
        .animation(.smooth(duration: 0.4), value: tv.revision)
        .onAppear { tv.screenAppeared(path) }
        .onDisappear { tv.screenDisappeared() }
        .environment(\.displaySurface, .tv)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.xxxLarge)
        .foregroundStyle(.white)
    }
}

/// Before anything runs on the TV: what it will do. Nothing personal: a TV is seen by everyone in the room.
struct TVIdleView: View {
    var ready: TVReady = .tests

    var body: some View {
        HStack(spacing: 60) {
            VStack(alignment: .leading, spacing: 18) {
                // The name, in the pigment of what the TV is ready for: indigo for the tests, vermilion for Follow Along.
                Text(verbatim: Brand.fullName)
                    .font(.system(size: 76, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(ready == .tests ? Color.uxChecks : Color.uxExercise)
                Text(ready == .tests ? tr("Tests on the TV") : tr("Follow Along on the TV"))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                Text(ready == .tests
                     ? tr("Start a session on the phone. The instructions, the demonstrations and big buttons will appear here, so you can do the tests from where you stand.")
                     : tr("Choose the pace and the spoken cues on the phone and start. The figure and the instructions will appear here; the phone becomes the remote."))
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 820, alignment: .leading)
            VStack(alignment: .leading, spacing: 22) {
                if ready == .tests {
                    Label(tr("The phone on a stand, the TV behind it"), systemImage: "iphone.gen3")
                    Label(tr("A chair against the wall and a counter within reach"), systemImage: "chair")
                    Label(tr("Light in front of you, not behind you"), systemImage: "sun.max.fill")
                } else {
                    Label(tr("A stable chair, or something sturdy to hold"), systemImage: "chair")
                    Label(tr("Room to move your arms"), systemImage: "figure.arms.open")
                    Label(tr("The phone within reach: it is the remote"), systemImage: "iphone.gen3")
                }
            }
            .font(.system(size: 28, weight: .semibold))
        }
        .padding(60)
    }
}
