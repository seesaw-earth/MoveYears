// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// An exercise's measure day by day (or video by video), after MoveGrow's "Movement over time" card: choose the
// exercise and, when it has two, the measure; a line per value — to the left and to the right, or the left and the
// right arm, the first solid, the second dashed; tap or drag on the chart to pick a point; underneath, the picked
// point's values and its videos, or how each line changed from the first point to the last.
//
// The data and its rules are in ExerciseAnalysis/ExerciseTrends.swift (Foundation only, checked on Linux): only videos of
// the same exercise and the same measure share a line, and a video in which the measure showed no clear movement is
// left out — and counted, in a line under the chart. The chart is drawn on a Canvas.
//
// Descriptive only. The numbers are unvalidated video estimates, and how closely a person follows a figure differs from
// day to day; the screen says so, and offers no target, no norm, no score and no advice.

import SwiftUI

/// The trends of the recorded exercises. `open`: the review of a video (the caller's own screen).
struct ExerciseTrendsView<Destination: View>: View {
    let samples: [ExerciseTrendSample]
    @ViewBuilder let open: (UUID) -> Destination

    @StateObject private var library = ExerciseLibrary()
    @AppStorage("exercise.trends.exercise") private var chosenExercise = ""
    @AppStorage("exercise.trends.byDay") private var byDay = true
    @State private var chosenKind: ExerciseMeasureKind?
    @State private var picked: String?

