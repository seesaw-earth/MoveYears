// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A recorded exercise's video in the review (Features/Results/MemoryDetailView.swift): which exercise it shows, its
// time labelled — get ready, demonstration 1, 2, 3 …, end — and the exercise's own measures over that time, as in
// MoveGrow's kinematic panel: a curve per measure under the same time axis, the value at the playhead, and the numbers
// demonstration by demonstration.
//
// - The label bar: one stretch per label, as wide as it is long; a tap plays that stretch. The playhead runs over the
//   bar and the curves together.
// - A curve per measure (ExerciseMeasureCatalog): a movement to both sides of the start position is drawn around a zero
//   line, filled in one colour above it and another below (never by colour alone: the two sides are named at the
//   curve's top and bottom); the two arms are two lines, the left one solid, the right one dashed.
// - Under each curve: its two values for every demonstration, and the video's typical values (their median).
// - It says what these numbers are: video estimates from the 3D analysis, experimental, from this video's own start
//   position — not a clinical measurement, not scored, not compared with anyone.
//
// The labels come from the session's record and show at once; the curves are computed from the stored 3D track when
// the card appears (off the main actor), so nothing is kept but the few numbers of the summary (Memory.exerciseMeasures).
// Only the cursor and the read-out follow the player's clock; the rest redraws when the analysis changes.

import SwiftUI

struct ExerciseMovementPanel: View {
    let memoryID: UUID
    let link: ExerciseLink
    let duration: Double
    /// What is kept with the video (nil: not analysed for its measures yet).
    let summary: ExerciseMeasureSummary?
    /// The video's analysis is running now.
    let analysing: Bool
    /// The review player's clock (only the cursor and the read-out observe it).
    let clock: PlayerClock
    /// Play one stretch of the video and stop at its end.
    let playSegment: (Double, Double) -> Void

    @StateObject private var library = ExerciseLibrary()
    @State private var labels: [ExerciseTimeLabel] = []
    @State private var analysis: ExerciseMovementAnalysis?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !labels.isEmpty {
                ExerciseLabelBar(labels: labels, duration: duration, clock: clock, play: playSegment)
            }
            if let analysis, !analysis.summary.measures.isEmpty {
                ForEach(Array(analysis.tracks.enumerated()), id: \.offset) { i, track in
                    if analysis.summary.measures.indices.contains(i) {
                        ExerciseMeasureSection(track: track, result: analysis.summary.measures[i], labels: labels,
                                               duration: duration, clock: clock)
                    }
                }
                Text(tr("The person was tracked in %@ of the exercise's video frames.", L10n.percent(analysis.summary.tracked)))
                    .font(.caption).foregroundStyle(Color.uxSupportingText)
            } else if analysing || !loaded {
                Text(tr("The exercise's measures appear when the 3D analysis is done."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
            } else if ExerciseMeasureCatalog.measures(for: link.exerciseID).isEmpty {
                Text(tr("No measure is set up for this exercise yet."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
            } else {
                Text(tr("No measures for this video: the person was not tracked during the exercise, or the 3D analysis is not there."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("Video estimates from the 3D analysis: experimental, counted from this video's own start position, and not checked against a clinical measurement. They are not scored and not compared with anyone."))
                .font(.caption).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .mgCard(padding: 14)
        // Again when the kept summary changes (an analysis pass has just finished).
        .task(id: summary) { @MainActor in
            await library.load()
            let id = memoryID, link = link, duration = duration
            let result = await Task.detached(priority: .userInitiated) { () -> ([ExerciseTimeLabel], ExerciseMovementAnalysis?) in
                (ExerciseAnalysisPipeline.labels(for: link, duration: duration),
                 ExerciseAnalysisPipeline.analysis(memoryID: id, link: link, duration: duration))
            }.value
            labels = result.0
            analysis = result.1
            loaded = true
        }
    }

    private var header: some View {
        let exercise = library.exercise(link.exerciseID)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: exercise?.position?.symbol ?? "figure.flexibility")
                .foregroundStyle(Color.uxRecords).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise?.name.current ?? tr("Recorded exercise"))
                    .font(.headline).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tr("Recorded while following the figure"))
                    .font(.caption).foregroundStyle(Color.uxSupportingText)
            }
            Spacer(minLength: 4)
            Text(tr("Video estimate"))
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.uxCautionSoft))
                .foregroundStyle(Color.uxCautionText)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The labels of the video's time

/// The video's time as labelled stretches, each as wide as it is long. A tap plays the stretch.
struct ExerciseLabelBar: View {
    let labels: [ExerciseTimeLabel]
    let duration: Double
    let clock: PlayerClock
    let play: (Double, Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let d = max(duration, 0.1)
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(labels, id: \.self) { label in
                            Button { play(label.start, label.end) } label: {
                                ZStack {
                                    Rectangle().fill(Self.fill(label.kind))
                                    Text(ExerciseMeasureWords.label(label.kind))
                                        .font(.caption.weight(.bold)).monospacedDigit()
                                        .lineLimit(1).minimumScaleFactor(0.5)
                                        .foregroundStyle(Self.ink(label.kind))
                                        .padding(.horizontal, 2)
                                }
                                // A hairline between neighbours, so two stretches never read as one.
                                .overlay(alignment: .trailing) { Rectangle().fill(Color.mgPaper).frame(width: 1) }
                            }
                            .buttonStyle(.plain)
                            .frame(width: max(1, geo.size.width * CGFloat((label.end - label.start) / d)))
                            .accessibilityLabel(tr("%1$@, %2$@ to %3$@", ExerciseMeasureWords.labelSpoken(label.kind),
                                                   clockText(label.start), clockText(label.end)))
                            .accessibilityHint(tr("Plays this part of the video"))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    ExercisePlayhead(clock: clock, duration: d)
                }
            }
            .frame(height: 44)
            Text(tr("The video's time, labelled: tap a part to play it."))
                .font(.caption2).foregroundStyle(Color.uxSupportingText)
        }
    }

    /// m:ss.
    private func clockText(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Demonstrations alternate between the filled and the soft accent (both measured pairs); the rest is quiet.
    static func fill(_ kind: ExerciseTimeLabel.Kind) -> Color {
        switch kind {
        case .demonstration(let n): return n % 2 == 1 ? Color.uxRecords : Color.uxRecordsSoft
        case .movement: return Color.uxRecords
        case .leadIn, .tail: return Color.uxDisabledFill
        }
    }

    static func ink(_ kind: ExerciseTimeLabel.Kind) -> Color {
        switch kind {
        case .demonstration(let n): return n % 2 == 1 ? Color.uxOnAccent : Color.uxOnRecordsSoft
        case .movement: return Color.uxOnAccent
        case .leadIn, .tail: return Color.uxDisabledText
        }
    }
}

