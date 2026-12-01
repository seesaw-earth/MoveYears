// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Siri, Spotlight and the Shortcuts app (2026-11-29): seven App Shortcuts that open a part of MoveYears · 常动 by voice.
// "Hey Siri, start today's exercise in MoveYears" · “嘿 Siri，用常动开始今天的锻炼”.
//
//   Today's exercise · The exercise library                      (Exercise)
//   A test (one of five, named) · A guided check (one of three)  (Checks)
//   The report for the doctor · When to get help                 (Checks)
//   My trends                                                    (Records)
//
// Each intent only hands a VoiceCommand to VoiceCommands (App/UX/VoiceCommand.swift, where the rules are, checked on
// Linux): a command opens a page and never starts anything; it never interrupts a test, a session or an open sheet —
// Siri then says why; without a profile the checks and the records land on the tab that asks for one.
//
// The phrases. No apostrophes in them (a typed ’ and a spoken one need not be the same character to Siri); the titles
// may have them. Every phrase names the app (`\(.applicationName)`: Siri requires it): MoveYears, or 常动 on a phone set to
// Chinese — the name under the icon — and the other names in Info.plist (INAlternativeAppNames: "Move Years",
// "Changdong"). English is written here; 简体中文 and Español are in App/Voice/AppShortcuts.xcstrings, which Xcode
// keeps in step with this file at every build (one entry per shortcut, keyed by its first phrase). The titles, the
// names of the tests and what Siri says are ordinary texts in Localizable.xcstrings. Siri speaks the phone's language,
// not the language chosen inside the app. Checks/l10n-check.py checks both catalogs against this file.
//
// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the app still runs on iOS 17, so each intent declares both,
// the old one in a deprecated extension as Apple's documentation shows.
//
// Not type-checked on Linux beyond a small stand-in of App Intents (Checks/linux/ui/AppIntents.swift): build in Xcode,
// then try the phrases on a phone — the Shortcuts app lists them under MoveYears as soon as the app is installed.

import AppIntents
import SwiftUI
import UIKit

// MARK: - What a person can name

/// The five tests a person can ask for by name. The raw values are VoiceTest's (and CheckKind's).
enum SiriTest: String, AppEnum {
    case tug, chair5, chair30, balance, walk4m

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Test"
    static let caseDisplayRepresentations: [SiriTest: DisplayRepresentation] = [
        .tug: "Timed Up and Go",
        .chair5: "Five chair stands",
        .chair30: "30-second chair stand",
        .balance: "Standing balance",
        .walk4m: "4-metre walk",
    ]

    var test: VoiceTest { VoiceTest(rawValue: rawValue) ?? .tug }
}

/// The three guided checks, named as a person would say them: "check my falls risk".
enum SiriGuidedCheck: String, AppEnum {
    case falls, sppb, muscle

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Guided check"
    static let caseDisplayRepresentations: [SiriGuidedCheck: DisplayRepresentation] = [
        .falls: "Falls risk",
        .sppb: "Strength and mobility",
        .muscle: "Muscle health",
    ]

    var check: VoiceGuidedCheck { VoiceGuidedCheck(rawValue: rawValue) ?? .falls }
}

// MARK: - The intents

struct StartTodayExerciseIntent: AppIntent {
    static let title: LocalizedStringResource = "Start today’s exercise"
    static let description = IntentDescription("Opens today’s exercise. Nothing starts until you say you are ready.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.todayExercise, context: .current).get()
        return .result()
    }
}

struct OpenExerciseLibraryIntent: AppIntent {
    static let title: LocalizedStringResource = "Open the exercise library"
    static let description = IntentDescription("Opens every exercise, seated or standing, by body area.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.exerciseLibrary, context: .current).get()
        return .result()
    }
}

struct StartTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a test"
    static let description = IntentDescription("Opens a movement test at its safety questions. Nothing is recorded until you start.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @Parameter(title: "Test", requestValueDialog: "Which test?")
    var test: SiriTest

    init() {}
    init(test: SiriTest) { self.test = test }

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.test(test.test), context: .current).get()
        return .result()
    }
}

struct StartGuidedCheckIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a guided check"
    static let description = IntentDescription("Opens a guided check: your tests and answers put together the way a published guideline does.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @Parameter(title: "Guided check", requestValueDialog: "Which guided check?")
    var check: SiriGuidedCheck

    init() {}
    init(check: SiriGuidedCheck) { self.check = check }

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.guidedCheck(check.check), context: .current).get()
        return .result()
    }
}

struct ShowTrendsIntent: AppIntent {
    static let title: LocalizedStringResource = "Show my trends"
    static let description = IntentDescription("Opens your results over time.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.trends, context: .current).get()
        return .result()
    }
}

struct OpenDoctorReportIntent: AppIntent {
    static let title: LocalizedStringResource = "Open the report for the doctor"
    static let description = IntentDescription("Opens the report for the doctor. Nothing is sent: you choose whether to share it.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.doctorReport, context: .current).get()
        return .result()
    }
}

struct WhenToGetHelpIntent: AppIntent {
    static let title: LocalizedStringResource = "When to get help"
    static let description = IntentDescription("Opens the emergency signs and what needs a doctor soon. MoveYears cannot call for help by itself.")
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor func perform() async throws -> some IntentResult {
        _ = try VoiceCommands.shared.accept(.getHelp, context: .current).get()
        return .result()
    }
}

