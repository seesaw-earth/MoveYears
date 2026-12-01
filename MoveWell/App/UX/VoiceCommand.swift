// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Opening a part of the app by voice (2026-11-29): what a person can ask Siri for, where it lands and when it is
// refused. Foundation and Combine only — this file knows nothing of Siri, and its rules are checked on Linux
// (Checks/linux/voice_checks.swift). The App Intents, their phrases in three languages and what the app is doing at
// the moment (VoiceContext.current) are in App/Voice/AppShortcuts.swift.
//
// The rules:
//   1. A command opens a page; it never starts anything. Today's exercise opens Follow Along's setup, where nothing
//      moves until the person says they are ready; a test opens at its five safety questions; a guided check opens at
//      its first step. The same as a tap on the same thing — and nothing a tap could not reach.
//   2. A command never interrupts. While a sheet or a full-screen cover is up — a test, a Follow Along session, the
//      recorder, Settings, an alert — it is refused, and Siri says why. It is not kept for later: a page that opens by
//      itself a minute after it was asked for is a surprise, and here it could land in the middle of a test.
//   3. Before the welcome pages and the first profile are done, and while the album cannot be opened, it is refused.
//   4. The checks, the report and the trends need the profile. Without one the command lands on the tab, which says so
//      and offers to make one; nothing opens over it. Exercise and "When to get help" need nothing of the person.
//   5. An accepted command is carried out once, by the screen that owns the page: the root (the tab, the trends, the
//      report, when to get help), the Exercise tab (today, the library), the Checks home (a test, a guided check). A
//      request nobody took within `VoiceInbox.freshFor` seconds is dropped.

import Foundation
import Combine

/// The tests a person can name. The raw values are CheckKind's.
enum VoiceTest: String, CaseIterable, Sendable {
    case tug, chair5, chair30, balance, walk4m
}

/// The guided checks a person can name. The raw values are CheckProgram's.
enum VoiceGuidedCheck: String, CaseIterable, Sendable {
    case falls, sppb, muscle
}

/// What a person can ask for.
enum VoiceCommand: Equatable, Sendable {
    case todayExercise
    case exerciseLibrary
    case test(VoiceTest)
    case guidedCheck(VoiceGuidedCheck)
    case trends
    case doctorReport
    case getHelp
}

/// What opens once the tab is shown, and which screen opens it.
enum VoiceStep: Equatable, Sendable {
    case todayExercise, exerciseLibrary
    case test(VoiceTest), guidedCheck(VoiceGuidedCheck)
    case showTrends, doctorReport, getHelp

    enum Owner: Equatable, Sendable { case root, exercise, checks }

    var owner: Owner {
        switch self {
        case .todayExercise, .exerciseLibrary: return .exercise
        case .test, .guidedCheck: return .checks
        case .showTrends, .doctorReport, .getHelp: return .root
        }
    }
}

/// Where an accepted command lands: the tab to show (nil: stay on the tab that is showing) and what opens there
/// (nil: the tab itself is the answer).
struct VoiceLanding: Equatable, Sendable {
    var tab: String?
    var step: VoiceStep?
}

/// What the app is doing when a command arrives.
struct VoiceContext: Equatable, Sendable {
    /// The album could not be opened (RootView shows "Your files are safe").
    var recoveryRequired = false
    /// The three tabs are on screen: the welcome pages and the first profile are done, or exercise was chosen first.
    var tabsShown = true
    var hasProfile = true
    /// A sheet, a full-screen cover or an alert is up.
    var modalUp = false
}

/// Why a command is not carried out. Siri says it (App/Voice/AppShortcuts.swift has the words).
enum VoiceRefusal: String, Error, Equatable, Sendable, CaseIterable {
    case recovering, setupFirst, busy
}

