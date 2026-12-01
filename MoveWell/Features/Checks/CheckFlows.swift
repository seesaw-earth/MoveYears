// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The guided checks, step by step, and a single test or questionnaire on its own.
//   falls  – WFG 2022 / WS/T 887: the falls questions; if any answer is yes, the FRAIL questions; unless the risk
//            is already high, a timed 4-metre walk (or the TUG); then the risk level.
//   sppb   – standing balance, two 4-metre walks (the faster counts), five chair stands; then the SPPB score,
//            WHO ICOPE's screen and STEADI's balance line.
//   muscle – SARC-F, calf circumference (optional), five chair stands (unless done in the past 90 days), grip
//            (optional); then AWGS 2019 or EWGSOP2 case finding.

import SwiftUI

enum FlowStep: Hashable {
    case questions(CheckKind)
    case entry(CheckKind)
    case test(CheckKind, trial: Int, of: Int)
    case result
}

struct CheckFlowView: View {
    let program: CheckProgram
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var steps: [FlowStep] = []
    @State private var index = 0
    @State private var started = Date()
    /// This guided check is one session: its trials carry the ID, and its result uses only them.
    @State private var sessionID = UUID()

    var body: some View {
        Group {
            if index < steps.count { stepView(steps[index]).id(index) } else { ProgressView() }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if index < steps.count, case .result = steps[index] {
                    EmptyView()
                } else if index < steps.count, case .test = steps[index] {
                    EmptyView()                       // the test screen has its own Cancel
                } else {
                    Button(tr("Close")) { dismiss() }
                }
            }
            ToolbarItem(placement: .principal) {
                if steps.count > 1, index < steps.count - 1 {
                    Text(tr("Step %1$lld of %2$lld", index + 1, steps.count - 1)).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { if steps.isEmpty { steps = initialSteps() } }
    }

    private func initialSteps() -> [FlowStep] {
        switch program {
        case .falls:
            return [.questions(.falls), .result]
        case .sppb:
            return [.test(.balance, trial: 1, of: 1), .test(.walk4m, trial: 1, of: 2), .test(.walk4m, trial: 2, of: 2),
                    .test(.chair5, trial: 1, of: 1), .result]
        case .muscle:
            var s: [FlowStep] = [.questions(.sarcF), .entry(.calf)]
            let recentChair = store.checks.contains { $0.kind == .chair5 && Date().timeIntervalSince($0.date) < CheckSummary.combineWindow && $0.timed?.seconds != nil }
            if !recentChair { s.append(.test(.chair5, trial: 1, of: 1)) }
            s += [.entry(.grip), .result]
            return s
        }
    }

    /// After a step: the falls pathway decides what comes next from the answers so far.
    private func advance() {
        if program == .falls, let s = CheckSummary(store: store) {
            let risk = s.falls().risk
            var next: [FlowStep] = Array(steps.prefix(index + 1))
            if risk.level == "incomplete" {
                if risk.missing.contains("frail"), !next.contains(.questions(.frail)) { next.append(.questions(.frail)) }
                else if risk.missing.contains("gait_or_tug"), !next.contains(.test(.walk4m, trial: 1, of: 2)) {
                    next += [.test(.walk4m, trial: 1, of: 2), .test(.walk4m, trial: 2, of: 2)]
                }
            }
            if next.last != .result {
                // Remaining planned steps (e.g. the second walk) stay, then the result.
                let rest = steps.dropFirst(index + 1).filter { $0 != .result && !next.contains($0) }
                next += rest
                next.append(.result)
            }
            steps = next
        }
        withAnimation { index += 1 }
    }

    @ViewBuilder private func stepView(_ step: FlowStep) -> some View {
        switch step {
        case .questions(.falls): FallsQuestionsView { _ in advance() }
        case .questions(.frail): FrailView { _ in advance() }
        case .questions(.sarcF): SarcFView { _ in advance() }
        case .questions: EmptyView()
        case .entry(let kind):
            MeasurementEntryView(kind: kind) { _ in advance() }
                .toolbar {
                    ToolbarItem(placement: .bottomBar) {
                        Button(tr("Skip this step")) { advance() }
                    }
                }
        case .test(let kind, let trial, let of):
            TestRunView(kind: kind, trialNote: of > 1 ? tr("Walk %1$lld of %2$lld", trial, of) : nil, trial: trial, sessionID: sessionID) { record in
                if record == nil && trial == 1 && (program != .falls) {
                    // Cancelled or stopped for safety: the program ends with what was done.
                    steps = Array(steps.prefix(index)) + [.result]
                    return
                }
                if record == nil, case .test(.walk4m, 1, _) = step {
                    steps.removeAll { $0 == .test(.walk4m, trial: 2, of: 2) }
                }
                advance()
            }
        case .result:
            ProgramResultView(program: program, since: started, session: sessionID) { dismiss() }
        }
    }
}

/// What a guided check adds up to.
struct ProgramResultView: View {
    let program: CheckProgram
    let since: Date
    /// The guided check's session: its SPPB is the battery done in it, not filled in from other days.
    var session: UUID? = nil
    var done: () -> Void
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        Group {
            if let s = CheckSummary(store: store) {
                List {
                    switch program {
                    case .falls: FallsRiskSection(result: s.falls())
                    case .sppb: sppbSection(s)
                    case .muscle: muscleSection(s)
                    }
                    Section(tr("Saved today")) {
                        ForEach(s.records.filter { $0.date >= since.addingTimeInterval(-5) }) { r in
                            NavigationLink { CheckResultView(recordID: r.id) } label: {
                                LabeledContent(CheckCatalog.info(r.kind).title, value: CheckCatalog.value(r) ?? Wording.questionnaireLine(r, s))
                            }
                        }
                    }
                    Section {
                        Text(tr("MoveYears compares results with published guidelines. It does not diagnose and does not replace your doctor."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(program.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { done() } } }
    }

    @ViewBuilder private func sppbSection(_ s: CheckSummary) -> some View {
        let parts = s.sppb(session: session)
        Section {
            if let r = parts.result {
                ResultLine(title: tr("SPPB %lld of 12", r.total), detail: Wording.sppbCategory(r.category_wst888), emphasis: r.total <= 6)
                LabeledContent(tr("Balance"), value: tr("%lld of 4", r.balance))
                LabeledContent(tr("4-metre walk"), value: tr("%lld of 4", r.gait))
                LabeledContent(tr("Five chair stands"), value: tr("%lld of 4", r.chair))
                if r.low_awgs { Text(tr("At or below 9: low physical performance by AWGS 2019.")).font(.subheadline) }
                if r.low_ewgsop2 { Text(tr("At or below 8: low physical performance by EWGSOP2.")).font(.subheadline) }
                HStack(spacing: 6) { SourceChip(id: "SPPB"); SourceChip(id: "WST888") }
                if !parts.oneSession {
                    Text(tr("Put together from separate sittings within 90 days, not one battery.")).font(.footnote).foregroundStyle(.secondary)
                }
            } else if session != nil {
                Text(tr("This check did not complete the SPPB: %@ missing. Results from other days are not mixed in.", parts.missing.map { CheckCatalog.info($0).title }.joined(separator: ", ")))
            } else {
                Text(tr("The SPPB needs all three tests within 90 days: %@.", parts.missing.map { CheckCatalog.info($0).title }.joined(separator: ", ")))
            }
        } header: { Text(tr("Short Physical Performance Battery")) }
        if let icope = s.icopePositive() {
            Section {
                Text(icope ? tr("Five chair stands took more than 14 seconds or were not possible: WHO ICOPE advises a fuller mobility assessment, which the SPPB above is.")
                           : tr("Five chair stands within 14 seconds: WHO ICOPE’s mobility screen is clear."))
                SourceChip(id: "ICOPE")
            } header: { Text(tr("WHO ICOPE mobility screen")) }
        }
    }

    @ViewBuilder private func muscleSection(_ s: CheckSummary) -> some View {
        let r = s.sarcopenia()
        Section {
            Text(Wording.sarcopeniaStatus(r)).font(.body)
            ForEach(r.findings, id: \.self) { Text(Self.findingText($0)).font(.subheadline) }
            if r.framework == "AWGS2025" && !r.severity.isEmpty {
                Text(tr("Physical performance (an outcome in AWGS 2025, not part of the diagnosis):")).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(r.severity, id: \.self) { Text(Self.findingText($0)).font(.subheadline).foregroundStyle(.secondary) }
            SourceChip(id: Wording.sarcopeniaSource(r.framework))
        } header: {
            Text(Wording.sarcopeniaTitle(r.framework))
        } footer: {
            Text(tr("Sarcopenia can only be confirmed with a measurement of muscle mass (DXA or bioimpedance) at a clinic. Strength and walking speed often improve with resistance exercise and enough protein; ask your doctor what suits you."))
        }
    }

    static func findingText(_ id: String) -> String {
        switch id {
        case "sarcf": return tr("SARC-F 4 or more")
        case "calf": return tr("Calf circumference below the AWGS cut-off")
        case "sarccalf": return tr("SARC-CalF 11 or more")
        case "grip.awgs", "grip.ewgsop2": return tr("Grip strength below the cut-off")
        case "chair5.awgs": return tr("Five chair stands took 12 seconds or more")
        case "chair5.ewgsop2": return tr("Five chair stands took more than 15 seconds")
        case "gait.awgs": return tr("Walking speed below 1.0 m/s")
        case "gait.ewgsop2": return tr("Walking speed 0.8 m/s or slower")
        case "sppb.awgs": return tr("SPPB 9 or below")
        case "sppb.ewgsop2": return tr("SPPB 8 or below")
        case "tug.ewgsop2": return tr("Timed Up and Go 20 seconds or more")
        case "finger_ring": return tr("Finger-ring test: the calf is smaller than the ring")
        case "grip.awgs2025": return tr("Grip strength below the AWGS 2025 cut-off for 65 and over")
        case "grip.awgs2025.mid": return tr("Grip strength below the AWGS 2025 cut-off for 50 to 64")
        case "gait.awgs2025": return tr("Walking speed below 1.0 m/s")
        case "gait.awgs2025.mid": return tr("Walking speed below 1.2 m/s")
        case "chair5.awgs2025": return tr("Five chair stands took 12 seconds or more")
        case "chair5.awgs2025.mid": return tr("Five chair stands took 10 seconds or more")
        case "sppb.awgs2025": return tr("SPPB 9 or below")
        default: return id
        }
    }
}

/// One test or questionnaire on its own, then its result. `importing`: a test from a video chosen in Photos
/// instead of one recorded now.
struct SingleCheckView: View {
    let kind: CheckKind
    var importing = false
    /// The trial number on the day (2 when the test was already done today).
    var trial = 1
    @EnvironmentObject private var store: LocalStore
    /// This test and its "Do it again" trials are one session.
    @State private var sessionID = UUID()
    @Environment(\.dismiss) private var dismiss
    @State private var saved: UUID?
    /// Set by "Do it again" on the result: the next trial is recorded now.
    @State private var again: Int?

    var body: some View {
        Group {
            if let saved {
                CheckResultView(recordID: saved, onDone: { dismiss() }, onAgain: againAction(saved))
            } else if kind.isTouch {
                TouchTestView(kind: kind, trial: again ?? trial, sessionID: sessionID) { r in finish(r) }
                    .id(again ?? trial)
            } else if kind.isTest && importing && again == nil {
                ImportTestView(kind: kind) { r in finish(r) }
            } else if kind.isTest {
                TestRunView(kind: kind, trialNote: again.map { tr("Trial %lld", $0) }, trial: again ?? trial, sessionID: sessionID) { r in finish(r) }
                    .id(again ?? trial)
            } else {
                Group {
                    switch kind {
                    case .falls: FallsQuestionsView { finish($0) }
                    case .frail: FrailView { finish($0) }
                    case .sarcF: SarcFView { finish($0) }
                    default: MeasurementEntryView(kind: kind) { finish($0) }
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            }
        }
    }

    private func finish(_ r: CheckRecord?) {
        if let r { saved = r.id } else { dismiss() }
    }

    /// "Do it again" for a video test (not the tremor recording, which is filmed once).
    private func againAction(_ id: UUID) -> (() -> Void)? {
        guard kind.isTest, kind != .tremor else { return nil }
        return { doAgain(after: id) }
    }

    /// The same test once more, as the day's next trial (the 4 m walk's second walk, or a test that went wrong).
    private func doAgain(after id: UUID) {
        let day = store.check(id)?.date ?? Date()
        let doneToday = store.checks(of: kind).filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.count
        again = max(doneToday, 1) + 1
        saved = nil
    }
}
