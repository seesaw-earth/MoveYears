// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The neurological tests' results: the helper's counts (heel-to-toe, toes and heels), the touchscreen tests'
// measurements with the drawing as it was made, the video's measurements of each part, and the arm swing of the
// walking tests against the person's own earlier videos. Numbers describe the movement for the doctor; none is
// compared with a cut-off, and no words like "normal" or a diagnosis appear.

import SwiftUI

/// The helper's counts and the conditions of the two neurological walking tests.
struct NeuroStandardSection: View {
    let record: CheckRecord

    var body: some View {
        if let t = record.timed, t.unable != true, record.kind == .tandemWalk || record.kind == .heelToeWalk {
            Section {
                if record.kind == .tandemWalk {
                    row(tr("Correct heel-to-toe steps"), t.tandemSteps.map { tr("%lld of 10", $0) })
                    row(tr("Time"), t.seconds.map(CheckCatalog.seconds))
                    row(tr("Arms"), record.conditions?.armsCrossed.map { $0 ? tr("crossed over the chest") : tr("by the sides") })
                } else {
                    row(tr("Steps on the toes"), t.toeSteps.map { tr("%lld of 10", $0) })
                    if let n = t.toeSteps, n < 10 { row(tr("First heel to come down"), CheckCatalog.droppedText(t.toeDropped)) }
                    row(tr("Steps on the heels"), t.heelSteps.map { tr("%lld of 10", $0) })
                    if let n = t.heelSteps, n < 10 { row(tr("First forefoot to come down"), CheckCatalog.droppedText(t.heelDropped)) }
                }
                if t.heldOn == true { Text(tr("Held on or was steadied")).font(.subheadline) }
            } header: {
                Text(tr("Counted by the helper"))
            } footer: {
                Text(tr("Recorded for the doctor, not scored. Eyes open, without a walking aid."))
            }
        }
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title, value: value) }
    }
}

/// What the neurological tests are for, and what to do about a sudden change.
struct NeuroNoteSection: View {
    let kind: CheckKind
    @EnvironmentObject private var store: LocalStore
    @State private var help = false

    var body: some View {
        if kind.isNeuro {
            Section {
                Text(tr("These numbers describe the movement for the doctor. MoveYears does not compare them with a cut-off or say what causes a difference; your own earlier results are the best comparison."))
                    .font(.subheadline)
                Text(tr("Weakness, numbness, a drooping face, trouble speaking or a change in vision that comes on suddenly is an emergency: call your emergency number."))
                    .font(.subheadline.weight(.semibold))
                Button { help = true } label: { Label(tr("When to get help"), systemImage: "cross.case") }
                    .tint(Color.uxChecks)
            }
            .sheet(isPresented: $help) { GetHelpView().environmentObject(store) }
        }
    }
}

// MARK: - touchscreen tests

struct TouchResultSection: View {
    let record: CheckRecord

    var body: some View {
        if let touch = record.touch {
            if let taps = touch.taps {
                ForEach(["right", "left"], id: \.self) { side in
                    if let t = taps[side] { tapSection(side, t) }
                }
            }
            if let spirals = touch.spirals {
                let trace = TouchTraceStore.load(record.id)
                if let trace, let trials = trace.spirals, !trials.isEmpty {
                    Section {
                        SpiralPair(trials: trials)
                    } header: {
                        Text(tr("The spirals as drawn"))
                    }
                }
                ForEach(["right", "left"], id: \.self) { side in
                    if let sp = spirals[side] { spiralSection(side, sp) }
                }
            }
        }
    }

    private func handTitle(_ side: String) -> String { side == "left" ? tr("Left hand") : tr("Right hand") }

