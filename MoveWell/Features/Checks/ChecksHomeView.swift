// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's first tab, laid out like MoveGrow's: video first. At the top, only when needed, what needs the
// person's attention (HomeStatusCard: paused, waiting for the charger, not analysed, new results; then timings that
// need review). Then the entry points grouped by purpose (UX roadmap 1.1):
//   Record a test — the video tests as tiles (the latest day's counted video, how many videos that day, a ring while
//     one is analysed, value, how long ago, a small trend; record now or choose videos), the questionnaires and
//     measurements as small icons with how long ago each was done;
//   Review your results — the three guided checks built from published pathways (falls risk: WFG 2022 = WS/T 887;
//     strength and mobility: SPPB, WHO ICOPE; muscle health: AWGS 2019 or EWGSOP2), one line each, the report for
//     the doctor and when to get help;
//   Other ways to check — on your own with the TV, and the neurological movements when the profile turns them on.
// + records a test or takes one from Photos.

import SwiftUI

enum CheckProgram: String, Identifiable, CaseIterable {
    case falls, sppb, muscle
    var id: String { rawValue }

    var title: String {
        switch self {
        case .falls: return tr("Falls risk check")
        case .sppb: return tr("Strength and mobility")
        case .muscle: return tr("Muscle health")
        }
    }

    var subtitle: String {
        switch self {
        case .falls: return tr("Three questions, then a walking test if needed (World Falls Guidelines, WS/T 887).")
        case .sppb: return tr("Balance, a 4-metre walk and five chair stands: the Short Physical Performance Battery.")
        case .muscle: return tr("Five questions, a chair-stand test and, if you have them, calf and grip measurements.")
        }
    }

    var symbol: String {
        switch self {
        case .falls: return "figure.fall"
        case .sppb: return "figure.walk.motion"
        case .muscle: return "figure.strengthtraining.functional"
        }
    }
}

struct ChecksHomeView: View {
    /// Opens the processing panel (it lives with the pill, in RootView).
    var openProcessing: () -> Void = {}
    @EnvironmentObject private var store: LocalStore
    @State private var openRecord: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var start: TestStart?
    /// A questionnaire or measurement on its own.
    @State private var single: CheckKind?
    @State private var program: CheckProgram?
    @State private var report = false
    @State private var help = false
    @State private var unattended = false
    /// The folded groups: a group someone uses often stays open (kept on this iPhone, apart from any result).
    @AppStorage("checks.home.videoTestsOpen") private var videoTestsOpen = false
    @AppStorage("checks.home.questionsOpen") private var questionsOpen = false
    @AppStorage("checks.home.neuroOpen") private var neuroOpen = false
    /// What was asked for by voice (App/UX/VoiceCommand.swift): this screen carries out a test and a guided check.
    @ObservedObject private var voice = VoiceCommands.shared

