// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What a result means, in plain words and with sources: the value measured the standard way, every published
// reference line for that measure (with whether the value reaches it), the age-and-sex average as background,
// the change since last time judged against measurement error, and the video's experimental estimate compared
// with the timed value. No traffic-light colours: a mark and words, and the source one tap away.

import SwiftUI

/// A source's short name; a tap shows the citation and opens the link.
struct SourceChip: View {
    let id: String
    @State private var open = false

    static func name(_ id: String) -> String {
        switch id {
        case "WFG2022": return "World Falls Guidelines 2022"
        case "WST887": return "WS/T 887—2026"
        case "WST888": return "WS/T 888—2026"
        case "STEADI_TUG", "STEADI_30CST", "STEADI_4STAGE": return "CDC STEADI"
        case "SPPB": return "SPPB"
        case "EWGSOP2": return "EWGSOP2"
        case "AWGS2019": return "AWGS 2019"
        case "ICOPE": return "WHO ICOPE"
        case "FRAIL": return "FRAIL"
        case "SARCF": return "SARC-F"
        case "BOHANNON2006_TUG": return "Bohannon 2006"
        case "BOHANNON2011_GAIT": return "Bohannon 2011"
        case "PERERA2006": return "Perera 2006"
        case "CLSA_MDC": return "CLSA 2021"
        case "GILL2022_30CST": return "Gill 2022"
        case "WHO_PA2020": return "WHO 2020"
        case "SFT_NORMS": return "Rikli & Jones 1999"
        case "SFT_RISK": return "Senior Fitness Test"
        case "ZHAO2021": return "Zhao 2021"
        case "ALCAZAR2018": return "Alcazar 2018"
        case "ALCAZAR2020": return "Alcazar 2020"
        case "ALCAZAR2021": return "Alcazar 2021"
        case "BALTASAR2021": return "Baltasar-Fernández 2021"
        case "AWGS2025": return "AWGS 2025"
        case "BI2026_AWGS": return "Bi 2026"
        case "TANAKA2018_RING": return "Tanaka 2018"
        case "AHMAN2020_TUGDT": return "Åhman 2020"
        case "GAMERMAN2019_TURN180": return "TURN 180"
        default: return id
        }
    }