enum VoiceRouting {
    static func decide(_ command: VoiceCommand, _ context: VoiceContext) -> Result<VoiceLanding, VoiceRefusal> {
        if context.recoveryRequired { return .failure(.recovering) }
        if !context.tabsShown { return .failure(.setupFirst) }
        if context.modalUp { return .failure(.busy) }
        /// The checks and the records: the tab, and what opens there only with a profile.
        func profiled(_ tab: String, _ step: VoiceStep) -> Result<VoiceLanding, VoiceRefusal> {
            .success(VoiceLanding(tab: tab, step: context.hasProfile ? step : nil))
        }
        switch command {
        case .todayExercise: return .success(VoiceLanding(tab: RootTabs.exercise, step: .todayExercise))
        case .exerciseLibrary: return .success(VoiceLanding(tab: RootTabs.exercise, step: .exerciseLibrary))
        case .test(let t): return profiled(RootTabs.checks, .test(t))
        case .guidedCheck(let c): return profiled(RootTabs.checks, .guidedCheck(c))
        case .trends: return profiled(RootTabs.records, .showTrends)
        case .doctorReport: return profiled(RootTabs.checks, .doctorReport)
        // Independent of the profile and of every result, like the page itself: it opens over the tab that is showing.
        case .getHelp: return .success(VoiceLanding(tab: nil, step: .getHelp))
        }
    }
}

/// An accepted command on its way to the screen that carries it out.
struct VoiceRequest: Equatable, Identifiable, Sendable {
    /// A new number for every request, so the same command asked twice is seen twice.
    let id: Int
    let landing: VoiceLanding
    /// When it was accepted, in seconds on the inbox's clock.
    let at: TimeInterval
}

/// The one request that is waiting, if any (the pure part; VoiceCommands publishes it).
struct VoiceInbox: Equatable, Sendable {
    /// How long an accepted request may wait for its screen (a cold launch from Siri, the exercise library opening).
    static let freshFor: TimeInterval = 20

    private(set) var pending: VoiceRequest?
    private var serial = 0

    /// Decides (VoiceRouting) and, if the command is accepted, makes it the waiting request. A request still waiting
    /// is replaced: the last thing asked for is what the person wants.
    mutating func accept(_ command: VoiceCommand, context: VoiceContext, now: TimeInterval) -> Result<VoiceRequest, VoiceRefusal> {
        switch VoiceRouting.decide(command, context) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let landing):
            serial += 1
            let request = VoiceRequest(id: serial, landing: landing, at: now)
            pending = request
            return .success(request)
        }
    }

    /// A screen takes what it owns of the request: its step, once. The root asks first, for every request: a request
    /// without a step (the tab is the answer) ends there. A stale request ends with whoever asks.
    mutating func take(_ id: Int, as owner: VoiceStep.Owner, now: TimeInterval) -> VoiceStep? {
        guard let request = pending, request.id == id else { return nil }
        guard now - request.at <= Self.freshFor, now >= request.at else { pending = nil; return nil }
        guard let step = request.landing.step else {
            if owner == .root { pending = nil }
            return nil
        }
        guard step.owner == owner else { return nil }
        pending = nil
        return step
    }

    /// The request cannot be carried out after all (something came up between Siri and the screen): it is dropped.
    mutating func drop(_ id: Int) {
        if pending?.id == id { pending = nil }
    }
}

/// The inbox, published for the screens. App Intents put a command in (`accept`); the root, the Exercise tab and the
/// Checks home watch `pending` and take what is theirs.
@MainActor final class VoiceCommands: ObservableObject {
    static let shared = VoiceCommands()

    @Published private(set) var inbox = VoiceInbox()
    /// The inbox's clock: the time since the phone started, which no change of the clock on the wall moves.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    var pending: VoiceRequest? { inbox.pending }

    /// From an App Intent: accepted and waiting for its screen, or refused with the reason.
    @discardableResult
    func accept(_ command: VoiceCommand, context: VoiceContext) -> Result<VoiceRequest, VoiceRefusal> {
        let result = inbox.accept(command, context: context, now: clock())
        if case .success = result { Perf.event("UX voice command accepted") }
        return result
    }

    func take(_ request: VoiceRequest, as owner: VoiceStep.Owner) -> VoiceStep? {
        inbox.take(request.id, as: owner, now: clock())
    }

    func drop(_ request: VoiceRequest) { inbox.drop(request.id) }
}