/// The playhead over the label bar or a curve: its own small view on the player's clock.
struct ExercisePlayhead: View {
    @ObservedObject var clock: PlayerClock
    let duration: Double

    var body: some View {
        let t = clock.time
        Canvas { ctx, size in
            let x = CGFloat(min(max(0, t / max(duration, 0.1)), 1)) * size.width
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(Color.uxText), lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - One measure

/// A measure: its name, its curve over the video's time, the value at the playhead, and its numbers.
struct ExerciseMeasureSection: View {
    let track: ExerciseMeasureTrack
    let result: ExerciseMeasureResult
    let labels: [ExerciseTimeLabel]
    let duration: Double
    let clock: PlayerClock

    var body: some View {
        let kind = result.kind
        let names = ExerciseMeasureWords.pair(kind)
        let scale = ExerciseCurveScale(track: track)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ExerciseMeasureWords.title(kind)).font(.subheadline.weight(.bold)).foregroundStyle(Color.uxText)
                Text(ExerciseMeasureWords.explanation(kind)).font(.caption).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ZStack(alignment: .topLeading) {
                ExerciseCurve(track: track, labels: labels, duration: duration, scale: scale).equatable()
                ExerciseCurveCursor(clock: clock, track: track, duration: duration, scale: scale)
            }
            .frame(height: 120)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("%@ over the video's time", ExerciseMeasureWords.title(kind)))
            ExerciseCurveLegend(kind: kind)
            ExerciseReadout(clock: clock, track: track)
            if result.clear {
                HStack(spacing: 10) {
                    typical(names.first, result.first, kind, color: Color.mgSeries1)
                    typical(names.second, result.second, kind, color: Color.mgSeries2)
                }
                if let sweep = result.sweep {
                    Text(tr("From one side to the other: %@", ExerciseMeasureWords.value(sweep, kind)))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.uxText)
                }
                if result.each.count > 1 { table(names) }
            } else {
                Label(tr("No clear movement was seen for this measure."), systemImage: "minus.circle")
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
            }
        }
        .padding(.top, 4)
    }

    /// The video's typical value on one side, large.
    private func typical(_ name: String, _ value: Double?, _ kind: ExerciseMeasureKind, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(name).font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(ExerciseMeasureWords.value(value, kind))
                .font(.system(.title, design: .rounded).weight(.heavy)).monospacedDigit()
                .foregroundStyle(Color.uxText)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.uxRowFill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.uxRowLine, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(ExerciseMeasureWords.value(value, kind))
    }

    /// Demonstration by demonstration.
    private func table(_ names: (first: String, second: String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(tr("Demonstration")).frame(maxWidth: .infinity, alignment: .leading)
                Text(names.first).frame(width: 92, alignment: .trailing)
                Text(names.second).frame(width: 92, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
            .lineLimit(1).minimumScaleFactor(0.7)
            ForEach(Array(result.each.enumerated()), id: \.offset) { _, pair in
                HStack(spacing: 8) {
                    Text(verbatim: "\(pair.number)").frame(maxWidth: .infinity, alignment: .leading)
                    Text(ExerciseMeasureWords.value(pair.first, result.kind)).frame(width: 92, alignment: .trailing)
                    Text(ExerciseMeasureWords.value(pair.second, result.kind)).frame(width: 92, alignment: .trailing)
                }
                .font(.footnote).monospacedDigit().foregroundStyle(Color.uxText)
                .accessibilityElement(children: .combine)
            }
            Text(tr("The large numbers are the middle value of the demonstrations."))
                .font(.caption2).foregroundStyle(Color.uxSupportingText)
        }
    }
}