// iOS 17 to 25 read `openAppWhenRun` (deprecated in iOS 26, where `supportedModes` above takes its place).
@available(*, deprecated) extension StartTodayExerciseIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension OpenExerciseLibraryIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension StartTestIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension StartGuidedCheckIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension ShowTrendsIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension OpenDoctorReportIntent { static var openAppWhenRun: Bool { true } }
@available(*, deprecated) extension WhenToGetHelpIntent { static var openAppWhenRun: Bool { true } }

// MARK: - The App Shortcuts

struct MoveYearsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTodayExerciseIntent(),
                    phrases: ["Start my exercise in \(.applicationName)",
                              "Start the exercise for today in \(.applicationName)",
                              "Exercise with \(.applicationName)"],
                    shortTitle: "Today’s exercise",
                    systemImageName: "figure.flexibility")
        AppShortcut(intent: OpenExerciseLibraryIntent(),
                    phrases: ["Open the exercise library in \(.applicationName)",
                              "Show the exercises in \(.applicationName)"],
                    shortTitle: "Exercise library",
                    systemImageName: "square.grid.2x2")
        AppShortcut(intent: StartTestIntent(),
                    phrases: ["Start the \(\.$test) test in \(.applicationName)",
                              "Do the \(\.$test) test with \(.applicationName)",
                              "Start a test in \(.applicationName)"],
                    shortTitle: "Start a test",
                    systemImageName: "checklist")
        AppShortcut(intent: StartGuidedCheckIntent(),
                    phrases: ["Check my \(\.$check) with \(.applicationName)",
                              "Check my \(\.$check) in \(.applicationName)",
                              "Start a guided check in \(.applicationName)"],
                    shortTitle: "Guided check",
                    systemImageName: "list.clipboard")
        AppShortcut(intent: ShowTrendsIntent(),
                    phrases: ["Show my trends in \(.applicationName)",
                              "Show my progress in \(.applicationName)"],
                    shortTitle: "My trends",
                    systemImageName: "chart.xyaxis.line")
        AppShortcut(intent: OpenDoctorReportIntent(),
                    phrases: ["Open the report for the doctor in \(.applicationName)",
                              "Show the doctor report in \(.applicationName)"],
                    shortTitle: "Report for the doctor",
                    systemImageName: "doc.richtext")
        AppShortcut(intent: WhenToGetHelpIntent(),
                    phrases: ["When to get help in \(.applicationName)",
                              "Open when to get help in \(.applicationName)"],
                    shortTitle: "When to get help",
                    systemImageName: "cross.case")
    }
}

// MARK: - What Siri says when a command is not carried out

extension VoiceRefusal: CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .recovering: return "MoveYears cannot open its files right now. Open the app to see what to do."
        case .setupFirst: return "Finish setting up MoveYears first, then ask again."
        case .busy: return "MoveYears is in the middle of something. Finish or close it, then ask again."
        }
    }
}

// MARK: - What the app is doing now

extension VoiceContext {
    /// Read where it is true: the album, the first-run choice and the windows. An App Intent can run before the first
    /// screen exists (Siri launched the app), so nothing here depends on a view.
    @MainActor static var current: VoiceContext {
        let store = LocalStore.shared
        let hasProfile = store.album.person != nil
        return VoiceContext(recoveryRequired: store.recoveryRequired,
                            tabsShown: hasProfile || UserDefaults.standard.bool(forKey: Onboarding.exerciseFirstKey),
                            hasProfile: hasProfile,
                            modalUp: modalIsUp)
    }

    /// A sheet, a full-screen cover, an alert or the Photos picker is up on the phone's own screen: SwiftUI presents
    /// each of them from the window's root, so the root then has a presented view controller. The TV's screen
    /// (another scene, not interactive) is not asked.
    @MainActor private static var modalIsUp: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
            .flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}

// MARK: - The phrases, shown in Settings

/// Settings › Siri: the phrase of each shortcut as Siri knows it — in the phone's language, with the name Siri
/// answers to — and the way to the Shortcuts app. SiriTipView draws the phrase itself; nothing here spells one out,
/// so the list cannot disagree with what Siri accepts.
struct SiriPhrasesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UXSpace.m) {
                Text(tr("Say “Hey Siri”, then one of these. Each opens a page; nothing starts until you start it."))
                    .font(.body).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    SiriTipView(intent: StartTodayExerciseIntent(), isVisible: Binding.constant(true))
                    SiriTipView(intent: OpenExerciseLibraryIntent(), isVisible: Binding.constant(true))
                    SiriTipView(intent: StartTestIntent(test: .tug), isVisible: Binding.constant(true))
                    SiriTipView(intent: StartGuidedCheckIntent(check: .falls), isVisible: Binding.constant(true))
                    SiriTipView(intent: ShowTrendsIntent(), isVisible: Binding.constant(true))
                    SiriTipView(intent: OpenDoctorReportIntent(), isVisible: Binding.constant(true))
                    SiriTipView(intent: WhenToGetHelpIntent(), isVisible: Binding.constant(true))
                }
                Text(tr("Siri speaks the iPhone’s language, so the phrases are shown in that language, not in the one chosen in MoveYears. A test or a guided check can be named: the Timed Up and Go, five chair stands, the 30-second chair stand, standing balance, the 4-metre walk; falls risk, strength and mobility, muscle health."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tr("While a test, a Follow Along session or another page is open — Settings too — Siri says so and nothing is interrupted. Close Settings before you try a phrase."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
                // Every shortcut and its other phrases, in the Shortcuts app.
                ShortcutsLink()
                    .frame(maxWidth: .infinity)
                    .padding(.top, UXSpace.xs)
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Siri"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