    var body: some View {
        let choices = ExerciseTrend.choices(samples)
        VStack(alignment: .leading, spacing: 14) {
            if choices.isEmpty {
                empty
            } else {
                let exerciseID = choices.contains { $0.exerciseID == chosenExercise } ? chosenExercise : choices[0].exerciseID
                let kinds = ExerciseTrend.kinds(samples, exerciseID: exerciseID)
                let kind = chosenKind.flatMap { kinds.contains($0) ? $0 : nil } ?? kinds.first ?? .headTurn
                let trend = ExerciseTrend(samples, exerciseID: exerciseID, kind: kind, byDay: byDay)
                exercisePicker(choices, exerciseID)
                card(trend, kinds: kinds)
            }
            Text(tr("Video estimates from the 3D analysis of your recorded exercises: experimental, counted from each video's own start position, and not checked against a clinical measurement. How closely you follow the figure differs from day to day, so a difference between two days is not by itself a change in how you move. Nothing here is scored, compared with anyone or sent to your doctor."))
                .font(.footnote).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task { @MainActor in await library.load() }
        .onChange(of: chosenExercise) { _, _ in picked = nil; chosenKind = nil }
        .onChange(of: byDay) { _, _ in picked = nil }
    }

    private func name(_ id: String) -> String { library.exercise(id)?.name.current ?? id }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("No recorded exercises analysed yet"), systemImage: "chart.xyaxis.line")
                .font(.headline).foregroundStyle(Color.uxText)
            Text(tr("Follow an exercise with “Film me while I follow” turned on. When its 3D analysis is done, how far you moved — the head's turn, the arms' height — shows here, day by day."))
                .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .mgCard(padding: 16)
    }

    /// The exercises that have videos, as chips (the most recently filmed first).
    private func exercisePicker(_ choices: [ExerciseTrendChoice], _ current: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(choices) { c in
                    let on = c.exerciseID == current
                    Button { chosenExercise = c.exerciseID } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name(c.exerciseID)).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(c.days == 1 ? tr("1 day") : tr("%lld days", c.days)).font(.caption2)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(Capsule().fill(on ? Color.uxRecords : Color.uxRowFill))
                        .overlay(Capsule().strokeBorder(on ? Color.clear : Color.uxRowLine, lineWidth: 1.5))
                        .foregroundStyle(on ? Color.uxOnAccent : Color.uxText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func card(_ trend: ExerciseTrend, kinds: [ExerciseMeasureKind]) -> some View {
        let kind = trend.kind
        let names = ExerciseMeasureWords.pair(kind)
        let point = picked.flatMap { id in trend.points.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(name(trend.exerciseID)).font(.headline).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(trend.points.count == 1 ? tr("1 point") : tr("%lld points", trend.points.count))
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Color.uxSupportingText)
            }
            if kinds.count > 1 {
                Picker(tr("Measure"), selection: Binding(get: { kind }, set: { chosenKind = $0; picked = nil })) {
                    ForEach(kinds, id: \.self) { Text(ExerciseMeasureWords.title($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            } else {
                Text(ExerciseMeasureWords.title(kind)).font(.subheadline.weight(.bold)).foregroundStyle(Color.uxText)
            }
            Text(ExerciseMeasureWords.explanation(kind)).font(.caption).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
            if trend.points.count < 2 {
                Text(trend.points.isEmpty ? tr("No video of this exercise shows a clear movement for this measure yet.")
                                          : tr("One more day with a recorded video to see a trend."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                if let only = trend.points.first { chips(only, kind, names) }
            } else {
                ExerciseTrendChart(trend: trend, picked: $picked)
                    .frame(height: 210)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("%1$@, %2$@, over time", name(trend.exerciseID), ExerciseMeasureWords.title(kind)))
                    .accessibilityValue(summaryText(trend, names))
                legend(kind, names)
                if let point {
                    pickedPoint(point, trend, names)
                } else {
                    change(trend, names)
                }
            }
            if trend.unclear > 0 {
                Text(trend.unclear == 1 ? tr("1 video is left out: this measure showed no clear movement in it.")
                                        : tr("%lld videos are left out: this measure showed no clear movement in them.", trend.unclear))
                    .font(.caption).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker(tr("Points"), selection: $byDay) {
                Text(tr("Each day")).tag(true)
                Text(tr("Each video")).tag(false)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
        }
        .mgCard(padding: 16)
    }

    /// The first solid, the second dashed (never by colour alone).
    private func legend(_ kind: ExerciseMeasureKind, _ names: (first: String, second: String)) -> some View {
        HStack(spacing: 16) {
            legendItem(names.first, Color.mgSeries1, dashed: false)
            legendItem(names.second, Color.mgSeries2, dashed: true)
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ text: String, _ color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [5, 3] : []))
            }
            .frame(width: 22, height: 8)
            Text(text).font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText).lineLimit(1)
        }
    }

    private func chip(_ title: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(title).font(.caption).foregroundStyle(Color.uxSupportingText).lineLimit(1)
            Text(text).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Color.uxText).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .accessibilityElement(children: .combine)
    }

    private func chips(_ p: ExerciseTrendPoint, _ kind: ExerciseMeasureKind, _ names: (first: String, second: String)) -> some View {
        HStack(spacing: 8) {
            chip(names.first, ExerciseMeasureWords.value(p.first, kind), Color.mgSeries1)
            chip(names.second, ExerciseMeasureWords.value(p.second, kind), Color.mgSeries2)
            Spacer(minLength: 0)
        }
    }

    /// The picked point: its date, its values, and its videos one tap away.
    private func pickedPoint(_ p: ExerciseTrendPoint, _ trend: ExerciseTrend, _ names: (first: String, second: String)) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.date(p.date, .long)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxText)
                if p.videos.count > 1 {
                    Text(tr("%lld videos", p.videos.count)).font(.caption).foregroundStyle(Color.uxSupportingText)
                }
                Spacer()
                Button(tr("Clear")) { picked = nil }.font(.caption.weight(.semibold)).frame(minHeight: 44)
            }
            chips(p, trend.kind, names)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(p.videos.enumerated()), id: \.element) { i, id in
                        NavigationLink { open(id) } label: {
                            Label(p.videos.count == 1 ? tr("Open video") : tr("Video %lld", i + 1), systemImage: "play.rectangle")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(Capsule().fill(Color.uxRecordsSoft))
                                .foregroundStyle(Color.uxOnRecordsSoft)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// From the first point to the last.
    private func change(_ trend: ExerciseTrend, _ names: (first: String, second: String)) -> some View {
        let c = trend.change
        return VStack(alignment: .leading, spacing: 6) {
            Text(tr("From the first point to the last")).font(.caption).foregroundStyle(Color.uxSupportingText)
            HStack(spacing: 8) {
                if let d = c.first { chip(names.first, ExerciseMeasureWords.change(d, trend.kind), Color.mgSeries1) }
                if let d = c.second { chip(names.second, ExerciseMeasureWords.change(d, trend.kind), Color.mgSeries2) }
                Spacer(minLength: 0)
            }
            Text(tr("Tap the chart to pick a day."))
                .font(.caption2).foregroundStyle(Color.uxSupportingText)
        }
    }

    /// The chart in words, for VoiceOver.
    private func summaryText(_ trend: ExerciseTrend, _ names: (first: String, second: String)) -> String {
        guard let a = trend.points.first, let b = trend.points.last else { return "" }
        func words(_ p: ExerciseTrendPoint) -> String {
            tr("%1$@: %2$@ %3$@, %4$@ %5$@", L10n.date(p.date), names.first, ExerciseMeasureWords.value(p.first, trend.kind),
               names.second, ExerciseMeasureWords.value(p.second, trend.kind))
        }
        return words(a) + ". " + words(b) + "."
    }
}

/// The chart: time across, the measure up; a line and dots per value; a tap picks the nearest point (VoiceOver: swipe
/// up or down on the chart to go from point to point).
struct ExerciseTrendChart: View {
    let trend: ExerciseTrend
    @Binding var picked: String?

    private static let left: CGFloat = 40, bottom: CGFloat = 22, top: CGFloat = 8, right: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            Canvas { ctx, _ in draw(&ctx, size) }
                .contentShape(Rectangle())
                // A tap, not a drag: the page under the chart still scrolls.
                .onTapGesture { location in
                    if let p = point(at: location.x, width: size.width) { picked = p.id }
                }
        }
        .accessibilityAdjustableAction { direction in
            let ids = trend.points.map(\.id)
            guard !ids.isEmpty else { return }
            let i = picked.flatMap { ids.firstIndex(of: $0) }
            switch direction {
            case .increment: picked = ids[min(ids.count - 1, (i ?? -1) + 1)]
            case .decrement: picked = ids[max(0, (i ?? ids.count) - 1)]
            @unknown default: break
            }
        }
    }

    private var span: (start: Double, length: Double) {
        let xs = trend.points.map { $0.date.timeIntervalSinceReferenceDate }
        let lo = xs.min() ?? 0, hi = xs.max() ?? 1
        let pad = max(6 * 3600, (hi - lo) * 0.04)
        return (lo - pad, max(1, hi - lo + 2 * pad))
    }

    private func x(_ date: Date, width: CGFloat) -> CGFloat {
        let s = span
        return Self.left + CGFloat((date.timeIntervalSinceReferenceDate - s.start) / s.length) * (width - Self.left - Self.right)
    }

    private func point(at px: CGFloat, width: CGFloat) -> ExerciseTrendPoint? {
        trend.points.min { abs(x($0.date, width: width) - px) < abs(x($1.date, width: width) - px) }
    }

    /// A round number of steps up to a little over the largest value.
    static func axis(top: Double) -> (max: Double, step: Double) {
        let raw = max(top, 1) * 1.12
        let steps: [Double] = [0.5, 1, 2, 5, 10, 20, 30, 45, 60, 90]
        let step = steps.first { raw / $0 <= 4.5 } ?? 90
        return ((raw / step).rounded(.up) * step, step)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let plot = CGRect(x: Self.left, y: Self.top, width: max(1, w - Self.left - Self.right), height: max(1, h - Self.top - Self.bottom))
        let axis = Self.axis(top: trend.top)
        func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat(v / axis.max) * plot.height }
        // The grid and the scale.
        var v = 0.0
        while v <= axis.max + 1e-6 {
            var line = Path()
            line.move(to: CGPoint(x: plot.minX, y: y(v))); line.addLine(to: CGPoint(x: plot.maxX, y: y(v)))
            ctx.stroke(line, with: .color(Color.primary.opacity(v == 0 ? 0.3 : 0.1)), lineWidth: v == 0 ? 1 : 0.75)
            let label = ctx.resolve(Text(ExerciseMeasureWords.value(v, trend.kind)).font(.system(size: 11, weight: .medium)).foregroundColor(.secondary))
            ctx.draw(label, at: CGPoint(x: plot.minX - 6, y: y(v)), anchor: .trailing)
            v += axis.step
        }
        // The dates: the first, the last, and one in the middle when there is room.
        let pts = trend.points
        var marks: [Int] = pts.isEmpty ? [] : [0]
        if pts.count > 2, w > 300 { marks.append(pts.count / 2) }
        if pts.count > 1 { marks.append(pts.count - 1) }
        for (k, i) in marks.enumerated() {
            let label = ctx.resolve(Text(L10n.monthDay(pts[i].date)).font(.system(size: 11, weight: .medium)).foregroundColor(.secondary))
            let anchor: UnitPoint = k == 0 ? .leading : (k == marks.count - 1 ? .trailing : .center)
            let px = k == 0 ? plot.minX : (k == marks.count - 1 ? plot.maxX : x(pts[i].date, width: w))
            ctx.draw(label, at: CGPoint(x: px, y: h - Self.bottom / 2), anchor: anchor)
        }
        // The picked point.
        let chosen = picked.flatMap { id in pts.first { $0.id == id } }
        if let chosen {
            var rule = Path()
            let px = x(chosen.date, width: w)
            rule.move(to: CGPoint(x: px, y: plot.minY)); rule.addLine(to: CGPoint(x: px, y: plot.maxY))
            ctx.stroke(rule, with: .color(Color.uxText.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        // The two lines: the first solid, the second dashed; a dot at each point, larger on the picked one.
        func series(_ value: (ExerciseTrendPoint) -> Double?, _ color: Color, dashed: Bool) {
            var line = Path()
            var drawing = false
            for p in pts {
                guard let val = value(p) else { continue }
                let pt = CGPoint(x: x(p.date, width: w), y: y(val))
                if drawing { line.addLine(to: pt) } else { line.move(to: pt); drawing = true }
            }
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: dashed ? [6, 4] : []))
            for p in pts {
                guard let val = value(p) else { continue }
                let r: CGFloat = chosen?.id == p.id ? 6.5 : 4.5
                let dot = CGRect(x: x(p.date, width: w) - r, y: y(val) - r, width: 2 * r, height: 2 * r)
                if dashed {
                    // The second line's points are rings, the first line's are filled: told apart without colour.
                    ctx.fill(Path(ellipseIn: dot), with: .color(Color.mgPaper))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(color), lineWidth: 2.5)
                } else {
                    ctx.fill(Path(ellipseIn: dot), with: .color(color))
                }
            }
        }
        series({ $0.first }, Color.mgSeries1, dashed: false)
        series({ $0.second }, Color.mgSeries2, dashed: true)
    }
}
