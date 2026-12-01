// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveYears · 常动 — getting started, in three layers:
//
// 1. WelcomeFlow — four short pages before the profile on first launch (skippable, and kept in Settings →
//    How MoveYears works): the name, what it is for and its three parts, each with the colour and the symbol it has on
//    every screen (2026-11-29: the place where the colours are learnt); safety first; timed the standard way and
//    recorded on video; for you and your doctor. Only what the screens cannot say for themselves.
// 2. In place — each test's own setup screen (Features/Checks/TestRunView.swift) says where the chair, the tape
//    and the phone go; FramingChecklist on the camera picture fills word by word as each thing falls into
//    place; FirstVideoCard on the empty Recordings list.
// 3. Always there — Recording tips from the recorder's toolbar and from Settings.
//
// Older users: big type that follows the system text size, one idea per page, symbols rather than drawings,
// and the language menu on the first page (Gomez-Hernandez 2023: simplify; larger, well-spaced controls).

import SwiftUI

enum Onboarding {
    /// The welcome pages have been read or skipped.
    static let welcomeSeenKey = "onboardingWelcomeSeen"
    /// The recording tips have been shown before a first recording / a first import.
    static let recordTipsSeenKey = "onboardingRecordTipsSeen"
    static let importTipsSeenKey = "onboardingImportTipsSeen"
    /// The person chose to go to the exercises before making a profile (RootView).
    static let exerciseFirstKey = "onboardingExerciseFirst"

    /// Movement is measured in 3D (InstantHMR), so the camera's angle matters less than with the 2D engine.
    static var measuresIn3D: Bool { PoseEngine.current == .instantHMR }
}

// MARK: - Welcome pages

enum WelcomePage: Hashable, CaseIterable {
    /// The name, what it is for, and the three parts with their colours and symbols (WelcomeBrandPage).
    case brand
    case safety, timing, doctor

    var symbol: String {
        switch self {
        case .brand: return "figure.walk"
        case .safety: return "person.2.fill"
        case .timing: return "stopwatch"
        case .doctor: return "doc.text.magnifyingglass"
        }
    }

    /// The function a page is about: its symbol sits on that function's soft fill, as its rows do in the app.
    /// Safety and timing are about the tests (Checks); the results over time and the report are Records.
    var area: UXArea {
        switch self {
        case .brand: return .exercise
        case .safety, .timing: return .checks
        case .doctor: return .records
        }
    }

    var title: String {
        switch self {
        case .brand: return Brand.tagline
        case .safety: return tr("Safety first")
        case .timing: return tr("Timed the standard way, kept on video")
        case .doctor: return tr("For you and your doctor")
        }
    }

    var message: String {
        switch self {
        case .brand:
            return tr("Three parts, each with its own colour and symbol on every screen.")
        case .safety:
            return tr("Do the tests with a family member or friend standing by, a sturdy chair and a counter to hold. Stop at once if you feel pain, dizziness or short of breath.")
        case .timing:
            return tr("Your helper times each test with the big timer, as clinics do with a stopwatch. The video is kept on this iPhone for your doctor and adds an experimental estimate of its own.")
        case .doctor:
            return tr("Results are compared with published guidelines and with your own earlier results, and a report is ready to show. MoveYears does not diagnose; it helps you know when to talk to a doctor.")
        }
    }
}

struct WelcomeFlow: View {
    /// First launch: a language menu and Skip on top, and the last button leads on to the profile (`finish`).
    /// From Settings: the last button says Done and goes back.
    var firstRun = false
    var finish: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    /// Redraws the pages in place when the language changes.
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    @State private var page = 0

    private var pages: [WelcomePage] { WelcomePage.allCases }

