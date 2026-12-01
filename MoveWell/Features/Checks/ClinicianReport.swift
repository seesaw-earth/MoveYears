// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The report for the doctor: who, when, how each test was done (protocol, helper, walking aid, chair, trial),
// the standard values with every published reference and its source, the age-and-sex averages, changes judged
// against measurement error, the questionnaires, the ability ladder, and the video's experimental estimates kept
// apart. Shared as a PDF, as FHIR R4 Observations (LOINC where a code exists) and as CSV. Nothing is sent by the
// app; the person chooses where it goes.

import SwiftUI
import UIKit

struct ClinicianReportView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var preparing = false
    @State private var includeName = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = CheckSummary(store: store) {
                    ReportDocument(summary: s, abilities: store.abilityEntries, includeName: includeName, width: nil)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.08), radius: 8)
                        .environment(\.colorScheme, .light)
                }
                Toggle(tr("Include the name"), isOn: $includeName)
                if files.isEmpty {
                    Button { prepare() } label: {
                        if preparing { ProgressView() } else {
                            Text(tr("Prepare files to share")).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                        }
                    }
                    .buttonStyle(.uxFilled)
                    .disabled(preparing)
                } else {
                    ShareLink(items: files) {
                        Label(tr("Share the report"), systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.uxFilled)
                    Text(tr("A PDF to read, a FHIR file for electronic records and a CSV table. Videos are not included; share them from Records if the doctor wants to see them."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Report for the doctor"))
        // Wherever it is opened from (Checks, or the trends in Records): the report is the checks' own.
        .uxArea(.checks)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } } }
        .onChange(of: includeName) { _, _ in files = [] }
    }

    @MainActor private func prepare() {
        guard let s = CheckSummary(store: store) else { return }
        preparing = true
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MoveWellReport", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let base = (includeName ? (store.album.person?.name ?? "") + " " : "") + "MoveYears " + day
        var out: [URL] = []
        let pdf = dir.appendingPathComponent(ReportFiles.safe(base) + ".pdf")
        if ReportFiles.writePDF(ReportDocument(summary: s, abilities: store.abilityEntries, includeName: includeName).blocks, to: pdf) { out.append(pdf) }
        let fhir = dir.appendingPathComponent(ReportFiles.safe(base) + ".fhir.json")
        if let data = ReportFiles.fhirBundle(s, includeName: includeName), (try? data.write(to: fhir)) != nil { out.append(fhir) }
        let csv = dir.appendingPathComponent(ReportFiles.safe(base) + ".csv")
        if (try? Data(ReportFiles.csv(s).utf8).write(to: csv)) != nil { out.append(csv) }
        files = out
        preparing = false
    }
}

/// The report at A4 width (what the PDF shows, page by page).
struct ReportDocument: View {
    let summary: CheckSummary
    let abilities: [AbilityEntry]
    var includeName = true
    /// A4 width for the page; nil on screen (the phone's width).
    var width: CGFloat? = 595