    private func tapSection(_ side: String, _ t: TapResult) -> some View {
        Section(handTitle(side)) {
            row(tr("Taps in 30 seconds"), t.taps.map { "\($0)" })
            row(tr("On target"), t.hits.flatMap { h in t.taps.map { tr("%1$lld of %2$lld", h, $0) } })
            row(tr("Same circle twice in a row"), t.alternation_errors.map { "\($0)" })
            row(tr("Time between taps"), t.interval_ms.map { tr("%@ ms", L10n.number($0, digits: 0)) })
            row(tr("Rhythm variation"), t.interval_cv.map { L10n.percent($0) })
            row(tr("Finger down for"), t.dwell_ms.map { tr("%@ ms", L10n.number($0, digits: 0)) })
            row(tr("Distance from the centre"), t.error_mm.map { tr("about %@ mm", L10n.number($0, digits: 1)) })
            row(tr("Last 10 s against the first 10 s"), t.change_pct.map(TouchResultSection.signedPercent))
            ForEach(t.flags, id: \.self) { Text(VideoEstimateRows.flagText($0)).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func spiralSection(_ side: String, _ s: SpiralResult) -> some View {
        Section(handTitle(side)) {
            row(tr("Time"), s.duration_s.map(CheckCatalog.seconds))
            row(tr("Speed"), s.speed_mm_s.map { tr("about %@ mm/s", L10n.number($0, digits: 0)) })
            row(tr("Distance from the line"), s.error_mm.map { tr("about %@ mm", L10n.number($0, digits: 1)) })
            row(tr("Regular shake"), s.wobble_rhythmic == true
                ? s.wobble_hz.map { hz in tr("%1$@ Hz, about %2$@ mm", L10n.number(hz, digits: 1), L10n.number(s.wobble_mm ?? 0, digits: 1)) }
                : tr("none clear"))
            row(tr("Finger lifted"), s.lifts.map { "\($0)" })
            ForEach(s.flags, id: \.self) { Text(VideoEstimateRows.flagText($0)).font(.caption).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title, value: value) }
    }

    static func signedPercent(_ p: Double) -> String {
        (p > 0 ? "+" : (p < 0 ? "−" : "")) + L10n.percent(abs(p) / 100)
    }
}

/// The two spirals side by side, each with its line.
struct SpiralPair: View {
    let trials: [String: SpiralTrial]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(["right", "left"], id: \.self) { side in
                if let t = trials[side] {
                    VStack(spacing: 4) {
                        SpiralDrawing(trial: t).frame(height: 150)
                        Text(side == "left" ? tr("Left hand") : tr("Right hand")).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("The spirals as drawn"))
    }
}

/// A spiral's line (faint) and the finger's trace, scaled to fit.
struct SpiralDrawing: View {
    let trial: SpiralTrial

    static func template(_ t: SpiralTemplate) -> [CGPoint] {
        let end = t.turns * 2 * Double.pi
        let sign = t.clockwise ? 1.0 : -1.0
        return stride(from: 0.0, through: end, by: 0.05).map { th in
            CGPoint(x: t.cx + t.a * th * cos(sign * th), y: t.cy + t.a * th * sin(sign * th))
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let t = trial.template
            let r = t.a * t.turns * 2 * Double.pi + 8
            let k = min(size.width, size.height) / (2 * r)
            func map(_ p: CGPoint) -> CGPoint {
                CGPoint(x: size.width / 2 + (p.x - t.cx) * k, y: size.height / 2 + (p.y - t.cy) * k)
            }
            var line = Path()
            for (i, p) in Self.template(t).enumerated() {
                if i == 0 { line.move(to: map(p)) } else { line.addLine(to: map(p)) }
            }
            ctx.stroke(line, with: .color(.gray.opacity(0.35)), lineWidth: 2)
            var trace = Path()
            var last: Int?
            for p in trial.points {
                let q = map(CGPoint(x: p.x, y: p.y))
                if last != p.stroke { trace.move(to: q) } else { trace.addLine(to: q) }
                last = p.stroke
            }
            ctx.stroke(trace, with: .color(Color.mgInk), lineWidth: 1.4)
        }
    }
}

// MARK: - video estimates of the neurological tests

struct NeuroEstimateRows: View {
    let record: CheckRecord
    let video: VideoEstimates

    var body: some View {
        switch record.kind {
        case .armDrift:
            if let a = video.armExam {
                ForEach(["right", "left"], id: \.self) { side in
                    if let d = a.drift[side] {
                        row(side == "left" ? tr("Left arm, held out") : tr("Right arm, held out"), driftText(d))
                        flags(d.flags)
                    }
                }
                ForEach(["right", "left"], id: \.self) { side in
                    if let f = a.finger_nose[side] {
                        row(side == "left" ? tr("Left arm, finger to nose") : tr("Right arm, finger to nose"), noseText(f))
                        if let x = video.neuro?.finger_nose[side] {
                            row(side == "left" ? tr("Left elbow, most bent to straightest") : tr("Right elbow, most bent to straightest"),
                                x.elbow_min_deg.flatMap { lo in x.elbow_max_deg.map { tr("%1$@° to %2$@°", L10n.number(lo, digits: 0), L10n.number($0, digits: 0)) } })
                            row(side == "left" ? tr("Left arm, rhythm variation") : tr("Right arm, rhythm variation"), x.interval_cv.map { L10n.percent($0) })
                        }
                        flags(f.flags)
                    }
                }
                flags(a.flags)
            }
        case .handMoves:
            if let h = video.hands { tasks(h) }
        case .footMoves:
            if let f = video.feet { tasks(f) }
        case .tandemWalk:
            if let t = video.tandem {
                row(tr("Steps seen"), t.steps.map { "\($0)" })
                row(tr("Steps in line, heel near toe"), t.close_steps.map { n in t.steps.map { tr("%1$lld of %2$lld", n, $0) } ?? "\(n)" })
                row(tr("Gap from heel to toe"), t.gap_cm.map { g in tr("typical %1$@ cm, largest %2$@ cm", L10n.number(g, digits: 0), L10n.number(t.largest_gap_cm ?? g, digits: 0)) })
                row(tr("Off the line"), t.sideways_cm.map { tr("typical %@ cm", L10n.number($0, digits: 0)) })
                row(tr("Steps to the side"), t.side_steps.map { "\($0)" })
                flags(t.flags)
            }
        case .heelToeWalk:
            if let h = video.heelToe {
                ForEach(Array(h.tasks.enumerated()), id: \.offset) { _, task in
                    row(task.task == "toe_walk" ? tr("Heels off the floor, left / right") : tr("Front of the feet off the floor, left / right"),
                        pair(task.left_cm, task.right_cm))
                    row(task.task == "toe_walk" ? tr("Steps on the toes seen") : tr("Steps on the heels seen"), task.steps.map { "\($0)" })
                    flags(task.flags)
                }
                flags(h.flags)
            }
        default:
            EmptyView()
        }
    }

    private func pair(_ l: Double?, _ r: Double?) -> String {
        tr("%1$@ / %2$@ cm", l.map { L10n.number($0, digits: 1) } ?? "—", r.map { L10n.number($0, digits: 1) } ?? "—")
    }

    private func driftText(_ d: DriftSide) -> String? {
        var parts: [String] = []
        if let cm = d.drop_cm { parts.append(cm >= 0 ? tr("sank %@ cm", L10n.number(cm, digits: 1)) : tr("rose %@ cm", L10n.number(-cm, digits: 1))) }
        else if let p = d.drop_pct { parts.append(p >= 0 ? tr("sank %@ of a shoulder width", L10n.percent(p / 100)) : tr("rose %@ of a shoulder width", L10n.percent(-p / 100))) }
        if let deg = d.pronation_deg {
            parts.append(deg >= 0 ? tr("palm turned down %@°", L10n.number(deg, digits: 0)) : tr("palm turned up %@°", L10n.number(-deg, digits: 0)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func noseText(_ f: FingerNoseSide) -> String? {
        var parts: [String] = []
        if let n = f.touches { parts.append(tr("%lld touches", n)) }
        if let t = f.time_per_touch_s { parts.append(tr("%@ each", CheckCatalog.seconds(t))) }
        if let c = f.closest_cm { parts.append(tr("closest %@ cm", L10n.number(c, digits: 0))) }
        if let j = f.jitter_mm { parts.append(tr("wobble %@ mm", L10n.number(j, digits: 0))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder private func tasks(_ e: MovementTasksEstimate) -> some View {
        ForEach(Array(e.tasks.enumerated()), id: \.offset) { _, c in
            row(Self.taskTitle(c.task ?? "", c.side ?? ""), Self.cycleText(c))
            flags(c.flags)
        }
        flags(e.flags)
    }

    static func taskTitle(_ task: String, _ side: String) -> String {
        let left = side == "left"
        switch task {
        case "finger_tap": return left ? tr("Left hand: finger tapping") : tr("Right hand: finger tapping")
        case "open_close": return left ? tr("Left hand: opening and closing") : tr("Right hand: opening and closing")
        case "pron_sup": return left ? tr("Left hand: turning") : tr("Right hand: turning")
        case "toe_tap": return left ? tr("Left foot: toe tapping") : tr("Right foot: toe tapping")
        case "leg_agility": return left ? tr("Left foot: lifting") : tr("Right foot: lifting")
        default: return task
        }
    }

    /// "24 in 10 s · 2.4 a second · size 3.1 cm · −18 % by the end · rhythm 9 % · 1 hesitation".
    static func cycleText(_ c: CycleStats) -> String? {
        guard let n = c.count else { return nil }
        var parts = [tr("%lld movements", n)]
        if let r = c.rate_hz { parts.append(tr("%@ a second", L10n.number(r, digits: 1))) }
        if let s = c.size {
            switch c.unit ?? "" {
            case "deg": parts.append(tr("turning %@°", L10n.number(s, digits: 0)))
            case "cm": parts.append(tr("size %@ cm", L10n.number(s, digits: 1)))
            case "pct_palm": parts.append(tr("size %@ of the palm", L10n.percent(s / 100)))
            default: parts.append(tr("size %@ of the shin", L10n.percent(s / 100)))
            }
        }
        if let ch = c.size_change_pct { parts.append(tr("%@ by the end", TouchResultSection.signedPercent(ch))) }
        if let cv = c.interval_cv { parts.append(tr("rhythm variation %@", L10n.percent(cv))) }
        if let h = c.hesitations, h > 0 { parts.append(tr("%lld hesitations", h)) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value { LabeledContent(title) { Text(value).multilineTextAlignment(.trailing) } }
    }

    @ViewBuilder private func flags(_ f: [String]) -> some View {
        ForEach(f, id: \.self) { Text(VideoEstimateRows.flagText($0)).font(.caption).foregroundStyle(.secondary) }
    }
}

// MARK: - arm swing in the walking tests

/// Arm swing while walking (4 m walk, TUG, TUG with animals): this video's, against the same test's earlier videos.
struct ArmSwingSection: View {
    let record: CheckRecord
    @EnvironmentObject private var store: LocalStore

    struct Swing { let left: Double; let right: Double; let asymmetry: Double?; let bothNear: Bool }

    static func swing(_ r: CheckRecord) -> Swing? {
        guard let v = r.video else { return nil }
        if let t = v.tug, let near = t.arm_swing_near_cm {
            return Swing(left: near.left, right: near.right, asymmetry: t.arm_swing_asymmetry_pct, bothNear: true)
        }
        if let w = v.walk, let a = w.arm_swing_cm {
            return Swing(left: a.left, right: a.right, asymmetry: w.arm_swing_asymmetry_pct, bothNear: false)
        }
        return nil
    }

    var body: some View {
        if [.walk4m, .tug, .tugDual].contains(record.kind), let now = Self.swing(record) {
            let earlier = store.checks(of: record.kind).filter { $0.date < record.date }.compactMap(Self.swing).prefix(5)
            Section {
                LabeledContent(tr("Left / right"), value: tr("%1$@ / %2$@ cm", L10n.number(now.left, digits: 0), L10n.number(now.right, digits: 0)))
                if let a = now.asymmetry { LabeledContent(tr("Difference between the arms"), value: L10n.percent(a / 100)) }
                if !earlier.isEmpty {
                    let asym = earlier.compactMap(\.asymmetry)
                    LabeledContent(tr("Earlier videos of this test"),
                                   value: asym.isEmpty ? tr("%lld videos", earlier.count)
                                                       : tr("difference %1$@ (%2$lld videos)", L10n.percent(BM.median(asym) / 100), earlier.count))
                }
                if !now.bothNear, let near = record.video?.walk?.near_arm {
                    Text(near == "left" ? tr("Seen from the side, the right arm was partly hidden by the body; walking the other way shows it better.")
                                        : tr("Seen from the side, the left arm was partly hidden by the body; walking the other way shows it better."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(tr("Arm swing (experimental)"))
            } footer: {
                Text(tr("How far each wrist swings forward and back while walking, and the difference between the arms (0 % when they swing alike). Compared only with this person’s own earlier videos: for people over about 67, published comparisons with others are not reliable."))
            }
        }
    }
}