    var body: some View {
        let items = pages
        VStack(spacing: 0) {
            if firstRun { topBar }
            TabView(selection: $page) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    Group {
                        if item == .brand { WelcomeBrandPage() } else { WelcomePageView(page: item, active: page == index) }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .id(language)
            bottomBar(count: items.count)
        }
        .background(Color.mgPaper.ignoresSafeArea())
        .navigationTitle(firstRun ? "" : tr("How MoveYears works"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var topBar: some View {
        HStack {
            Menu {
                Picker(tr("Language"), selection: Binding(get: { AppLanguage(rawValue: language) ?? .system },
                                                          set: { AppLanguage.set($0) })) {
                    ForEach(AppLanguage.allCases) { l in Text(l.nativeName).tag(l) }
                }
            } label: {
                Label {
                    Text(verbatim: (AppLanguage(rawValue: language) ?? .system).resolved.nativeName)
                } icon: {
                    Image(systemName: "globe")
                }
                .font(.body)
                .frame(minHeight: 44)
            }
            .accessibilityLabel(tr("Language"))
            Spacer()
            Button(tr("Skip")) { finish() }
                .font(.body)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
    }

    private func bottomBar(count: Int) -> some View {
        let last = page >= count - 1
        return VStack(spacing: 16) {
            HStack(spacing: 7) {
                ForEach(0..<count, id: \.self) { i in
                    // Ink, not a pigment: the welcome pages belong to no one function.
                    Capsule()
                        .fill(i == page ? Color.uxInkFill : Color.uxInkFill.opacity(0.22))
                        .frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(.easeOut(duration: 0.2), value: page)
            .accessibilityElement()
            .accessibilityLabel(tr("Page %1$lld of %2$lld", page + 1, count))
            Button {
                if !last {
                    withAnimation(.easeInOut(duration: 0.3)) { page += 1 }
                } else if firstRun {
                    finish()
                } else {
                    dismiss()
                }
            } label: {
                Text(last ? (firstRun ? tr("Get started") : tr("Done")) : tr("Continue"))
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.uxFilled(.ink))
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
}

/// One welcome page: a large symbol, a serif title, two or three sentences. Scrolls when the text is large.
struct WelcomePageView: View {
    let page: WelcomePage
    /// The page on screen (kept for the shared signature; the symbols do not animate).
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: page.symbol)
                        .font(.system(size: 64, weight: .regular))
                        .foregroundStyle(page.area.ink)
                        .frame(width: 132, height: 132)
                        .background(Circle().fill(page.area.soft))
                        .accessibilityHidden(true)
                    VStack(spacing: 12) {
                        Text(page.title)
                            .font(.mgTitle)
                            .foregroundStyle(Color.mgInk)
                            .accessibilityAddTraits(.isHeader)
                        Text(page.message)
                            .font(.title3)
                            .foregroundStyle(Color.uxSupportingText)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 480)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
    }
}

/// The first welcome page: the name, the line it stands for, and the app's three parts — each with the colour and the
/// symbol it has on every screen, and one line on what it is. A person who cannot tell the colours apart has the
/// symbols and the names; VoiceOver reads each part as its name and its line.
struct WelcomeBrandPage: View {
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 2) {
                        Text(verbatim: Brand.name).font(.mgDisplay).foregroundStyle(Color.uxText)
                        Text(verbatim: Brand.chineseName).font(.title2.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: Brand.fullName))
                    .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 6) {
                        Text(Brand.tagline).font(.title3.weight(.semibold)).foregroundStyle(Color.uxText)
                        Text(WelcomePage.brand.message).font(.body).foregroundStyle(Color.uxSupportingText)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(UXArea.allCases.enumerated()), id: \.element) { i, area in
                            if i > 0 { Divider().padding(.leading, 66) }
                            HStack(alignment: .top, spacing: 12) {
                                UXSymbolChip(systemImage: area.symbol, area: area)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(area.title).font(.headline).foregroundStyle(area.ink)
                                    Text(area.introduction).font(.body).foregroundStyle(Color.uxText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .uxRowCard()
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
    }
}

extension UXArea {
    /// One line on what the part is, for the first welcome page.
    var introduction: String {
        switch self {
        case .exercise: return tr("Follow a 3D figure, seated or standing, and stamp the days you move.")
        case .checks: return tr("The tests clinics use — Timed Up and Go, chair stands, balance, a 4-metre walk — step by step, with spoken instructions.")
        case .records: return tr("Your videos and your results over time, kept on this iPhone.")
        }
    }
}

// MARK: - Empty recordings

/// The empty Recordings list: tests are recorded from Checks; any other video can be recorded or chosen here.
struct FirstVideoCard: View {
    var record: () -> Void
    var choose: () -> Void
    var choosing = false
    @State private var tips = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(Color.uxRecords)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(tr("No recordings yet"))
                    .font(.mgSection)
                    .foregroundStyle(Color.mgInk)
                Text(tr("Tests you do in Checks are saved here with their video. You can also record something to show your doctor, or choose a video you already have."))
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            VStack(spacing: 8) {
                Button(action: record) {
                    Text(tr("Record")).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.uxFilled)
                Button(action: choose) {
                    Text(tr("Choose from Photos")).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .disabled(choosing)
            }
            .tint(Color.uxRecords)
            Button(tr("Recording tips")) { tips = true }
                .font(.body)
                .frame(minHeight: 44)
        }
        .mgCard(padding: 16, radius: 20)
        .sheet(isPresented: $tips) {
            NavigationStack { RecordingTipsView(purpose: .reference) }
        }
    }
}

// MARK: - Recording tips

/// What makes a recording measurable, on one screen. Shown once before the first free recording and the first
/// import; later from the recorder's toolbar, the empty list and Settings. Each test has its own setup screen.
struct RecordingTips: View {
    enum Purpose {
        /// Before the first recording: "Got it" opens the camera.
        case record
        /// Before the first import: "Choose videos" opens Photos.
        case choose
        /// Looked up later: no button of its own.
        case reference
    }

    var purpose: Purpose = .reference
    /// The main button was tapped.
    var proceed: () -> Void = {}

    private struct Tip: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private var tips: [Tip] {
        var list = [
            Tip(symbol: "figure.stand", title: tr("The whole body, head to feet"),
                detail: tr("Keep the head, both hands and both feet in the picture the whole time. What the camera can’t see can’t be measured.")),
            Tip(symbol: "iphone.gen3", title: tr("Phone on a stand, not in a hand"),
                detail: tr("Rest the phone on a shelf, a pile of books or a stand at about waist height. A moving phone looks like a moving person.")),
            Tip(symbol: "person.fill.checkmark", title: tr("One person in full view"),
                detail: tr("MoveYears follows the largest person in the picture. A helper standing by should stay on the far side, a little behind.")),
            Tip(symbol: "sun.max", title: tr("Even light"),
                detail: tr("Avoid a bright window behind the person.")),
        ]
        if Onboarding.measuresIn3D {
            list.append(Tip(symbol: "rotate.3d", title: tr("Angles are forgiving"),
                            detail: tr("Movement is measured in 3D on the body itself; follow each test’s suggested position for the phone.")))
        }
        list.append(Tip(symbol: "exclamationmark.shield", title: tr("Safety comes before the picture"),
                        detail: tr("Never move a chair or skip the helper to get a better view.")))
        return list
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if purpose == .choose {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Choose videos that show the whole body."))
                            .font(.headline)
                            .foregroundStyle(Color.mgInk)
                        Text(tr("Up to %1$lld videos and %2$lld minutes per import.", BatchImporter.maxVideos, Int(BatchImporter.maxTotalSeconds / 60)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(tips) { tip in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: tip.symbol)
                                .font(.title3)
                                .foregroundStyle(Color.uxRecords)
                                .frame(width: 30)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tip.title).font(.headline).foregroundStyle(Color.mgInk)
                                Text(tip.detail).font(.body).foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
                .mgCard(padding: 16)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background(Color.mgPaper)
        .safeAreaInset(edge: .bottom) {
            if purpose != .reference {
                Button(action: proceed) {
                    Text(purpose == .choose ? tr("Choose videos") : tr("Got it"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.uxFilled)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
    }
}

/// The recording tips with a title bar: in a sheet of their own (Close, or Done when only looked up),
/// or pushed in Settings (`modal` false).
struct RecordingTipsView: View {
    var purpose: RecordingTips.Purpose = .reference
    /// The main button was tapped (not called for Close or a swipe down); the sheet then closes.
    var proceed: () -> Void = {}
    var modal = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        RecordingTips(purpose: purpose, proceed: { proceed(); dismiss() })
            .navigationTitle(tr("Recording tips"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if modal {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(purpose == .reference ? tr("Done") : tr("Close")) { dismiss() }
                    }
                }
            }
    }
}

// MARK: - On the camera picture

/// The three things the live check looks for, as words along the bottom of the camera picture (in the
/// band under the dashed guide): each fills with the screen's pigment and gets a tick as it falls into place — indigo
/// in a test, teal in the recorder. The line of guidance under the picture says what to do next; these show what is
/// already right.
struct FramingChecklist: View {
    let checks: EnvironmentChecks
    @Environment(\.uxArea) private var area

    private struct Item: Identifiable {
        let title: String
        let ok: Bool
        var id: String { title }
    }

    private var items: [Item] {
        [Item(title: tr("Whole body"), ok: checks.bodyOK && !checks.missingCriticalJoints.contains(.nose)),
         Item(title: tr("Hands & feet"), ok: checks.bodyOK && checks.limbsOK),
         Item(title: tr("Centred"), ok: checks.bodyOK && checks.framingOK)]
    }

    var body: some View {
        let list = items
        HStack(spacing: 6) {
            ForEach(list) { chip($0.title, $0.ok) }
        }
        .animation(.easeOut(duration: 0.2), value: list.map(\.ok))
    }

    private func chip(_ title: String, _ ok: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .imageScale(.small)
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(ok ? area.onFill : Color.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background {
            if ok { Capsule().fill(area.fill) } else { Capsule().fill(.ultraThinMaterial) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(ok ? tr("In place") : tr("Not yet"))
    }
}
