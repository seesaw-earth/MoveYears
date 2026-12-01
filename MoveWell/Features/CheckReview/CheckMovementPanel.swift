// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Under a neurological test's video: what the test measured, where the person can see it.
//   · The video's time, labelled with what the app said and timed — each instruction, then the part from its start cue
//     to its end — like a recorded exercise's label bar. A tap plays that part. The recording itself has no sound (the
//     camera's audio is off): the labels are the moments the app spoke, kept with the recording.
//   · The numbers of the recording, the right and the left side next to each other: how many, how fast, and — marked
//     as describing how the movement went — how close, how steady, how regular, how far the elbow bent and
//     straightened, how much of it the camera saw.
//   · Each part's curve over its own time. The arm examination: the fingertip's distance from the nose with every
//     touch marked, and the elbow's angle; the wrists' height while the arms are held out. The hand and the foot
//     movements: what the count reads — the gap between thumb and index finger, the hand's opening, its turn, the
//     toes' or the foot's height — with a dot at every movement counted, so the dots are the number above.
// Recorded for the doctor, never graded: no score, no "normal", no cut-off (MOVEWELL_SPEC §2.3). The store-facing
// wrapper that loads the curves is CheckMovementCard (Xcode only); this file is checked on Linux against the
// stand-ins (Checks/linux/review-ui-typecheck.sh).

import SwiftUI

enum CheckReviewWords {
    static func sideName(_ side: String?) -> String {
        switch side ?? "" {
        case "left": return tr("Left")
        case "right": return tr("Right")
        default: return ""
        }
    }

    /// "Right · Finger to nose" (a part of a test, for its label and its curve).
    static func part(_ task: String, _ side: String?) -> String {
        let s = sideName(side), t = CheckCatalog.taskShort(task)
        return s.isEmpty ? t : tr("%1$@ · %2$@", s, t)
    }

    /// The label on the bar: short enough for a narrow stretch.
    static func short(_ label: CheckTimeLabel) -> String {
        switch label.kind {
        case .part:
            let s = label.side == "left" ? tr("L") : (label.side == "right" ? tr("R") : "")
            return s.isEmpty ? CheckCatalog.taskShort(label.task) : s + " " + CheckCatalog.taskShort(label.task)
        case .instruction: return "…"
        case .between: return ""
        }
    }

    static func spoken(_ label: CheckTimeLabel) -> String {
        switch label.kind {
        case .part: return tr("%@, from the start cue to the end", part(label.task, label.side))
        case .instruction: return tr("The instruction for: %@", part(label.task, label.side))
        case .between: return tr("Between the parts")
        }
    }

    static func line(_ key: String) -> String {
        switch key {
        case "nose_distance": return tr("Fingertip to nose")
        case "elbow": return tr("Elbow angle (180° = straight)")
        case "wrist_left": return tr("Left wrist, height against the start")
        case "wrist_right": return tr("Right wrist, height against the start")
        case "finger_gap": return tr("Thumb tip to index fingertip (100% = the palm's length)")
        case "hand_opening": return tr("Wrist to fingertips (100% = the palm's length)")
        case "hand_turn": return tr("Turn of the hand, around its middle position")
        case "toe_height": return tr("Toes above the heel")
        case "foot_height": return tr("Foot above where it rests")
        case "foot_height_shin": return tr("Foot above where it rests (100% = the shin's length)")
        default: return key
        }
    }

    static func value(_ v: Double, unit: String) -> String {
        switch unit {
        case "deg": return tr("%@°", L10n.number(v, digits: 0))
        case "cm": return tr("%@ cm", L10n.number(v, digits: abs(v) < 10 ? 1 : 0))
        default: return L10n.percent(v / 100)
        }
    }

    /// m:ss.
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct CheckMovementPanel: View {
    let record: CheckRecord
    let duration: Double
    let analysing: Bool
    let clock: PlayerClock
    /// The curves of the parts, loaded by the caller (empty until then, and for tests that have none).
    let tracks: [NeuroPartTrack]
    let playSegment: (Double, Double) -> Void

    var body: some View {
        let segments = record.conditions?.segments ?? []
        let labels = NeuroTracks.labels(segments: segments, cues: record.conditions?.cues, duration: duration)
        let rows = NeuroTimeline.rows(record)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("What this recording shows")).font(.headline).foregroundStyle(Color.uxText)
                Spacer(minLength: 8)
                Text(tr("Video estimate · experimental")).font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
            }
            if !segments.isEmpty {
                CheckLabelBar(labels: labels, duration: duration, clock: clock, play: playSegment)
                Text(record.conditions?.cues == nil
                     ? tr("The video's time, labelled with the parts the app timed: tap one to play it. The recording has no sound.")
                     : tr("The video's time, labelled with what the app said (… is an instruction) and the parts it timed: tap one to play it. The recording has no sound."))
                    .font(.caption2).foregroundStyle(Color.uxSupportingText)
            }
            if rows.isEmpty {
                Text(analysing ? tr("Appears when the analysis is done.")
                               : tr("The analysis found nothing it could measure in this recording. The arm, hand or foot may have been out of the picture, or the recording stopped before a part was timed."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
            } else {
                NeuroResultTable(rows: rows)
            }
            ForEach(tracks, id: \.index) { part in
                CheckPartCurves(part: part, clock: clock, play: playSegment)
            }
            Text(tr("Estimated by MoveYears from the video and not checked against a clinical measurement. Recorded for the doctor: not scored, with no normal values. Your own earlier recordings, made the same way, are the best comparison."))
                .font(.caption2).foregroundStyle(Color.uxSupportingText)
        }
        .mgCard(padding: 14)
    }
}