    var body: some View {
        Button { open = true } label: {
            Text(verbatim: Self.name(id))
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.uxChecksSoft))
                .foregroundStyle(Color.uxOnChecksSoft)
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Shows the source"))
        .sheet(isPresented: $open) {
            NavigationStack {
                List {
                    if let s = AssessmentStandards.bundled?.sources[id] {
                        Section { Text(verbatim: s.cite).font(.body) }
                        Section(tr("What it says")) { Text(verbatim: s.basis).font(.subheadline) }
                        if let url = URL(string: s.url) { Link(tr("Open the source"), destination: url) }
                    }
                }
                .navigationTitle(Text(verbatim: Self.name(id)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr("Done")) { open = false } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// Reference lines (one measure's, for this person) with the value placed against each.
struct ReferenceList: View {
    let lines: [Cutoff]
    let value: Double
    let unit: (Double) -> String

    private func opText(_ op: String) -> String {
        switch op {
        case "<": return tr("below")
        case "<=": return tr("at or below")
        case ">": return tr("above")
        default: return tr("at or above")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines) { c in
                let hit = AssessmentStandards.compare(value, c.op, c.value)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: hit ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(hit ? Color.mgInk : Color.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("%1$@ %2$@: %3$@", opText(c.op), unit(c.value), Wording.cutoffMeaning(c)))
                            .font(.body)
                        HStack(spacing: 6) {
                            ForEach(c.sources, id: \.self) { SourceChip(id: $0) }
                        }
                        if let note = c.note { Text(verbatim: note).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(hit ? tr("Reached") : tr("Not reached"))
            }
        }
    }
}

/// A result's value with its statuses beside it, stacked when there is no room (UX roadmap 1.1). Text-style sizes,
/// so the number follows the person's text size.
struct ResultValueRow: View {
    let value: String?
    let statuses: [CheckResultStatus]

    var body: some View {
        if value != nil || !statuses.isEmpty {
            AdaptiveActionLayout(spacing: UXSpace.s) {
                if let value {
                    Text(value)
                        .font(Font.system(.largeTitle, design: .rounded).weight(.semibold))
                        .foregroundStyle(Color.uxText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(statuses, id: \.self) { UXStatusBadge(status: $0.ux) }
            }
        }
    }
}

extension CheckResultStatus {
    var ux: UXStatus {
        switch self {
        case .interrupted: return UXStatus(text: tr("Interrupted: not counted"), systemImage: "exclamationmark.triangle", tone: .caution)
        case .stopped: return UXStatus(text: tr("Stopped: not counted"), systemImage: "stop.circle", tone: .caution)
        case .timingNeedsReview: return UXStatus(text: tr("Timing needs review"), systemImage: "hourglass", tone: .caution)
        case .videoEstimate: return UXStatus(text: tr("Video estimate · experimental"), systemImage: "video", tone: .caution)
        case .armsUsed: return UXStatus(text: tr("Arms used: not compared"), systemImage: "hand.raised", tone: .neutral)
        }
    }
}

struct CheckResultView: View {
    let recordID: UUID
    var onDone: (() -> Void)?
    /// "Do it again": the same test as the day's next trial (offered right after a test).
    var onAgain: (() -> Void)?
    @EnvironmentObject private var store: LocalStore
    @State private var confirmDelete = false
    /// Notifications were offered here once (yes or no); the processing panel has the switch.
    @State private var notifyAnswered = AnalysisNotifier.asked

    var body: some View {
        Group {
            if let r = store.check(recordID), let s = CheckSummary(store: store) {
                content(r, s)
            } else {
                ContentUnavailableView(tr("Result unavailable"), systemImage: "doc")
            }
        }
        .navigationTitle(store.check(recordID).map { CheckCatalog.info($0.kind).title } ?? tr("Result"))
        // A result is a check's, also when it is opened from a video in Records.
        .uxArea(.checks)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onDone { ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { onDone() } } }
        }
        .onAppear {
            Perf.event("UX destination visible")
            store.markSeen(recordID)
        }
        .onChange(of: store.newVideoResults) { _, ids in if ids.contains(recordID) { store.markSeen(recordID) } }
        .confirmationDialog(tr("Delete this result? Its video stays in Records."), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete result"), role: .destructive) {
                store.deleteCheck(recordID)
                onDone?()
            }
        }
    }

    @ViewBuilder private func content(_ r: CheckRecord, _ s: CheckSummary) -> some View {
        let info = CheckCatalog.info(r.kind)
        // What the number is worth goes beside it, never behind a disclosure: not counted, timing to review, a video
        // estimate, arms used (CheckResultStatus; the same rule as the result gate).
        let videoLeads = CheckCatalog.value(r) == nil && !r.kind.isQuestionnaire && CheckCatalog.videoValue(r) != nil
        let statuses = CheckResultStatus.of(r, showsVideoEstimate: videoLeads)
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.date(r.date, .long, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
                    if let v = CheckCatalog.value(r) {
                        ResultValueRow(value: v, statuses: statuses)
                    } else if r.kind.isQuestionnaire {
                        Text(Wording.questionnaireLine(r, s)).font(.title2.weight(.semibold)).foregroundStyle(Color.mgInk)
                        ResultValueRow(value: nil, statuses: statuses)
                    } else if let v = CheckCatalog.videoValue(r) {
                        // No timed value: the video's estimate leads, marked as what it is.
                        ResultValueRow(value: v, statuses: statuses)
                    } else {
                        if let id = r.memoryID, store.analyzing.contains(id) {
                            Label(tr("Analysing the video…"), systemImage: "hourglass").font(.title3.weight(.semibold))
                        } else if let m = r.memoryID.flatMap({ store.memory($0) }), store.analysisState(of: m) == .toAnalyse {
                            // Analysis waits to be asked for: say so where the value would be (the button is below).
                            Label(tr("Not analysed yet"), systemImage: "hourglass").font(.title3.weight(.semibold))
                        }
                        ResultValueRow(value: nil, statuses: statuses)
                    }
                    Text(methodLine(r)).font(.subheadline).foregroundStyle(.secondary)
                    if let id = r.memoryID, store.analyzing.contains(id) {
                        // The standard value is final; the video's estimate follows in the background.
                        Text(tr("The video is analysed in the background. You can go on with another test or leave MoveYears; the estimate appears here when it is ready."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if let id = r.memoryID, store.analyzing.contains(id), !notifyAnswered {
                Section {
                    Label(tr("Be told when the video is analysed?"), systemImage: "bell")
                        .font(.headline)
                    Text(tr("A notification says only that the analysis is finished, never a result."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            notifyAnswered = true
                            Task { @MainActor in await AnalysisNotifier.setEnabled(true) }
                        } label: {
                            Text(tr("Notify me")).font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.uxFilled)
                        Button {
                            notifyAnswered = true
                            Task { @MainActor in await AnalysisNotifier.setEnabled(false) }
                        } label: {
                            Text(tr("No, thanks")).font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                    }
                    .tint(Color.uxChecks)
                }
            }
            TimingReviewSection(record: r)
            if let onAgain {
                Section {
                    Button { onAgain() } label: {
                        Label(againTitle(r), systemImage: "arrow.counterclockwise")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .tint(Color.uxChecks)
                } footer: {
                    if r.kind == .walk4m { Text(TestSessions.rule(.walk4m)) }
                }
            }
            if let measure = r.kind.measure, let v = s.scored(r), !s.cutoffs(measure, on: r.date).isEmpty {
                Section(tr("Compared with the guidelines")) {
                    ReferenceList(lines: s.cutoffs(measure, on: r.date), value: v, unit: { unitText(r.kind, $0) })
                }
            }
            powerSection(r, s)
            let lines = averageLines(r, s)
            if !lines.isEmpty {
                Section {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.text).font(.body)
                        SourceChip(id: line.source)
                    }
                } header: { Text(tr("For comparison")) } footer: {
                    Text(tr("An average describes people of the same age; it is not a cut-off."))
                }
            }
            balanceSection(r, s)
            dualTaskSection(r)
            turnSection(r)
            NeuroStandardSection(record: r)
            TouchResultSection(record: r)
            ArmSwingSection(record: r)
            if let c = s.change(for: r) { changeSection(r, c.previous, c.result, s) }
            questionnaireSection(r, s)
            videoSection(r)
            if let obs = r.observations, !obs.isEmpty {
                Section(tr("What the helper noticed")) {
                    ForEach(obs) { Text(CheckCatalog.observationTitle($0)) }
                }
            }
            if !r.note.isEmpty { Section(tr("Note")) { Text(r.note) } }
            NeuroNoteSection(kind: r.kind)
            Section {
                Text(info.shows).font(.subheadline).foregroundStyle(.secondary)
                Text(verbatim: info.source).font(.caption).foregroundStyle(.secondary)
                Button(tr("Delete result"), role: .destructive) { confirmDelete = true }
            }
        }
    }

    /// The 4 m walk's second walk is part of the protocol; any other test may be done again if something went wrong.
    private func againTitle(_ r: CheckRecord) -> String {
        let sameDay = store.checks(of: r.kind).filter { Calendar.current.isDate($0.date, inSameDayAs: r.date) }.count
        if r.kind == .walk4m && sameDay == 1 { return tr("Walk a second time") }
        return tr("Do it again (trial %lld)", sameDay + 1)
    }

    private func methodLine(_ r: CheckRecord) -> String {
        var parts: [String] = []
        if let c = r.conditions {
            parts.append(CheckCatalog.testerTitle(c.tester))
            if [.tug, .tugDual, .walk4m].contains(r.kind) { parts.append(c.walkingAid.title) }
            if c.usedArms == true { parts.append(tr("arms used")) }
            if c.trial > 1 { parts.append(tr("trial %lld", c.trial)) }
            if let side = c.side, let text = CheckCatalog.sideText(r.kind, side) { parts.append(text) }
            if r.kind == .armCurl, let w = c.weightKg { parts.append(tr("%@ kg", L10n.number(w, digits: 1))) }
            if r.kind == .tandemWalk, let crossed = c.armsCrossed { parts.append(crossed ? tr("arms crossed") : tr("arms by the sides")) }
            if let hand = c.writingHand { parts.append(hand == "left" ? tr("writes with the left hand") : tr("writes with the right hand")) }
            if c.unattended == true { parts.append(tr("on your own, on the TV")) }
            if c.inPlace == true { parts.append(tr("standing in place, holding the counter")) }
        }
        if let review = r.timed?.review {
            parts.append(tr("timed from the video, checked by %@", CheckCatalog.reviewerTitle(review.reviewer)))
            return parts.joined(separator: " · ")
        }
        if r.conditions?.proposed != nil {
            parts.append(tr("timed from the video: waiting for a check"))
            return parts.joined(separator: " · ")
        }
        if r.kind.isTouch {
            parts.append(tr("measured by the phone’s screen"))
        } else if [.armDrift, .handMoves, .footMoves].contains(r.kind) {
            parts.append(tr("recorded for the doctor"))
        } else if r.kind == .tandemWalk || r.kind == .heelToeWalk {
            parts.append(r.timed?.tandemSteps != nil || r.timed?.toeSteps != nil || r.timed?.heelSteps != nil
                         ? tr("counted by the helper") : tr("not counted: video only"))
        } else if r.kind.isTest && r.kind != .tremor {
            parts.append(r.timed?.seconds != nil || r.timed?.count != nil || r.timed?.stances != nil || r.timed?.value != nil
                         || r.timed?.turns != nil
                         ? tr("measured the standard way") : tr("not timed: video estimate only"))
        }
        return parts.joined(separator: " · ")
    }

    private func unitText(_ kind: CheckKind, _ v: Double) -> String {
        switch kind {
        case .tug, .chair5, .tugDual: return CheckCatalog.seconds(v)
        case .walk4m: return CheckCatalog.speed(v)
        case .chair30: return tr("%lld stands", Int(v))
        case .grip: return tr("%@ kg", L10n.number(v, digits: 0))
        case .calf: return tr("%@ cm", L10n.number(v, digits: 0))
        case .armCurl: return tr("%lld curls", Int(v.rounded()))
        case .step2min: return tr("%lld steps", Int(v.rounded()))
        case .sitReach, .backScratch: return CheckCatalog.signedCm(v)
        default: return L10n.number(v, digits: 0)
        }
    }

    /// Averages for the same age and sex: the published reference, then the Senior Fitness Test's middle half
    /// where a norm set covers the measure (the 30 s chair stand has both).
    private func averageLines(_ r: CheckRecord, _ s: CheckSummary) -> [(text: String, source: String)] {
        var out = averageLine(r, s).map { [$0] } ?? []
        if r.kind == .chair30, r.conditions?.usedArms != true, let band = fitnessLine(r, s) { out.append(band) }
        return out
    }

    /// Where the value falls against the middle half (25th–75th percentile) of people of the same age and sex; the
    /// norm set by the chosen standards (Asia: urban China; else the US).
    private func fitnessLine(_ r: CheckRecord, _ s: CheckSummary) -> (text: String, source: String)? {
        guard let age = s.age(on: r.date), let measure = r.kind.measure, let v = s.scored(r),
              let set = Scoring.preferredFitnessSet(s.std, measure: measure, region: s.region == .asia ? "asia" : "international"),
              let band = Scoring.fitnessBand(s.std, measure: measure, set: set, age: age, sex: s.sex, value: v) else { return nil }
        let range = tr("%1$@ to %2$@", unitText(r.kind, band.p25), unitText(r.kind, band.p75))
        switch band.band {
        case "below": return (tr("Below the middle half for this age and sex (%@).", range), band.source)
        case "above": return (tr("Above the middle half for this age and sex (%@).", range), band.source)
        default: return (tr("Within the middle half for this age and sex (%@).", range), band.source)
        }
    }

    private func averageLine(_ r: CheckRecord, _ s: CheckSummary) -> (text: String, source: String)? {
        guard let age = s.age(on: r.date) else { return nil }
        switch r.kind {
        case .tug:
            guard let row = Scoring.tugReference(s.std, age: age), let m = row.mean else { return nil }
            return (tr("Average for ages %1$lld to %2$lld: %3$@", row.age_min, row.age_max, CheckCatalog.seconds(m)), s.std.norms.tug_mean_s.source)
        case .walk4m:
            guard let m = Scoring.gaitReference(s.std, age: age, sex: s.sex), let row = s.std.norms.gait_speed_mean_mps.row(age: age) else { return nil }
            return (tr("Average for ages %1$lld to %2$lld: %3$@", row.age_min, row.age_max, CheckCatalog.speed(m)), s.std.norms.gait_speed_mean_mps.source)
        case .chair30:
            guard r.conditions?.usedArms != true, let limit = Scoring.chair30Limit(s.std, age: age, sex: s.sex), let c = r.timed?.count else { return nil }
            let below = c < limit
            return (below ? tr("Below average for this age and sex (fewer than %lld stands), which STEADI links to a higher risk of falls.", limit)
                          : tr("Not below average for this age and sex (%lld stands or more).", limit), s.std.norms.chair30_below_average.source)
        case .armCurl, .step2min, .sitReach, .backScratch:
            return fitnessLine(r, s)
        default:
            return nil
        }
    }

    @ViewBuilder private func balanceSection(_ r: CheckRecord, _ s: CheckSummary) -> some View {
        if r.kind == .balance, let st = r.timed?.stances {
            Section(tr("Positions")) {
                ForEach(Stance.offered(r)) { stance in
                    let h = st.first { $0.stance == stance.rawValue }
                    LabeledContent(stance.title, value: h.map { $0.completed ? tr("Held 10 s") : CheckCatalog.seconds($0.seconds) } ?? tr("Not tried"))
                }
                if let pts = s.balancePoints(r) {
                    LabeledContent(tr("SPPB balance score"), value: tr("%lld of 4", pts))
                }
                let tandem = s.stanceSeconds(r, .tandem)
                if tandem == nil || (tandem ?? 0) < 10 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("CDC STEADI: not holding the heel-to-toe position for 10 seconds means a higher risk of falling.")).font(.body)
                        SourceChip(id: "STEADI_4STAGE")
                    }
                }
            }
        }
    }

    /// Sit-to-stand muscle power (Alcazar equation) from the standard result, body weight, height and seat height.
    @ViewBuilder private func powerSection(_ r: CheckRecord, _ s: CheckSummary) -> some View {
        if [.chair5, .chair30].contains(r.kind), s.scored(r) != nil {
            Section {
                if let p = s.stsPower(r) {
                    LabeledContent(tr("Relative power"), value: tr("%@ W/kg", L10n.number(p.relative_wkg, digits: 2)))
                    LabeledContent(tr("Power"), value: tr("%@ W", L10n.number(p.absolute_w, digits: 0)))
                    let lines = s.cutoffs(CheckSummary.powerMeasure(r.kind), on: r.date)
                    if !lines.isEmpty {
                        ReferenceList(lines: lines, value: p.relative_wkg, unit: { tr("%@ W/kg", L10n.number($0, digits: 1)) })
                    }
                    if let c = s.powerChange(r) {
                        LabeledContent(tr("Last time (%@)", L10n.date(c.previous.date)),
                                       value: s.stsPower(c.previous).map { tr("%@ W/kg", L10n.number($0.relative_wkg, digits: 2)) } ?? "—")
                        Text(changeText(c.result)).font(.body)
                    }
                } else {
                    Text(tr("For muscle power, MoveYears needs the height and weight (in the profile) and the seat height, measured at the test.")).font(.body)
                }
            } header: {
                Text(tr("Muscle power"))
            } footer: {
                Text(tr("Estimated from the result, body weight, height and seat height (Alcazar equation): how quickly the legs lift the body. A low value can be a sign of weak muscles even when the time is normal."))
            }
        }
    }

    /// The dual-task TUG: recorded for the clinician, compared with nothing (no agreed cut-off).
    @ViewBuilder private func dualTaskSection(_ r: CheckRecord) -> some View {
        if r.kind == .tugDual, r.timed?.unable != true {
            Section {
                if let single = r.conditions?.singleTaskSeconds { LabeledContent(tr("Ordinary TUG the same day"), value: CheckCatalog.seconds(single)) }
                if let cost = r.dualTaskCostPercent { LabeledContent(tr("Difference"), value: CheckCatalog.dualTaskCost(cost)) }
                if let n = r.timed?.animals { LabeledContent(tr("Different animals named"), value: "\(n)") }
                SourceChip(id: "AHMAN2020_TUGDT")
            } header: {
                Text(tr("Walking while thinking"))
            } footer: {
                Text(tr("Recorded for your doctor. There is no agreed cut-off for this difference, so MoveYears does not judge it."))
            }
        }
    }

    /// The turn on the spot, each way: recorded for the clinician, compared with nothing.
    @ViewBuilder private func turnSection(_ r: CheckRecord) -> some View {
        if r.kind == .turn180, let turns = r.timed?.turns, !turns.isEmpty {
            Section {
                ForEach(turns, id: \.direction) { t in
                    LabeledContent(t.direction == "left" ? tr("Turning left") : tr("Turning right"),
                                   value: [t.steps.map { tr("%lld steps", $0) }, t.seconds.map(CheckCatalog.seconds)]
                                       .compactMap { $0 }.joined(separator: " · "))
                }
                SourceChip(id: "GAMERMAN2019_TURN180")
            } header: {
                Text(tr("Each way"))
            } footer: {
                Text(tr("Recorded for your doctor. More steps to turn has been linked with falls, but no cut-off is agreed, so MoveYears does not judge it."))
            }
        }
    }

    @ViewBuilder private func changeSection(_ r: CheckRecord, _ prev: CheckRecord, _ c: ChangeResult, _ s: CheckSummary) -> some View {
        Section {
            if let before = CheckCatalog.value(prev) { LabeledContent(tr("Last time (%@)", L10n.date(prev.date)), value: before) }
            Text(changeText(c)).font(.body)
            if let rule = r.kind.measure.flatMap({ s.std.change[$0] }) { SourceChip(id: rule.source) }
        } header: {
            Text(tr("Since last time"))
        } footer: {
            Text(tr("A difference smaller than the test’s measurement error can happen by chance from one day to the next."))
        }
    }

    private func changeText(_ c: ChangeResult) -> String {
        switch (c.magnitude, c.direction) {
        case ("within_error", _): return tr("Within the measurement error: no real change can be said.")
        case ("small", "better"): return tr("A small but meaningful improvement.")
        case ("small", _): return tr("A small but meaningful decline.")
        case ("substantial", "better"): return tr("A substantial improvement.")
        case ("substantial", _): return tr("A substantial decline. Worth discussing with your doctor.")
        case (_, "better"): return tr("Better by more than the measurement error.")
        default: return tr("Worse by more than the measurement error. Worth discussing with your doctor.")
        }
    }

    @ViewBuilder private func questionnaireSection(_ r: CheckRecord, _ s: CheckSummary) -> some View {
        if r.kind == .falls, let a = r.answers?.falls {
            let risk = s.falls()
            Section(tr("Answers")) {
                ForEach(["fell", "unsteady", "worried", "injury", "two_or_more", "could_not_get_up", "syncope"], id: \.self) { key in
                    if Self.answer(a, key) == true { Text(Wording.reason(key)) }
                }
                if a.anyKey == false { Text(Wording.reason("no_key_findings")) }
            }
            if risk.date == r.date { FallsRiskSection(result: risk) }
        }
        if r.kind == .frail, let f = s.frail(r) {
            Section {
                LabeledContent(tr("FRAIL score"), value: tr("%lld of 5", f.points))
                Text(Wording.frailCategory(f.category)).font(.body)
                SourceChip(id: "FRAIL")
            } footer: { Text(tr("3 to 5: frail; 1 to 2: pre-frail; 0: robust.")) }
        }
        if r.kind == .sarcF, let f = s.sarcF(r) {
            Section {
                LabeledContent(tr("SARC-F score"), value: tr("%lld of 10", f.points))
                Text(f.positive ? tr("4 or more: screen positive. The next step is a strength test (five chair stands, or grip).") : tr("Under 4: screen negative. SARC-F misses some people with low muscle mass, so changes in strength still matter."))
                SourceChip(id: "SARCF")
            }
        }
    }

    static func answer(_ a: FallAnswers, _ key: String) -> Bool? {
        switch key {
        case "fell": return a.fell
        case "unsteady": return a.unsteady
        case "worried": return a.worried
        case "injury": return a.injury
        case "two_or_more": return a.two_or_more
        case "could_not_get_up": return a.could_not_get_up
        case "syncope": return a.syncope
        default: return nil
        }
    }

    @ViewBuilder private func videoSection(_ r: CheckRecord) -> some View {
        if let id = r.memoryID {
            Section {
                if let v = r.video { VideoEstimateRows(record: r, video: v) }
                else if store.analyzing.contains(id) { Label(tr("Analysing the video…"), systemImage: "hourglass") }
                else if let m = store.memory(id), store.analysisState(of: m) == .toAnalyse {
                    // Analysis waits to be asked for: here for this video, or in Records for its whole day.
                    Text(tr("The video is not analysed yet. Analyse it here, or with its day in Records."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button(tr("Analyse this video")) { store.analyze(id) }
                }
                NavigationLink(tr("Watch the video")) { MemoryDetailView(memoryID: id) }
            } header: {
                Text(tr("Video estimate (experimental)"))
            } footer: {
                Text(tr("Estimated by MoveYears from the video. Not validated yet, so it is shown for comparison only and never used for the results above."))
            }
        }
    }
}

/// The video's experimental numbers, and how they compare with the timed value.
struct VideoEstimateRows: View {
    let record: CheckRecord
    let video: VideoEstimates

    /// Differences at which the video and the timer are said to disagree (engineering priors).
    static func tolerance(_ kind: CheckKind) -> Double {
        switch kind {
        case .tug, .chair5: return 1.0
        case .walk4m: return 0.5
        case .chair30, .armCurl: return 1.0
        case .step2min: return 3.0
        case .sitReach, .backScratch: return 2.0
        case .tugDual: return 1.0
        default: return .infinity
        }
    }

    var body: some View {
        switch record.kind {
        case .tug, .tugDual:
            if let t = video.tug {
                row(tr("Total"), t.time_s.map(CheckCatalog.seconds))
                row(tr("Standing up"), t.rise_s.map(CheckCatalog.seconds))
                row(tr("Walking out"), t.walk_out_s.map(CheckCatalog.seconds))
                row(tr("Turning"), t.turn_s.map(CheckCatalog.seconds))
                row(tr("Steps in the turn"), t.turn_steps.map { "\($0)" })
                row(tr("Walking back and sitting"), t.return_and_sit_s.map(CheckCatalog.seconds))
                row(tr("Steps per minute"), t.cadence_spm.map { L10n.number($0, digits: 0) })
                flags(t.flags)
            }
        case .chair5, .chair30:
            if let c = video.chair {
                row(record.kind == .chair5 ? tr("Time to the fifth stand") : tr("Full stands"),
                    record.kind == .chair5 ? c.time_s.map(CheckCatalog.seconds) : c.count.map { "\($0)" })
                row(tr("Typical rise"), c.median_rise_s.map(CheckCatalog.seconds))
                row(tr("Forward lean while rising"), c.max_trunk_flexion_deg.map { tr("%@°", L10n.number($0, digits: 0)) })
                flags(c.flags)
            }
        case .walk4m:
            if let w = video.walk {
                row(tr("Time for 4 m"), w.time_s.map(CheckCatalog.seconds))
                row(tr("Speed once walking"), w.steady_speed_mps.map(CheckCatalog.speed))
                row(tr("Steps per minute"), w.cadence_spm.map { L10n.number($0, digits: 0) })
                row(tr("Step timing variability"), w.step_time_cv.map { L10n.percent($0) })
                if let a = w.arm_swing_cm {
                    row(tr("Arm swing, left / right"), tr("%1$@ / %2$@ cm", L10n.number(a.left, digits: 0), L10n.number(a.right, digits: 0)))
                }
                flags(w.flags)
            }
        case .balance:
            if let b = video.balance {
                ForEach(b, id: \.stance) { e in
                    row(Stance(rawValue: e.stance)?.title ?? e.stance,
                        e.hold_s.map { tr("%1$@ · sway %2$@", CheckCatalog.seconds($0), e.sway_rms.map { tr("%@ cm", L10n.number($0, digits: 1)) } ?? "—") })
                    flags(e.flags)
                }
            }
        case .tremor:
            if let t = video.tremor {
                ForEach(["left", "right"], id: \.self) { side in
                    let s = t.sides[side]
                    row(side == "left" ? tr("Left hand") : tr("Right hand"),
                        s.map { s in s.rhythmic == true ? tr("rhythm at %@ Hz", L10n.number(s.frequency_hz ?? 0, digits: 1)) : tr("no clear rhythm") })
                }
                flags(t.flags)
            }
        case .armCurl:
            if let a = video.armCurl {
                row(tr("Full curls"), a.count.map { "\($0)" })
                row(tr("Elbow angle, top / bottom"), a.top_angle_deg.flatMap { top in a.bottom_angle_deg.map { tr("%1$@° / %2$@°", L10n.number(top, digits: 0), L10n.number($0, digits: 0)) } })
                row(tr("Upper-arm movement within a curl"), a.upper_arm_swing_deg.map { tr("%@°", L10n.number($0, digits: 0)) })
                flags(a.flags)
            }
        case .step2min:
            if let st = video.step {
                row(tr("Right knee at the target"), st.count.map { "\($0)" })
                row(tr("Right-knee lifts below the target"), st.right_short.map { "\($0)" })
                row(tr("Left knee at the target"), st.left_count.map { "\($0)" })
                row(tr("Knee lifts per minute"), st.lifts_per_min.map { L10n.number($0, digits: 0) })
                row(tr("Longest pause"), st.longest_pause_s.map(CheckCatalog.seconds))
                flags(st.flags)
            }
        case .sitReach:
            if let sr = video.sitReach {
                ForEach(Array(sr.trials.enumerated()), id: \.offset) { i, t in
                    row(tr("Trial %lld", i + 1), t.reach_cm.map(CheckCatalog.signedCm))
                    flags(t.flags)
                }
                flags(sr.flags)
            }
        case .backScratch:
            if let bs = video.backScratch {
                ForEach(Array(bs.trials.enumerated()), id: \.offset) { i, t in
                    row(tr("Trial %lld", i + 1), t.score_cm.map(CheckCatalog.signedCm))
                    flags(t.flags)
                }
                flags(bs.flags)
            }
        case .armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk:
            NeuroEstimateRows(record: record, video: video)
        case .turn180:
            if let tv = video.turn {
                ForEach(Array(tv.turns.enumerated()), id: \.offset) { _, t in
                    row(t.direction == "left" ? tr("Turning left") : tr("Turning right"),
                        t.steps.map { n in [tr("%lld steps", n), t.from_cue_s.map(CheckCatalog.seconds)].compactMap { $0 }.joined(separator: " · ") })
                    flags(t.flags)
                }
                flags(tv.flags)
            }
        default:
            EmptyView()
        }
        agreement
    }

    @ViewBuilder private var agreement: some View {
        let counted = [CheckKind.chair30, .armCurl, .step2min].contains(record.kind)
        let ruler = [CheckKind.sitReach, .backScratch].contains(record.kind)
        let timed: Double? = counted ? record.timed?.count.map(Double.init) : (ruler ? record.timed?.value : record.timed?.seconds)
        if let timed, let est = video.primary {
            let diff = est - timed
            if abs(diff) > Self.tolerance(record.kind) {
                Label(tr("The video and the timed result differ by %@. Watch the video to check.",
                         counted ? L10n.number(abs(diff), digits: 0)
                                 : (ruler ? tr("%@ cm", L10n.number(abs(diff), digits: 1)) : CheckCatalog.seconds(abs(diff)))),
                      systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
            } else {
                Text(tr("The video agrees with the timed result.")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title, value: value) }
    }

    @ViewBuilder private func flags(_ f: [String]) -> some View {
        ForEach(f, id: \.self) { flag in
            Text(Self.flagText(flag)).font(.caption).foregroundStyle(.secondary)
        }
    }

    static func flagText(_ f: String) -> String {
        switch f {
        case "low_coverage": return tr("The body was not in view for long enough.")
        case "hands_off_chest": return tr("The hands seem to leave the chest while rising: the arms may have helped.")
        case "never_fully_standing": return tr("Full standing was not seen; check the camera angle.")
        case "fewer_than_five": return tr("Fewer than five stands were seen.")
        case "turn_not_found": return tr("The turn could not be found.")
        case "did_not_sit_again", "standing_at_end": return tr("Sitting down again was not seen.")
        case "needs_height_for_2d": return tr("Add your height in the profile for a speed estimate.")
        case "did_not_reach_distance": return tr("The 4 m line was not reached in view.")
        case "walked_less_than_1m": return tr("Too little walking was seen.")
        case "frame_rate_too_low": return tr("The video’s frame rate is too low for tremor.")
        case "last_stand_halfway": return tr("The last stand was more than halfway up at Stop and counts.")
        case "several_stands": return tr("More than one stand-up was seen.")
        case "turn_steps_not_found": return tr("The steps of the turn could not be counted.")
        case "view_dependent_2d": return tr("Seen in 2D only: the estimate is right only when the phone is at the side.")
        case "no_start": return tr("The start of the test was not seen.")
        case "clip_shorter_than_30s", "clip_shorter_than_2min": return tr("The video ends before the test does.")
        case "last_curl_halfway": return tr("The last curl was more than halfway up at Stop and counts.")
        case "upper_arm_moving": return tr("The upper arm seems to move during the curls; it should stay still against the body.")
        case "right_knee_often_short": return tr("The right knee often seems to stay below the target.")
        case "needs_3d": return tr("This estimate needs the 3D analysis (InstantHMR).")
        case "no_reach": return tr("No reach was seen.")
        case "no_reach_held": return tr("No reach was held with the knee straight.")
        case "more_than_two_reaches": return tr("More than two reaches were seen; the last two are taken as the trials, the first ones as practice.")
        case "knee_bent": return tr("The straight knee seems to bend at the furthest reach; that part is not counted.")
        case "not_held": return tr("The furthest reach was not held for 2 seconds.")
        case "hands_uneven": return tr("The two middle fingers do not seem to be even.")
        case "no_frames": return tr("This position is not in the video.")
        case "foot_not_lifted": return tr("A lifted foot could not be seen.")
        case "other_foot_lifted": return tr("The other foot seems to have been lifted.")
        case "no_turn": return tr("No turn was seen.")
        case "more_than_two_turns": return tr("More than two turns were seen.")
        case "no_attempt": return tr("No attempt with both hands behind the back was seen.")
        case "more_than_two_attempts": return tr("More than two attempts were seen; the last two are taken as the trials, the first ones as practice.")
        case "fingers_apart_sideways": return tr("The fingertips seem to be apart sideways; the helper lines them up before measuring.")
        case "arm_not_held_out": return tr("The arm does not seem to be held out at shoulder height.")
        case "no_segments": return tr("The parts of the test were not timed, so the video cannot be measured.")
        case "too_short": return tr("Too short to measure.")
        case "no_movement": return tr("No movement was seen.")
        case "too_few_movements": return tr("Too few movements were seen.")
        case "walked_too_little": return tr("Too little walking was seen.")
        case "steps_not_found": return tr("The steps could not be measured.")
        case "left_not_seen": return tr("The left foot was not seen well enough.")
        case "right_not_seen": return tr("The right foot was not seen well enough.")
        case "no_flat_reference": return tr("The feet were not seen standing flat before the walk, so the heights include the shoes.")
        case "no_taps": return tr("No taps were recorded.")
        default: return f
        }
    }
}

/// The falls risk level with its reasons, advice and sources.
struct FallsRiskSection: View {
    let result: CheckSummary.FallsResult

    var body: some View {
        Section {
            ResultLine(title: Wording.fallLevel(result.risk.level), detail: Wording.fallAdvice(result.risk.level),
                       emphasis: result.risk.level == "high")
            ForEach(result.risk.reasons, id: \.self) { Text(Wording.reason($0)).font(.subheadline) }
            if !result.risk.missing.isEmpty {
                Text(tr("Still needed: %@", result.risk.missing.map { $0 == "frail" ? tr("the FRAIL questions") : Wording.reason($0) }.joined(separator: ", ")))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) { SourceChip(id: "WFG2022"); SourceChip(id: "WST887") }
        } header: {
            Text(tr("Falls risk"))
        } footer: {
            Text(tr("Only results timed the standard way count here. Check again at least once a year, and after any fall, new illness or change of medicines."))
        }
    }
}