    var body: some View {
        let summary = CheckSummary(store: store)
        let tiles = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2)
        let icons = Array(repeating: GridItem(.flexible(), spacing: 4), count: typeSize.isAccessibilitySize ? 2 : 3)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let p = store.album.person {
                    Text(tr("%1$@ · %2$@", p.name, p.age(on: Date())))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if HomeStatusCard.isNeeded(store) {
                    HomeStatusCard(openProcessing: openProcessing, openResult: { openRecord = $0 })
                }
                // What needs a person comes first: timed tests done on one's own wait for someone to check their start and end.
                let pending = (store.album.checks ?? []).filter { $0.conditions?.proposed != nil && $0.timed?.review == nil && $0.stopped != true }
                if !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tr("Timing needs review"), systemImage: "hourglass").font(.headline).foregroundStyle(Color.uxText)
                        Text(tr("Done on your own and timed from the video: a family member or a health professional checks the start and the end."))
                            .font(.subheadline).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
                        ForEach(pending.sorted { $0.date > $1.date }) { r in
                            NavigationLink { TimingReviewView(recordID: r.id) } label: {
                                HStack {
                                    Text(CheckCatalog.info(r.kind).title)
                                    Spacer()
                                    Text(L10n.date(r.date)).foregroundStyle(Color.uxSupportingText)
                                }
                                .font(.subheadline)
                                .frame(minHeight: UXSpace.minTarget)
                            }
                        }
                    }
                    .mgCard()
                }
                // 1. The guided checks first (2026-11-28, the simpler pages): each says how far it is and leads through
                // its own tests and questions. Then the report and when to get help.
                groupHeader(tr("Guided checks"), tr("Each guided check puts your tests and answers together the way a published guideline does."))
                VStack(spacing: 0) {
                    ForEach(Array(CheckProgram.allCases.enumerated()), id: \.element) { i, p in
                        if i > 0 { Divider().padding(.leading, 66) }
                        programRow(p, summary)
                    }
                }
                .uxRowCard()
                // Two buttons, two colours, two symbols: the report is the checks' own (indigo); when to get help is
                // about safety and wears the carmine kept for it — independent of every result, as the page is.
                AdaptiveActionLayout(spacing: 10, fillsWidth: true) {
                    Button { report = true } label: {
                        Label(tr("Report for the doctor"), systemImage: "doc.richtext")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .tint(Color.uxChecks)
                    Button { help = true } label: {
                        Label(tr("When to get help"), systemImage: "cross.case")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .tint(Color.uxAlertText)
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
                // 2. Everything else, each group folded into one row that opens in place (FoldedGroup); a group left
                // open stays open. The tests themselves, their tiles and their order are unchanged.
                groupHeader(tr("One test at a time"), nil)
                FoldedGroup(title: tr("Video tests"), supporting: tr("%lld tests filmed with this iPhone", CheckCatalog.videoTests.count),
                            systemImage: "video", isOpen: $videoTestsOpen) {
                    LazyVGrid(columns: tiles, spacing: 10) {
                        ForEach(CheckCatalog.videoTests) { kind in testTile(kind) }
                    }
                }
                FoldedGroup(title: tr("Questions and measurements"), supporting: tr("Short questions, grip strength and calf measurement"),
                            systemImage: "list.clipboard", isOpen: $questionsOpen) {
                    LazyVGrid(columns: icons, spacing: 6) {
                        questionIcon(.falls, due: summary?.falls().due == true && summary?.falls().date != nil)
                        questionIcon(.frail)
                        questionIcon(.sarcF)
                        NavigationLink { AbilitiesView() } label: {
                            SmallCheckIcon(title: tr("Abilities"), symbol: "stairs",
                                           last: store.abilityEntries.map(\.date).max())
                        }
                        .buttonStyle(.plain)
                        questionIcon(.grip)
                        questionIcon(.calf)
                    }
                    .padding(.vertical, 6)
                }
                // On one's own with a TV as the screen (UnattendedSession): one entry, so a row and not a group.
                Button { unattended = true } label: {
                    HStack(spacing: 12) {
                        UXSymbolChip(systemImage: "tv")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("On your own, on the TV")).font(.headline).foregroundStyle(Color.uxText)
                            Text(tr("One iPhone on a stand, the TV as the screen, nobody beside you: the tests that are safe alone."))
                                .font(.subheadline).foregroundStyle(Color.uxSupportingText).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                            .accessibilityHidden(true)
                    }
                    .mgCard()
                }
                .buttonStyle(.plain)
                // The neurological movement tests when the module is on (profile): recorded for the doctor.
                if store.album.person?.neuroTests == true {
                    FoldedGroup(title: tr("Neurological movements"), supporting: tr("Recorded for the doctor and never scored."),
                                systemImage: "hand.raised", isOpen: $neuroOpen) {
                        LazyVGrid(columns: tiles, spacing: 10) {
                            ForEach(CheckCatalog.neuroTests) { kind in testTile(kind) }
                        }
                        // Every recording of these tests by date, with what it measured on each side.
                        if store.checks.contains(where: { NeuroTimeline.kinds.contains($0.kind) }) {
                            NavigationLink { NeuroTimelineScreen() } label: {
                                Label(tr("Movement record: every recording by date"), systemImage: "list.bullet.rectangle")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxText)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Text(tr("MoveYears compares results with published guidelines. It does not diagnose and does not replace your doctor."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Checks"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { addMenu } }
        .navigationDestination(item: $openRecord) { CheckResultView(recordID: $0) }
        .fullScreenCover(item: $start) { s in
            NavigationStack { SingleCheckView(kind: s.kind, importing: s.importing, trial: s.trial) }.environmentObject(store)
        }
        .fullScreenCover(item: $single) { kind in
            NavigationStack { SingleCheckView(kind: kind) }.environmentObject(store)
        }
        .fullScreenCover(item: $program) { p in
            NavigationStack { CheckFlowView(program: p) }.environmentObject(store)
        }
        .sheet(isPresented: $report) { NavigationStack { ClinicianReportView() }.environmentObject(store) }
        .sheet(isPresented: $help) { GetHelpView() }
        .fullScreenCover(isPresented: $unattended) {
            NavigationStack { UnattendedStartView() }.environmentObject(store)
        }
        // `initial`: the request is already waiting when the root has just switched to this tab.
        .onChange(of: voice.pending, initial: true) { _, request in carryOutVoice(request) }
    }

    /// Carries out what was asked for by voice and is this screen's: a test opens as "Record now" opens it — at its
    /// five safety questions, as the day's next trial — and a guided check as a tap on its row does. Nothing starts by
    /// itself, and nothing opens over a sheet or a cover of this screen.
    private func carryOutVoice(_ request: VoiceRequest?) {
        guard let request else { return }
        switch request.landing.step {
        case .test, .guidedCheck: break
        default: return
        }
        guard start == nil, single == nil, program == nil, !report, !help, !unattended else {
            voice.drop(request)
            return
        }
        switch voice.take(request, as: .checks) {
        case .test(let test):
            guard let kind = CheckKind(rawValue: test.rawValue) else { return }
            start = TestStart(kind: kind, trial: nextTrial(kind))
        case .guidedCheck(let check):
            program = CheckProgram(rawValue: check.rawValue)
        default:
            break
        }
    }

    /// A group of entry points by purpose: a short serif title and, where it helps, one line on what the group is for.
    private func groupHeader(_ title: String, _ purpose: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.mgSection).foregroundStyle(Color.uxText).accessibilityAddTraits(.isHeader)
            if let purpose {
                Text(purpose).font(.subheadline).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 10)
    }

    /// A test's tile: opens the test; held, records it now or (for a test that can be) takes videos from Photos.
    private func testTile(_ kind: CheckKind) -> some View {
        NavigationLink { TestHubView(kind: kind) } label: { TestTile(kind: kind) }
            .buttonStyle(.plain)
            .contextMenu {
                Button { start = TestStart(kind: kind, trial: nextTrial(kind)) } label: {
                    Label(kind.isTouch ? tr("Start the test") : tr("Record now"), systemImage: kind.isTouch ? "hand.tap" : "video")
                }
                if kind.importable {
                    Button { start = TestStart(kind: kind, importing: true) } label: {
                        Label(tr("Choose videos"), systemImage: "photo.on.rectangle")
                    }
                }
            }
    }

    /// + : record a test now, or choose a video of one from Photos.
    private var addMenu: some View {
        Menu {
            Menu {
                ForEach(CheckCatalog.offered(store.album.person)) { k in
                    Button { start = TestStart(kind: k, trial: nextTrial(k)) } label: { Label(CheckCatalog.info(k).title, systemImage: CheckCatalog.symbol(k)) }
                }
            } label: {
                Label(tr("Record a test"), systemImage: "video")
            }
            Menu {
                ForEach(CheckCatalog.offered(store.album.person).filter(\.importable)) { k in
                    Button { start = TestStart(kind: k, importing: true) } label: {
                        Label(CheckCatalog.info(k).title, systemImage: CheckCatalog.symbol(k))
                    }
                }
            } label: {
                Label(tr("Choose test videos from Photos"), systemImage: "photo.on.rectangle")
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel(tr("Add a test"))
    }

    /// A test already done today is recorded as the day's next trial.
    private func nextTrial(_ kind: CheckKind) -> Int {
        store.checks(of: kind).filter { Calendar.current.isDateInToday($0.date) }.count + 1
    }

    private func questionIcon(_ kind: CheckKind, due: Bool = false) -> some View {
        let info = CheckCatalog.info(kind)
        return Button { single = kind } label: {
            SmallCheckIcon(title: info.short, symbol: CheckCatalog.symbol(kind),
                           last: store.checks(of: kind).first?.date, due: due)
        }
        .buttonStyle(.plain)
        .accessibilityHint(info.title)
    }

    private func programRow(_ p: CheckProgram, _ s: CheckSummary?) -> some View {
        Button { program = p } label: {
            HStack(spacing: 12) {
                UXSymbolChip(systemImage: p.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.headline).foregroundStyle(Color.uxText)
                    Text(status(p, s) ?? p.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.uxSupportingText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A guided check's latest result in one line, or nil when it has not been done (the row then says what it is).
    private func status(_ p: CheckProgram, _ s: CheckSummary?) -> String? {
        guard let s else { return nil }
        switch p {
        case .falls:
            let f = s.falls()
            guard let date = f.date else { return nil }
            let line = tr("%1$@ · %2$@", Wording.fallLevel(f.risk.level), L10n.ago(date))
            return f.due ? tr("%@ · due again", line) : line
        case .sppb:
            let parts = s.sppb()
            if let r = parts.result { return tr("%1$@ · %2$@", tr("SPPB %lld of 12", r.total), Wording.sppbCategory(r.category_wst888)) }
            return parts.missing.count < 3 ? tr("%1$lld of %2$lld tests done", 3 - parts.missing.count, 3) : nil
        case .muscle:
            return Wording.sarcopeniaShort(s.sarcopenia())
        }
    }
}

/// A result headline with a detail line; `emphasis` draws a bar to the left (no traffic-light colours).
struct ResultLine: View {
    let title: String
    let detail: String
    var emphasis = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(emphasis ? Color.mgInk : Color.uxChecks)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Color.mgInk)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Words for the results (one place, so every screen and the report say the same).
enum Wording {
    static func fallLevel(_ level: String) -> String {
        switch level {
        case "low": return tr("Low risk of falling")
        case "intermediate": return tr("Intermediate risk of falling")
        case "high": return tr("High risk of falling")
        default: return tr("Not finished")
        }
    }

    static func fallAdvice(_ level: String) -> String {
        switch level {
        case "low": return tr("Keep active. Guidelines recommend balance and strength exercise on three or more days a week, and checking again in a year or after any fall.")
        case "intermediate": return tr("Walking or balance is below the guideline range. Guidelines recommend balance and strength training, ideally guided by a physiotherapist, and learning how to prevent falls. Please discuss this with your doctor.")
        case "high": return tr("Guidelines recommend a full falls assessment by a doctor or falls service: medicines, blood pressure, eyesight, feet, home safety and a personal plan. Please make an appointment soon.")
        default: return tr("Answer the remaining questions or do the walking test to finish.")
        }
    }

    static func reason(_ id: String) -> String {
        switch id {
        case "fell": return tr("Fell in the past 12 months")
        case "unsteady": return tr("Feels unsteady when standing or walking")
        case "worried": return tr("Worried about falling")
        case "injury": return tr("A fall caused an injury that needed medical care")
        case "two_or_more": return tr("Two or more falls in 12 months")
        case "could_not_get_up": return tr("Could not get up without help after a fall")
        case "syncope": return tr("Fainted or blacked out when falling")
        case "frail": return tr("Frailty: FRAIL scale 3 or more")
        case "gait.wfg": return tr("Walking speed below 0.8 m/s")
        case "tug.wfg": return tr("Timed Up and Go longer than 15 seconds")
        case "mobility_ok": return tr("Walking test within the guideline range")
        case "no_key_findings": return tr("No falls, no unsteadiness, no worry about falling")
        case "gait_or_tug": return tr("A timed 4-metre walk or Timed Up and Go")
        default: return id
        }
    }

    static func sppbCategory(_ c: String) -> String {
        switch c {
        case "good": return tr("Good lower-body function (10–12)")
        case "moderate": return tr("Moderate (7–9)")
        default: return tr("Limited (0–6): please talk to your doctor")
        }
    }

    /// The muscle-health result in a few words (nil when nothing has been done yet).
    static func sarcopeniaShort(_ r: SarcopeniaResult) -> String? {
        switch r.status {
        case "not_indicated": return tr("No sign of muscle loss")
        case "needs_strength": return tr("A strength test is needed")
        case "screen_positive_strength_ok": return tr("Screen positive, strength normal")
        case "possible": return tr("Possible sarcopenia (AWGS 2019)")
        case "probable": return tr("Probable sarcopenia (EWGSOP2)")
        default: return nil
        }
    }

    static func sarcopeniaTitle(_ framework: String) -> String {
        switch framework {
        case "AWGS": return tr("Muscle health (AWGS 2019)")
        case "AWGS2025": return tr("Muscle health (AWGS 2025)")
        default: return tr("Muscle health (EWGSOP2)")
        }
    }

    static func sarcopeniaSource(_ framework: String) -> String {
        switch framework {
        case "AWGS": return "AWGS2019"
        case "AWGS2025": return "AWGS2025"
        default: return "EWGSOP2"
        }
    }

    static func sarcopeniaStatus(_ r: SarcopeniaResult) -> String {
        if r.framework == "AWGS2025" {
            switch r.status {
            case "not_indicated": return tr("No sign of muscle loss in the screening or the grip strength.")
            case "at_risk": return tr("The screening was positive: at risk of muscle loss (AWGS 2025). Grip strength decides the next step; measure it with a hand dynamometer at a clinic, pharmacy or at home.")
            case "at_risk_strength_ok": return tr("The screening was positive, but grip strength is in the normal range: at risk (AWGS 2025). Keep active and check again in a year, or sooner if things change.")
            case "possible": return tr("Possible sarcopenia (AWGS 2025): grip strength is low for this age and sex. This is not a diagnosis: ask your doctor about confirming it with a muscle-mass measurement.")
            case "not_applicable_age": return tr("AWGS 2025 applies from age 50.")
            default: return tr("Not done yet: the screening questions, calf circumference (or the finger-ring test) and grip strength.")
            }
        }
        switch r.status {
        case "not_indicated": return tr("No sign of muscle loss in the screening questions.")
        case "needs_strength": return tr("The screening suggests checking strength: do the five chair stands (and grip, if you can).")
        case "screen_positive_strength_ok": return tr("The screening questions were positive, but strength is in the normal range. Check again in a year, or sooner if things change.")
        case "possible": return tr("Possible sarcopenia (AWGS 2019). This is not a diagnosis: ask your doctor about confirming it with a muscle-mass measurement.")
        case "probable": return tr("Probable sarcopenia (EWGSOP2). This is not a diagnosis: ask your doctor about confirming it with a muscle-mass measurement.")
        default: return tr("Not done yet")
        }
    }

    static func cutoffMeaning(_ c: Cutoff) -> String {
        switch c.meaning {
        case "fall_risk": return tr("risk of falling")
        case "gait_balance_impairment": return tr("gait or balance problem")
        case "low_physical_performance": return tr("low physical performance")
        case "low_muscle_strength": return tr("low muscle strength")
        case "locomotion_screen_positive": return tr("mobility needs a closer look")
        case "case_finding_positive": return tr("screen positive")
        case "frail": return tr("frail")
        case "prefrail": return tr("pre-frail")
        case "risk_loss_independence": return tr("risk of losing independence")
        case "low_muscle_power": return tr("low muscle power")
        case "possible_sarcopenia": return tr("possible sarcopenia")
        default: return c.meaning
        }
    }

    /// A questionnaire's last result as a short line.
    static func questionnaireLine(_ r: CheckRecord, _ s: CheckSummary?) -> String {
        switch r.kind {
        case .frail:
            guard let f = s?.frail(r) else { return tr("Not finished") }
            return tr("%1$lld of 5 · %2$@", f.points, frailCategory(f.category))
        case .sarcF:
            guard let f = s?.sarcF(r) else { return tr("Not finished") }
            return tr("%1$lld of 10 · %2$@", f.points, f.positive ? tr("screen positive") : tr("screen negative"))
        case .falls:
            return fallLevel(s?.falls().risk.level ?? "incomplete")
        case .tremor:
            return tr("Recorded")
        default:
            return ""
        }
    }

    static func frailCategory(_ c: String) -> String {
        switch c {
        case "frail": return tr("frail")
        case "prefrail": return tr("pre-frail")
        default: return tr("robust")
        }
    }
}