/// The bar of a test video's time: instructions quiet, parts filled, a playhead over them.
struct CheckLabelBar: View {
    let labels: [CheckTimeLabel]
    let duration: Double
    let clock: PlayerClock
    let play: (Double, Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let d = max(duration, 0.1)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(labels, id: \.self) { label in
                        Button { play(label.start, label.end) } label: {
                            ZStack {
                                Rectangle().fill(Self.fill(label))
                                Text(CheckReviewWords.short(label))
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1).minimumScaleFactor(0.5)
                                    .foregroundStyle(Self.ink(label))
                                    .padding(.horizontal, 2)
                            }
                            .overlay(alignment: .trailing) { Rectangle().fill(Color.mgPaper).frame(width: 1) }
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(1, geo.size.width * CGFloat((label.end - label.start) / d)))
                        .accessibilityLabel(tr("%1$@, %2$@ to %3$@", CheckReviewWords.spoken(label),
                                               CheckReviewWords.clock(label.start), CheckReviewWords.clock(label.end)))
                        .accessibilityHint(tr("Plays this part of the video"))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                CheckTimeCursor(clock: clock, start: 0, end: d)
            }
        }
        .frame(height: 44)
    }

    /// The right side's parts filled, the left side's soft (both readable pairs); the rest quiet.
    static func fill(_ label: CheckTimeLabel) -> Color {
        switch label.kind {
        case .part: return label.side == "left" ? Color.uxRecordsSoft : Color.uxRecords
        case .instruction, .between: return Color.uxDisabledFill
        }
    }

    static func ink(_ label: CheckTimeLabel) -> Color {
        switch label.kind {
        case .part: return label.side == "left" ? Color.uxOnRecordsSoft : Color.uxOnAccent
        case .instruction, .between: return Color.uxDisabledText
        }
    }
}

/// A line where the video is, over a stretch of its time (nothing outside it).
struct CheckTimeCursor: View {
    @ObservedObject var clock: PlayerClock
    let start: Double
    let end: Double