/// How a curve's values map to its height: around zero for a movement to both sides, from zero up for the arms.
struct ExerciseCurveScale: Equatable {
    let lo: Double
    let hi: Double

    init(track: ExerciseMeasureTrack) {
        var lo = 0.0, hi = 0.0
        for v in track.first where v.isFinite { lo = min(lo, v); hi = max(hi, v) }
        for v in track.second ?? [] where v.isFinite { lo = min(lo, v); hi = max(hi, v) }
        let floor = track.kind.floor * 2
        if track.kind.twoSided {
            self.lo = min(0, lo)
            self.hi = max(hi, floor) * 1.1
        } else {
            let reach = max(abs(lo), abs(hi), floor) * 1.15
            self.lo = -reach
            self.hi = reach
        }
    }

    func y(_ v: Double, height: CGFloat) -> CGFloat {
        guard hi > lo else { return height / 2 }
        return height - CGFloat((v - lo) / (hi - lo)) * height
    }
}

/// The curve: the demonstrations as faint bands, the zero line, and the signal (or the two arms' signals).
struct ExerciseCurve: View, Equatable {
    let track: ExerciseMeasureTrack
    let labels: [ExerciseTimeLabel]
    let duration: Double
    let scale: ExerciseCurveScale

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.duration == b.duration && a.scale == b.scale && a.labels == b.labels && a.track.kind == b.track.kind
            && a.track.times.count == b.track.times.count && a.track.first.count == b.track.first.count
            && a.track.first.last?.bitPattern == b.track.first.last?.bitPattern
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let d = max(duration, 0.1)
            func x(_ t: Double) -> CGFloat { CGFloat(min(max(0, t / d), 1)) * w }
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: 6), with: .color(Color.primary.opacity(0.05)))
            // The demonstrations, as on the label bar above.
            for label in labels {
                if case .demonstration(let n) = label.kind, n % 2 == 1 {
                    ctx.fill(Path(CGRect(x: x(label.start), y: 0, width: max(1, x(label.end) - x(label.start)), height: h)),
                             with: .color(Color.uxRecords.opacity(0.10)))
                }
            }
            let y0 = scale.y(0, height: h)
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: y0)); zero.addLine(to: CGPoint(x: w, y: y0))
            ctx.stroke(zero, with: .color(Color.primary.opacity(0.3)), lineWidth: 0.75)

            func line(_ values: [Double]) -> Path {
                var p = Path()
                var drawing = false
                for i in 0..<min(values.count, track.times.count) {
                    let v = values[i]
                    guard v.isFinite else { drawing = false; continue }
                    let pt = CGPoint(x: x(track.times[i]), y: scale.y(v, height: h))
                    if drawing { p.addLine(to: pt) } else { p.move(to: pt); drawing = true }
                }
                return p
            }
            if let second = track.second {
                // The two arms: left solid, right dashed.
                ctx.stroke(line(track.first), with: .color(Color.mgSeries1), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ctx.stroke(line(second), with: .color(Color.mgSeries2), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 3]))
            } else {
                // Both sides of the start position: filled above the zero line in one colour, below it in the other.
                var above = Path(), below = Path()
                let n = min(track.first.count, track.times.count)
                for i in 0..<n where track.first[i].isFinite {
                    let v = track.first[i]
                    let x0 = x(track.times[i])
                    let x1 = i + 1 < n ? x(track.times[i + 1]) : x0 + 1
                    let y1 = scale.y(v, height: h)
                    let r = CGRect(x: x0, y: min(y0, y1), width: max(1, x1 - x0), height: abs(y1 - y0))
                    if v >= 0 { above.addRect(r) } else { below.addRect(r) }
                }
                ctx.fill(above, with: .color(Color.mgSeries1.opacity(0.35)))
                ctx.fill(below, with: .color(Color.mgSeries2.opacity(0.35)))
                ctx.stroke(line(track.first), with: .color(Color.uxText), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
            // The scale's edges, in the measure's unit (the top edge, and for a movement to both sides the bottom one).
            let top = ctx.resolve(Text(ExerciseMeasureWords.value(scale.hi, track.kind))
                .font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
            ctx.draw(top, at: CGPoint(x: w - 4, y: 8), anchor: .trailing)
            if !track.kind.twoSided {
                let bottom = ctx.resolve(Text(ExerciseMeasureWords.value(abs(scale.lo), track.kind))
                    .font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
                ctx.draw(bottom, at: CGPoint(x: w - 4, y: h - 8), anchor: .trailing)
            }
        }
    }
}

/// What the curve's colours and directions mean, in words.
struct ExerciseCurveLegend: View {
    let kind: ExerciseMeasureKind

    var body: some View {
        let names = ExerciseMeasureWords.pair(kind)
        HStack(spacing: 14) {
            item(kind.twoSided ? names.first : tr("%@: above the line", names.first), Color.mgSeries1, dashed: false)
            item(kind.twoSided ? names.second : tr("%@: below the line", names.second), Color.mgSeries2, dashed: kind.twoSided)
        }
        .accessibilityHidden(true)
    }

    private func item(_ text: String, _ color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [4, 3] : []))
            }
            .frame(width: 18, height: 8)
            Text(text).font(.caption2.weight(.semibold)).foregroundStyle(Color.uxSupportingText).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// The frame of a track nearest a time (nil when the nearest is more than a third of a second away).