    private let kinds: [CheckKind] = [.walk4m, .tug, .tugDual, .chair5, .chair30, .balance, .turn180, .armCurl, .step2min, .sitReach,
                                      .backScratch, .grip, .calf, .tremor] + CheckCatalog.neuroTests

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(blocks.indices, id: \.self) { i in blocks[i] }
        }
        .padding(width == nil ? 16 : 28)
        .frame(width: width, alignment: .leading)
        .foregroundStyle(Color.black)
    }

    /// The report in blocks, top to bottom: the screen shows them in one column; the PDF packs them onto A4 pages
    /// (a block moves to the next page rather than being cut, unless it is longer than a page).
    var blocks: [AnyView] {
        var out: [AnyView] = [AnyView(header), AnyView(Divider()), AnyView(fallsBlock), AnyView(sppbBlock), AnyView(muscleBlock),
                              AnyView(Divider()), AnyView(Text(tr("Tests")).font(.headline))]
        for kind in kinds {
            for r in latestTwo(kind) { out.append(AnyView(testBlock(r))) }
        }
        out.append(AnyView(questionnaireBlock))
        out.append(AnyView(abilitiesBlock))
        out.append(AnyView(Divider()))
        out.append(AnyView(VStack(alignment: .leading, spacing: 4) {
            Text(tr("Values were measured the standard way (timer, count or confirmed hold) by the person or a helper, following CDC STEADI, the SPPB and WS/T 887—2026. Video estimates are experimental and not validated; they are listed for reference only. MoveYears is not a diagnostic device."))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(verbatim: "\(Brand.fullName) · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }))
        return out
    }

    private func latestTwo(_ kind: CheckKind) -> [CheckRecord] {
        Array(summary.records.filter { $0.kind == kind }.suffix(2).reversed())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Movement check report")).font(.title2.weight(.semibold))
            if let p = summary.person {
                Text(([includeName ? p.name : nil, p.age(on: Date()),
                       p.sex.map { $0 == .female ? tr("female") : tr("male") },
                       p.heightCm.map { tr("%@ cm", L10n.number($0, digits: 0)) },
                       p.walkingAid.title].compactMap { $0 }).joined(separator: " · "))
                    .font(.subheadline)
                Text(tr("Reference standards: %@", p.effectiveRegion.title)).font(.caption).foregroundStyle(.secondary)
            }
            Text(tr("Prepared %@", L10n.date(Date(), .long))).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var fallsBlock: some View {
        let f = summary.falls()
        return VStack(alignment: .leading, spacing: 3) {
            Text(tr("Falls risk (World Falls Guidelines 2022 / WS/T 887—2026)")).font(.subheadline.weight(.semibold))
            Text(Wording.fallLevel(f.risk.level) + (f.date.map { " · " + L10n.date($0) } ?? "")).font(.subheadline)
            if !f.risk.reasons.isEmpty {
                Text(f.risk.reasons.map(Wording.reason).joined(separator: "; ")).font(.caption)
            }
        }
    }

    private var sppbBlock: some View {
        let p = summary.sppb()
        return VStack(alignment: .leading, spacing: 3) {
            Text(tr("Short Physical Performance Battery")).font(.subheadline.weight(.semibold))
            if let r = p.result {
                Text(tr("Total %1$lld/12 (balance %2$lld, gait %3$lld, chair %4$lld) · %5$@", r.total, r.balance, r.gait, r.chair, Wording.sppbCategory(r.category_wst888)))
                    .font(.subheadline)
                if !p.oneSession {
                    Text(tr("Put together from separate sittings within 90 days, not one battery.")).font(.caption)
                }
            } else {
                Text(tr("Not complete")).font(.subheadline)
            }
            if let icope = summary.icopePositive() {
                Text(icope ? tr("WHO ICOPE chair-rise screen: positive (> 14 s or unable)") : tr("WHO ICOPE chair-rise screen: negative (≤ 14 s)"))
                    .font(.caption)
            }
        }
    }

    private var muscleBlock: some View {
        let r = summary.sarcopenia()
        return VStack(alignment: .leading, spacing: 3) {
            Text(Wording.sarcopeniaTitle(r.framework)).font(.subheadline.weight(.semibold))
            Text(Wording.sarcopeniaStatus(r)).font(.caption)
            if !r.findings.isEmpty {
                Text(r.findings.map(ProgramResultView.findingText).joined(separator: "; ")).font(.caption2)
            }
            if !r.severity.isEmpty {
                Text(r.severity.map(ProgramResultView.findingText).joined(separator: "; ")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func testBlock(_ r: CheckRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(CheckCatalog.info(r.kind).title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(L10n.date(r.date)).font(.caption)
            }
            Text(CheckCatalog.value(r) ?? ([.tremor, .armDrift, .handMoves, .footMoves].contains(r.kind) ? tr("Recorded") : tr("Not timed"))).font(.subheadline)
            if r.kind == .spiral, let trials = TouchTraceStore.load(r.id)?.spirals, !trials.isEmpty {
                SpiralPair(trials: trials).frame(maxWidth: 320)
            }
            if let lines = ReportFiles.touchText(r) { Text(lines).font(.caption2) }
            if let line = ReportFiles.methodText(r) { Text(line).font(.caption).foregroundStyle(.secondary) }
            if let measure = r.kind.measure, let v = summary.scored(r) {
                let all = summary.cutoffs(measure, on: r.date)
                let hits = all.filter { AssessmentStandards.compare(v, $0.op, $0.value) }.map(\.id)
                if !all.isEmpty {
                    Text(all.map { c in "\(c.framework) \(c.op)\(L10n.number(c.value, digits: c.value < 5 ? 1 : 0))\(hits.contains(c.id) ? " ✓" : "")" }.joined(separator: "  "))
                        .font(.caption2)
                }
                if let c = summary.change(for: r) {
                    Text(tr("Change since %1$@: %2$@ (%3$@)", L10n.date(c.previous.date), L10n.number(c.result.delta, digits: 2), Self.magnitude(c.result.magnitude)))
                        .font(.caption2)
                }
            }
            if let p = summary.stsPower(r) {
                let hits = summary.cutoffs(CheckSummary.powerMeasure(r.kind), on: r.date)
                    .filter { AssessmentStandards.compare(p.relative_wkg, $0.op, $0.value) }
                Text(tr("Sit-to-stand power %1$@ W/kg (%2$@ W)", L10n.number(p.relative_wkg, digits: 2), L10n.number(p.absolute_w, digits: 0))
                     + (hits.isEmpty ? "" : " · " + hits.map { Wording.cutoffMeaning($0) }.joined(separator: ", ")))
                    .font(.caption2)
            }
            if let v = r.video, let est = ReportFiles.videoText(r, v) {
                Text(tr("Video estimate (experimental): %@", est)).font(.caption2).foregroundStyle(.secondary)
            }
            if let obs = r.observations, !obs.isEmpty {
                Text(tr("Observed: %@", obs.map(CheckCatalog.observationTitle).joined(separator: ", "))).font(.caption2)
            }
            if !r.note.isEmpty { Text(r.note).font(.caption2) }
        }
        .padding(.vertical, 2)
    }

    static func magnitude(_ m: String) -> String {
        switch m {
        case "within_error": return tr("within measurement error")
        case "small": return tr("small meaningful change")
        case "substantial": return tr("substantial change")
        default: return tr("beyond the minimal detectable change")
        }
    }

    private var questionnaireBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("Questionnaires")).font(.headline)
            if let r = summary.latest(.frail), let f = summary.frail(r) {
                Text(tr("FRAIL %1$lld/5 (%2$@) · %3$@", f.points, Wording.frailCategory(f.category), L10n.date(r.date))).font(.subheadline)
            }
            if let r = summary.latest(.sarcF), let f = summary.sarcF(r) {
                Text(tr("SARC-F %1$lld/10 (%2$@) · %3$@", f.points, f.positive ? tr("screen positive") : tr("screen negative"), L10n.date(r.date))).font(.subheadline)
            }
            if let r = summary.latest(.falls, scoredOnly: false), let a = r.answers?.falls {
                let yes = ["fell", "unsteady", "worried", "injury", "two_or_more", "could_not_get_up", "syncope"].filter { CheckResultView.answer(a, $0) == true }
                Text(tr("Falls questions · %1$@: %2$@", L10n.date(r.date), yes.isEmpty ? Wording.reason("no_key_findings") : yes.map(Wording.reason).joined(separator: "; ")))
                    .font(.caption)
                if !r.note.isEmpty { Text(r.note).font(.caption) }
            }
        }
    }

    private var abilitiesBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("Abilities")).font(.headline)
            ForEach(AbilityItem.allCases) { item in
                if let e = abilities.filter({ $0.item == item }).max(by: { $0.date < $1.date }) {
                    Text(tr("%1$@: %2$@ (%3$@)", item.title, e.level.title, L10n.date(e.date))).font(.caption)
                }
            }
        }
    }
}

enum ReportFiles {
    static func safe(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        return name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
    }

    static func methodText(_ r: CheckRecord) -> String? {
        if r.kind == .calf, let ring = r.timed?.fingerRing { return CheckCatalog.ringText(ring) }
        guard let c = r.conditions else { return nil }
        var parts = [CheckCatalog.testerTitle(c.tester)]
        if c.unattended == true { parts.append(tr("on your own, on the TV")) }
        if c.inPlace == true { parts.append(tr("standing in place, holding the counter")) }
        if let review = r.timed?.review {
            parts.append(tr("timed from the video, checked by %@", CheckCatalog.reviewerTitle(review.reviewer)))
        } else if c.proposed != nil {
            parts.append(tr("timed from the video: waiting for a check"))
        }
        if [.tug, .tugDual, .walk4m].contains(r.kind) { parts.append(c.walkingAid.title) }
        if let arms = c.chairHasArms { parts.append(arms ? tr("chair with armrests") : tr("chair without armrests")) }
        if c.usedArms == true { parts.append(tr("arms used")) }
        if c.trial > 1 { parts.append(tr("trial %lld", c.trial)) }
        if let side = c.side, let text = CheckCatalog.sideText(r.kind, side) { parts.append(text) }
        if r.kind == .armCurl, let w = c.weightKg { parts.append(tr("%@ kg", L10n.number(w, digits: 1))) }
        if [.chair5, .chair30].contains(r.kind) {
            if let h = c.chairHeightCm { parts.append(tr("seat %@ cm", L10n.number(h, digits: 0))) }
            if let m = c.bodyMassKg { parts.append(tr("body weight %@ kg", L10n.number(m, digits: 1))) }
        }
        if [.sitReach, .backScratch].contains(r.kind), let t = r.timed?.trials, t.count > 1 {
            parts.append(tr("trials %@", t.map(CheckCatalog.signedCm).joined(separator: ", ")))
        }
        if r.kind == .tugDual {
            parts.append(tr("naming animals"))
            if let single = c.singleTaskSeconds { parts.append(tr("ordinary TUG %@", CheckCatalog.seconds(single))) }
            if let cost = r.dualTaskCostPercent { parts.append(tr("dual-task cost %@", L10n.number(cost, digits: 0) + " %")) }
            if let n = r.timed?.animals { parts.append(tr("%lld animals", n)) }
            if let a = r.animalsPer10s { parts.append(tr("%@ animals per 10 s", L10n.number(a, digits: 1))) }
        }
        if r.kind == .turn180, let turns = r.timed?.turns, !turns.isEmpty {
            parts.append(turns.map(CheckCatalog.turnText).joined(separator: "; "))
        }
        if r.kind == .balance, let st = r.timed?.stances, st.contains(where: { Stance(rawValue: $0.stance)?.onOneFoot == true }) {
            parts.append(st.compactMap { h in Stance(rawValue: h.stance).map { tr("%1$@ %2$@", $0.title, CheckCatalog.seconds(h.seconds)) } }
                .joined(separator: ", "))
        }
        if r.kind == .tandemWalk, let crossed = c.armsCrossed { parts.append(crossed ? tr("arms crossed") : tr("arms by the sides")) }
        if r.kind == .heelToeWalk, let t = r.timed {
            if let n = t.toeSteps, n < 10 { parts.append(tr("on the toes: %@ first", CheckCatalog.droppedText(t.toeDropped))) }
            if let n = t.heelSteps, n < 10 { parts.append(tr("on the heels: %@ first", CheckCatalog.droppedText(t.heelDropped))) }
        }
        if [.tandemWalk, .heelToeWalk].contains(r.kind), r.timed?.heldOn == true { parts.append(tr("held on or was steadied")) }
        if let hand = c.writingHand { parts.append(hand == "left" ? tr("writes with the left hand") : tr("writes with the right hand")) }
        if r.kind.isTouch {
            parts.append(tr("measured by the phone’s screen"))
        } else if [.tremor, .armDrift, .handMoves, .footMoves].contains(r.kind) {
            parts.append(tr("recorded for the doctor"))
        } else if [.tandemWalk, .heelToeWalk].contains(r.kind) {
            parts.append(r.timed?.tandemSteps != nil || r.timed?.toeSteps != nil ? tr("counted by the helper") : tr("not counted"))
        } else {
            parts.append(r.timed?.seconds != nil || r.timed?.count != nil || r.timed?.stances != nil || r.timed?.value != nil
                         || r.timed?.turns != nil
                         ? tr("standard method") : tr("not timed"))
        }
        return parts.joined(separator: " · ")
    }

    /// The touchscreen tests' measurements, one line per hand.
    static func touchText(_ r: CheckRecord) -> String? {
        guard let t = r.touch else { return nil }
        var lines: [String] = []
        for side in ["right", "left"] {
            let hand = side == "left" ? tr("Left hand") : tr("Right hand")
            if let x = t.taps?[side] {
                var parts: [String] = []
                if let n = x.taps { parts.append(tr("%lld taps", n)) }
                if let h = x.hits, let n = x.taps { parts.append(tr("%1$lld of %2$lld on target", h, n)) }
                if let e = x.alternation_errors, e > 0 { parts.append(tr("%lld times the same circle twice", e)) }
                if let iv = x.interval_ms { parts.append(tr("%@ ms between taps", L10n.number(iv, digits: 0))) }
                if let cv = x.interval_cv { parts.append(tr("rhythm variation %@", L10n.percent(cv))) }
                if let d = x.dwell_ms { parts.append(tr("finger down %@ ms", L10n.number(d, digits: 0))) }
                if let ch = x.change_pct { parts.append(tr("last 10 s against the first %@", TouchResultSection.signedPercent(ch))) }
                lines.append(hand + ": " + parts.joined(separator: ", "))
            }
            if let x = t.spirals?[side] {
                var parts: [String] = []
                if let d = x.duration_s { parts.append(CheckCatalog.seconds(d)) }
                if let e = x.error_mm { parts.append(tr("about %@ mm from the line", L10n.number(e, digits: 1))) }
                if x.wobble_rhythmic == true, let hz = x.wobble_hz {
                    parts.append(tr("regular shake %1$@ Hz, about %2$@ mm", L10n.number(hz, digits: 1), L10n.number(x.wobble_mm ?? 0, digits: 1)))
                } else {
                    parts.append(tr("no clear regular shake"))
                }
                lines.append(hand + ": " + parts.joined(separator: ", "))
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func videoText(_ r: CheckRecord, _ v: VideoEstimates) -> String? {
        switch r.kind {
        case .armDrift:
            guard let a = v.armExam else { return nil }
            var parts: [String] = []
            for side in ["right", "left"] {
                let name = side == "left" ? tr("left") : tr("right")
                if let d = a.drift[side], let cm = d.drop_cm {
                    parts.append(tr("%1$@ arm sank %2$@ cm", name, L10n.number(cm, digits: 1))
                                 + (d.pronation_deg.map { " · " + tr("palm turned %@°", L10n.number($0, digits: 0)) } ?? ""))
                }
                if let f = a.finger_nose[side], let n = f.touches {
                    parts.append(tr("%1$@ finger to nose: %2$lld touches", name, n) + (f.jitter_mm.map { " · " + tr("wobble %@ mm", L10n.number($0, digits: 0)) } ?? ""))
                }
            }
            return parts.isEmpty ? nil : parts.joined(separator: "; ")
        case .handMoves, .footMoves:
            guard let e = r.kind == .handMoves ? v.hands : v.feet else { return nil }
            let parts = e.tasks.compactMap { c in NeuroEstimateRows.cycleText(c).map { NeuroEstimateRows.taskTitle(c.task ?? "", c.side ?? "") + ": " + $0 } }
            return parts.isEmpty ? nil : parts.joined(separator: "; ")
        case .tandemWalk:
            guard let t = v.tandem, let n = t.steps else { return nil }
            var parts = [tr("%lld steps", n)]
            if let c = t.close_steps { parts.append(tr("%lld in line, heel near toe", c)) }
            if let g = t.gap_cm { parts.append(tr("gap %@ cm", L10n.number(g, digits: 0))) }
            if let ss = t.side_steps, ss > 0 { parts.append(tr("%lld steps to the side", ss)) }
            return parts.joined(separator: " · ")
        case .heelToeWalk:
            guard let h = v.heelToe else { return nil }
            let parts = h.tasks.compactMap { task -> String? in
                guard task.left_cm != nil || task.right_cm != nil else { return nil }
                let pair = tr("%1$@ / %2$@ cm", task.left_cm.map { L10n.number($0, digits: 1) } ?? "—", task.right_cm.map { L10n.number($0, digits: 1) } ?? "—")
                return (task.task == "toe_walk" ? tr("heels up, left / right") : tr("forefeet up, left / right")) + " " + pair
            }
            return parts.isEmpty ? nil : parts.joined(separator: "; ")
        case .tug, .tugDual:
            guard let t = v.tug, let total = t.time_s else { return nil }
            var s = CheckCatalog.seconds(total)
            if let turn = t.turn_s { s += " · " + tr("turn %@", CheckCatalog.seconds(turn)) }
            if let n = t.turn_steps { s += " · " + tr("%lld steps in the turn", n) }
            if let c = t.cadence_spm { s += " · " + tr("%@ steps/min", L10n.number(c, digits: 0)) }
            if let a = t.arm_swing_near_cm {
                s += " · " + tr("arm swing %1$@ / %2$@ cm", L10n.number(a.left, digits: 0), L10n.number(a.right, digits: 0))
                    + (t.arm_swing_asymmetry_pct.map { " (" + tr("asymmetry %@", L10n.percent($0 / 100)) + ")" } ?? "")
            }
            return s
        case .chair5: return v.chair?.time_s.map(CheckCatalog.seconds)
        case .chair30: return v.chair?.count.map { tr("%lld stands", $0) }
        case .walk4m:
            guard let w = v.walk else { return nil }
            var parts: [String] = []
            if let t = w.time_s { parts.append(CheckCatalog.seconds(t)) }
            if let sp = w.steady_speed_mps { parts.append(tr("steady %@", CheckCatalog.speed(sp))) }
            if let c = w.cadence_spm { parts.append(tr("%@ steps/min", L10n.number(c, digits: 0))) }
            if let a = w.arm_swing_cm {
                parts.append(tr("arm swing %1$@ / %2$@ cm", L10n.number(a.left, digits: 0), L10n.number(a.right, digits: 0))
                             + (w.arm_swing_asymmetry_pct.map { " (" + tr("asymmetry %@", L10n.percent($0 / 100)) + ")" } ?? ""))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .balance:
            guard let b = v.balance, !b.isEmpty else { return nil }
            return b.compactMap { e in e.sway_rms.map { tr("%1$@ sway %2$@ cm", e.stance, L10n.number($0, digits: 1)) } }.joined(separator: "; ")
        case .armCurl: return v.armCurl?.count.map { tr("%lld curls", $0) }
        case .step2min: return v.step?.count.map { tr("%lld steps", $0) }
        case .sitReach: return v.sitReach?.reach_cm.map(CheckCatalog.signedCm)
        case .backScratch: return v.backScratch?.score_cm.map(CheckCatalog.signedCm)
        case .turn180:
            guard let turns = v.turn?.turns.filter({ $0.steps != nil }), !turns.isEmpty else { return nil }
            return turns.map { t in CheckCatalog.turnText(TurnTrial(direction: t.direction ?? "right", steps: t.steps, seconds: t.from_cue_s)) }
                .joined(separator: "; ")
        case .tremor:
            guard let t = v.tremor else { return nil }
            return ["left", "right"].compactMap { side -> String? in
                guard let s = t.sides[side], s.rhythmic == true, let f = s.frequency_hz else { return nil }
                return (side == "left" ? tr("left") : tr("right")) + " " + tr("%@ Hz", L10n.number(f, digits: 1))
            }.joined(separator: ", ")
        default: return nil
        }
    }

    /// Writes the blocks onto A4 pages (595 × 842 pt) with 36 pt margins and a page number at the foot. A block that
    /// does not fit in the rest of a page starts the next one; a block longer than a page continues across pages.
    @MainActor static func writePDF(_ blocks: [AnyView], to url: URL) -> Bool {
        let page = CGSize(width: 595, height: 842)
        let margin: CGFloat = 36, gap: CGFloat = 10, footer: CGFloat = 22
        let bottom = margin + footer
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
        var y = margin                  // distance from the top of the page to the next block
        var number = 0
        func newPage() {
            if number > 0 { ctx.endPDFPage() }
            number += 1
            ctx.beginPDFPage(nil)
            let foot = ImageRenderer(content: Text(verbatim: "\(Brand.name) · \(number)")
                .font(.caption2).foregroundStyle(Color.gray).environment(\.colorScheme, .light))
            foot.render { size, draw in
                ctx.saveGState()
                ctx.translateBy(x: (page.width - size.width) / 2, y: margin)
                draw(ctx)
                ctx.restoreGState()
            }
            y = margin
        }
        newPage()
        for block in blocks {
            let renderer = ImageRenderer(content: block
                .frame(width: page.width - 2 * margin, alignment: .leading)
                .foregroundStyle(Color.black)
                .environment(\.colorScheme, .light))
            renderer.render { size, draw in
                let usable = page.height - margin - bottom
                if y > margin, y + size.height > page.height - bottom, size.height <= usable { newPage() }
                var done: CGFloat = 0
                while true {
                    let room = page.height - bottom - y
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: 0, y: bottom, width: page.width, height: room))
                    ctx.translateBy(x: margin, y: page.height - y - size.height + done)
                    draw(ctx)
                    ctx.restoreGState()
                    if size.height - done <= room { y += size.height - done + gap; break }
                    done += room
                    newPage()
                }
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return true
    }

    /// FHIR R4 collection Bundle of Observations. LOINC codes where one exists (standards.json "codes"); MoveWell's
    /// own code system otherwise. Video estimates go into a note, never into the value.
    static func fhirBundle(_ s: CheckSummary, includeName: Bool) -> Data? {
        let iso = ISO8601DateFormatter()
        var entries: [[String: Any]] = []
        func extra(_ r: CheckRecord, _ key: String, _ value: Double, integer: Bool = false) {
            guard let c = s.std.codes[key] else { return }
            var o: [String: Any] = [
                "resourceType": "Observation",
                "status": "final",
                "category": [["coding": [["system": "http://terminology.hl7.org/CodeSystem/observation-category", "code": "exam"]]]],
                "code": ["coding": [["system": c.system, "code": c.code, "display": c.display]], "text": c.display],
                "effectiveDateTime": iso.string(from: r.date),
                "device": ["display": "MoveYears (iPhone)"],
            ]
            if includeName, let name = s.person?.name { o["subject"] = ["display": name] }
            if integer {
                o["valueInteger"] = Int(value.rounded())
            } else {
                o["valueQuantity"] = ["value": (value * 100).rounded() / 100, "unit": c.unit, "system": "http://unitsofmeasure.org", "code": c.unit]
            }
            if let m = methodText(r) { o["method"] = ["text": m + " · " + (r.conditions?.protocolVersion ?? "")] }
            entries.append(["fullUrl": "urn:uuid:\(UUID().uuidString.lowercased())", "resource": o])
        }
        for r in s.records where r.timed?.unable != true {
            // Values recorded for the clinician beside (or instead of) a scored one.
            switch r.kind {
            case .chair5, .chair30:
                if let p = s.stsPower(r) { extra(r, CheckSummary.powerMeasure(r.kind), p.relative_wkg) }
            case .tugDual:
                if let cost = r.dualTaskCostPercent { extra(r, "tug_dual_cost_pct", cost) }
                if let n = r.timed?.animals { extra(r, "tug_dual_animals", Double(n), integer: true) }
            case .tandemWalk:
                if let n = r.timed?.tandemSteps { extra(r, "tandem_walk_correct_steps", Double(n), integer: true) }
            case .heelToeWalk:
                if let n = r.timed?.toeSteps { extra(r, "toe_walk_steps", Double(n), integer: true) }
                if let n = r.timed?.heelSteps { extra(r, "heel_walk_steps", Double(n), integer: true) }
            case .screenTap:
                for side in ["right", "left"] {
                    if let n = r.touch?.taps?[side]?.taps { extra(r, "screen_taps_\(side)_30s", Double(n), integer: true) }
                }
            case .turn180:
                for t in r.timed?.turns ?? [] {
                    let way = t.direction == "left" ? "left" : "right"
                    if let n = t.steps { extra(r, "turn180_\(way)_steps", Double(n), integer: true) }
                    if let sec = t.seconds { extra(r, "turn180_\(way)_s", sec) }
                }
            case .balance:
                for h in r.timed?.stances ?? [] {
                    guard let stance = Stance(rawValue: h.stance) else { continue }
                    switch stance {
                    case .tandem: extra(r, "tandem_hold_s", h.seconds)
                    case .singleLegRight: extra(r, "single_leg_right_hold_s", h.seconds)
                    case .singleLegLeft: extra(r, "single_leg_left_hold_s", h.seconds)
                    case .singleLeg: extra(r, "single_leg_hold_s", h.seconds)
                    default: break
                    }
                }
            default: break
            }
        }
        for r in s.records {
            guard let measure = r.kind.measure, let value = s.scored(r) else { continue }
            let codeKey = r.kind == .chair30 && r.conditions?.usedArms == true ? "chair30_arms_count" : measure
            guard let code = s.std.codes[codeKey] else { continue }
            var obs: [String: Any] = [
                "resourceType": "Observation",
                "status": "final",
                "category": [["coding": [["system": "http://terminology.hl7.org/CodeSystem/observation-category",
                                          "code": r.kind.isQuestionnaire ? "survey" : "exam"]]]],
                "code": ["coding": [["system": code.system, "code": code.code, "display": code.display]],
                         "text": CheckCatalog.info(r.kind).title],
                "effectiveDateTime": iso.string(from: r.date),
                "device": ["display": "MoveYears (iPhone)"],
            ]
            if includeName, let name = s.person?.name { obs["subject"] = ["display": name] }
            if r.kind.isQuestionnaire || r.kind == .balance {
                obs["valueInteger"] = Int(value.rounded())
            } else {
                obs["valueQuantity"] = ["value": (value * 100).rounded() / 100, "unit": code.unit,
                                        "system": "http://unitsofmeasure.org", "code": code.unit]
            }
            if let m = methodText(r) { obs["method"] = ["text": m + " · " + (r.conditions?.protocolVersion ?? "")] }
            var notes: [[String: String]] = []
            if let v = r.video, let t = videoText(r, v) { notes.append(["text": "Video estimate (experimental, not validated): " + t]) }
            if !r.note.isEmpty { notes.append(["text": r.note]) }
            if !notes.isEmpty { obs["note"] = notes }
            entries.append(["fullUrl": "urn:uuid:\(r.id.uuidString.lowercased())", "resource": obs])
            // The 4 m walk also as its time (LOINC 66255-1).
            if r.kind == .walk4m, let t = r.timed?.seconds, let c = s.std.codes["gait4m_time_s"] {
                var o2 = obs
                o2["code"] = ["coding": [["system": c.system, "code": c.code, "display": c.display]], "text": c.display]
                o2["valueQuantity"] = ["value": t, "unit": "s", "system": "http://unitsofmeasure.org", "code": "s"]
                entries.append(["fullUrl": "urn:uuid:\(UUID().uuidString.lowercased())", "resource": o2])
            }
        }
        let bundle: [String: Any] = ["resourceType": "Bundle", "type": "collection", "timestamp": iso.string(from: Date()), "entry": entries]
        return try? JSONSerialization.data(withJSONObject: bundle, options: [.prettyPrinted, .sortedKeys])
    }

    static func csv(_ s: CheckSummary) -> String {
        func q(_ x: String) -> String { "\"" + x.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = ["date,test,value,unit,method,video_estimate_experimental,note"]
        let iso = ISO8601DateFormatter()
        for r in s.records {
            let unit = r.kind.measure.flatMap { s.std.codes[$0]?.unit } ?? ""
            let value = s.scored(r).map { String(format: "%.2f", $0) } ?? (r.timed?.unable == true ? "unable" : "")
            let video = r.video.flatMap { videoText(r, $0) } ?? ""
            lines.append([iso.string(from: r.date), r.kind.rawValue, value, unit, methodText(r) ?? "", video, r.note].map(q).joined(separator: ","))
            if let p = s.stsPower(r) {
                let key = CheckSummary.powerMeasure(r.kind)
                lines.append([iso.string(from: r.date), key, String(format: "%.2f", p.relative_wkg), s.std.codes[key]?.unit ?? "W/kg",
                              "Alcazar equation from the result, body weight, height and seat height", "", ""].map(q).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