    var body: some View {
        let t = clock.time
        Canvas { ctx, size in
            guard t >= start, t <= end, end > start else { return }
            let x = CGFloat((t - start) / (end - start)) * size.width
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(Color.uxText), lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A recording's measures, right and left side by side; the rows that describe how the movement went come second,
/// under their own heading.
struct NeuroResultTable: View {
    let rows: [NeuroMeasureRow]

    var body: some View {
        let counts = rows.filter { !$0.describes }, quality = rows.filter(\.describes)
        VStack(alignment: .leading, spacing: 6) {
            if rows.contains(where: { $0.right != nil || $0.left != nil }) {
                HStack {
                    Spacer()
                    Text(tr("Right")).frame(width: 96, alignment: .trailing)
                    Text(tr("Left")).frame(width: 96, alignment: .trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                .accessibilityHidden(true)
            }
            ForEach(counts) { row($0) }
            if !quality.isEmpty {
                Text(tr("How the movement went (described, not graded)"))
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    .padding(.top, 4)
                ForEach(quality) { row($0) }
            }
        }
    }

    private func row(_ r: NeuroMeasureRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(r.title).font(.subheadline).foregroundStyle(Color.uxText)
            Spacer(minLength: 6)
            if let both = r.both {
                Text(r.text(both)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Color.uxText)
            } else {
                Text(r.text(r.right, to: r.rightTo)).frame(width: 96, alignment: .trailing)
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Color.uxText)
                Text(r.text(r.left, to: r.leftTo)).frame(width: 96, alignment: .trailing)
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Color.uxText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(r.both != nil ? tr("%1$@: %2$@", r.title, r.text(r.both))
                            : tr("%1$@: right %2$@, left %3$@", r.title, r.text(r.right, to: r.rightTo), r.text(r.left, to: r.leftTo)))
    }
}

/// A part's curves, one under the other on the part's own time.
struct CheckPartCurves: View {
    let part: NeuroPartTrack
    let clock: PlayerClock
    let play: (Double, Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { play(part.start, part.end) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.circle.fill")
                    Text(CheckReviewWords.part(part.task, part.side)).font(.subheadline.weight(.semibold))
                    Text(verbatim: CheckReviewWords.clock(part.start) + "–" + CheckReviewWords.clock(part.end))
                        .font(.caption).monospacedDigit().foregroundStyle(Color.uxSupportingText)
                }
                .foregroundStyle(Color.uxText)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Plays this part of the video"))
            ForEach(part.lines, id: \.key) { line in
                let scale = CheckCurveScale(values: line.values, unit: line.unit)
                Text(CheckReviewWords.line(line.key)).font(.caption).foregroundStyle(Color.uxSupportingText)
                ZStack {
                    // The marks belong to the part's first line (the touches; the movements counted).
                    CheckCurve(times: part.times, line: line, marks: line.key == part.lines.first?.key ? part.marks : [],
                               start: part.start, end: part.end, scale: scale)
                        .equatable()
                    CheckTimeCursor(clock: clock, start: part.start, end: part.end)
                }
                .frame(height: 72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("%1$@: from %2$@ to %3$@", CheckReviewWords.line(line.key),
                                       CheckReviewWords.value(scale.lo, unit: line.unit), CheckReviewWords.value(scale.hi, unit: line.unit)))
            }
            if part.task == "finger_nose" {
                Text(tr("Each dot is a touch of the nose. Seen by the camera for %@ of this part.", L10n.percent(part.seen)))
                    .font(.caption2).foregroundStyle(Color.uxSupportingText)
            } else if part.task != "drift" {
                // A repeated movement of a hand or a foot: the dots are the count.
                Text(tr("Each dot is one movement counted. Seen by the camera for %@ of this part.", L10n.percent(part.seen)))
                    .font(.caption2).foregroundStyle(Color.uxSupportingText)
            }
        }
    }
}

/// The range a curve is drawn in: the values' own, a little padded, never thinner than a few units.
struct CheckCurveScale: Equatable {
    let lo: Double
    let hi: Double

    init(values: [Double], unit: String) {
        let v = values.filter { $0.isFinite }
        var lo = v.min() ?? 0, hi = v.max() ?? 1
        let least = unit == "deg" ? 20.0 : 4.0
        if hi - lo < least {
            let mid = (hi + lo) / 2
            lo = mid - least / 2
            hi = mid + least / 2
        }
        let pad = (hi - lo) * 0.08
        self.lo = lo - pad
        self.hi = hi + pad
    }

    func y(_ v: Double, height: CGFloat) -> CGFloat {
        height - CGFloat((min(max(v, lo), hi) - lo) / max(1e-9, hi - lo)) * height
    }
}

struct CheckCurve: View, Equatable {
    let times: [Double]
    let line: NeuroLine
    let marks: [Double]
    let start: Double
    let end: Double
    let scale: CheckCurveScale

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.start == b.start && a.end == b.end && a.scale == b.scale && a.line == b.line && a.marks == b.marks && a.times.count == b.times.count
    }

    /// A mark's radius: 3.5 points, less when the marks would otherwise touch (never under 2).
    nonisolated static func markRadius(count: Int, width: Double) -> CGFloat {
        guard count > 1, width > 0 else { return 3.5 }
        return CGFloat(min(3.5, max(2, width / Double(count) * 0.4)))
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let d = max(end - start, 0.1)
            func x(_ t: Double) -> CGFloat { CGFloat(min(max(0, (t - start) / d), 1)) * w }
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: 6), with: .color(Color.primary.opacity(0.05)))
            var p = Path()
            var drawing = false
            let n = min(times.count, line.values.count)
            for i in 0..<n {
                let v = line.values[i]
                guard v.isFinite else { drawing = false; continue }
                let pt = CGPoint(x: x(times[i]), y: scale.y(v, height: h))
                if drawing { p.addLine(to: pt) } else { p.move(to: pt); drawing = true }
            }
            ctx.stroke(p, with: .color(Color.mgSeries1), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            // The marks, on the curve at their moment; smaller when there are many (fast tapping), so that each
            // can still be told from the next.
            let r = CheckCurve.markRadius(count: marks.count, width: Double(w))
            for t in marks {
                guard let i = (0..<n).min(by: { abs(times[$0] - t) < abs(times[$1] - t) }), line.values[i].isFinite else { continue }
                let c = CGPoint(x: x(times[i]), y: scale.y(line.values[i], height: h))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Color.mgSeries2))
            }
            let top = ctx.resolve(Text(CheckReviewWords.value(scale.hi, unit: line.unit))
                .font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
            ctx.draw(top, at: CGPoint(x: w - 4, y: 8), anchor: .trailing)
            let bottom = ctx.resolve(Text(CheckReviewWords.value(scale.lo, unit: line.unit))
                .font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
            ctx.draw(bottom, at: CGPoint(x: w - 4, y: h - 8), anchor: .trailing)
        }
    }
}