enum ExerciseTrackIndex {
    static func nearest(_ times: [Double], _ t: Double) -> Int? {
        guard !times.isEmpty else { return nil }
        var lo = 0, hi = times.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < t { lo = mid + 1 } else { hi = mid }
        }
        var best = lo
        if lo > 0, abs(times[lo - 1] - t) < abs(times[lo] - t) { best = lo - 1 }
        return abs(times[best] - t) <= 0.34 ? best : nil
    }
}

/// The playhead over a curve, with a dot on each line.
struct ExerciseCurveCursor: View {
    @ObservedObject var clock: PlayerClock
    let track: ExerciseMeasureTrack
    let duration: Double
    let scale: ExerciseCurveScale

    var body: some View {
        let t = clock.time
        Canvas { ctx, size in
            let x = CGFloat(min(max(0, t / max(duration, 0.1)), 1)) * size.width
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(line, with: .color(Color.uxText), lineWidth: 1.5)
            guard let i = ExerciseTrackIndex.nearest(track.times, t) else { return }
            func dot(_ v: Double, _ color: Color) {
                guard v.isFinite else { return }
                let r = CGRect(x: x - 4, y: scale.y(v, height: size.height) - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: r), with: .color(.white))
                ctx.stroke(Path(ellipseIn: r), with: .color(color), lineWidth: 2)
            }
            if i < track.first.count { dot(track.first[i], track.second == nil ? Color.uxText : Color.mgSeries1) }
            if let second = track.second, i < second.count { dot(second[i], Color.mgSeries2) }
        }
        .allowsHitTesting(false)
    }
}

/// The measure at the playhead, in words: "To the left 32°", or "Left arm 85° · Right arm 80°".
struct ExerciseReadout: View {
    @ObservedObject var clock: PlayerClock
    let track: ExerciseMeasureTrack

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold)).monospacedDigit()
            .foregroundStyle(Color.uxText)
            .accessibilityLabel(tr("At the playhead: %@", text))
    }

    private var text: String {
        let kind = track.kind
        let names = ExerciseMeasureWords.pair(kind)
        guard let i = ExerciseTrackIndex.nearest(track.times, clock.time), i < track.first.count else { return tr("Not tracked here") }
        if let second = track.second {
            guard i < second.count, track.first[i].isFinite || second[i].isFinite else { return tr("Not tracked here") }
            let l = track.first[i].isFinite ? ExerciseMeasureWords.value(track.first[i], kind) : "–"
            let r = second[i].isFinite ? ExerciseMeasureWords.value(second[i], kind) : "–"
            return tr("%1$@ %2$@ · %3$@ %4$@", names.first, l, names.second, r)
        }
        let v = track.first[i]
        guard v.isFinite else { return tr("Not tracked here") }
        let small = kind.unit == .degrees ? 0.5 : 0.05
        if abs(v) < small { return tr("At the start position") }
        return tr("%1$@ %2$@", v > 0 ? names.first : names.second, ExerciseMeasureWords.value(abs(v), kind))
    }
}
