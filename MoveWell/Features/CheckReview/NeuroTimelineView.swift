// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The neurological tests by date ("Movement record"): choose a test, read down its recordings — the date, then the
// right and the left side's numbers next to each other, with the rows that describe how the movement went under their
// own heading — and, once a measure has values on two days, its line over the dates (right solid, left dashed).
// A recording's card opens its full result (the caller's destination).
//
// A record for the person and their doctor, never a grade: no score, no "better" or "worse", no normal range, no
// comparison with other people (MOVEWELL_SPEC §2.3); the line under the chart gives the two latest days as they are.
// Generic over the destination so that this file needs no album (checked on Linux: review-ui-typecheck.sh); the
// store-facing screen is NeuroTimelineScreen (Xcode only).

import SwiftUI

struct NeuroTimelineView<Destination: View>: View {
    let records: [CheckRecord]
    @ViewBuilder let destination: (NeuroTimelineEntry) -> Destination

    @State private var chosenKind: CheckKind?
    @State private var chosenRow: String?

    var body: some View {
        let kinds = NeuroTimeline.kinds(in: records)
        VStack(alignment: .leading, spacing: 14) {
            if let kind = chosenKind.flatMap({ kinds.contains($0) ? $0 : nil }) ?? kinds.first {
                let entries = NeuroTimeline.entries(records, kind: kind)
                if kinds.count > 1 { kindPicker(kinds, kind) }
                trendCard(entries)
                ForEach(entries) { entry in
                    NavigationLink { destination(entry) } label: { card(entry) }
                        .buttonStyle(.plain)
                        .accessibilityHint(tr("Opens the full result"))
                }
            } else {
                empty
            }
            Text(tr("What MoveYears measured in each recording, from the video or the screen: experimental estimates, not checked against a clinical examination. Recorded for the doctor and not scored: there are no normal values here, and a difference between two days can come from how the test was done that day. Sudden weakness, numbness, a drooping face or trouble speaking is an emergency."))
                .font(.footnote).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: chosenKind) { _, _ in chosenRow = nil }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("No neurological test recorded yet"), systemImage: "list.bullet.rectangle")
                .font(.headline).foregroundStyle(Color.uxText)
            Text(tr("After a test such as the arm test with finger to nose, each recording is listed here by date with what it measured on the right and the left side."))
                .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .mgCard(padding: 16)
    }

    /// The tests that have recordings, as chips.
    private func kindPicker(_ kinds: [CheckKind], _ current: CheckKind) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(kinds) { k in
                    let on = k == current
                    Button { chosenKind = k } label: {
                        Text(CheckCatalog.info(k).title).font(.subheadline.weight(.semibold)).lineLimit(1)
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

    /// A measure over the dates, once it has two days.
    @ViewBuilder private func trendCard(_ entries: [NeuroTimelineEntry]) -> some View {
        let rows = NeuroTimeline.trendRows(entries)
        if let row = chosenRow.flatMap({ id in rows.first { $0.id == id } }) ?? rows.first {
            let points = NeuroTimeline.trend(entries, row: row.id)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Over the dates")).font(.headline).foregroundStyle(Color.uxText)
                if rows.count > 1 {
                    Picker(tr("Measure"), selection: Binding(get: { row.id }, set: { chosenRow = $0 })) {
                        ForEach(rows) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: 44)
                } else {
                    Text(row.title).font(.subheadline.weight(.bold)).foregroundStyle(Color.uxText)
                }
                NeuroTrendChart(points: points, unit: row.unit)
                    .frame(height: 180)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("%@, over the dates", row.title))
                    .accessibilityValue(latestText(points, row))
                if points.contains(where: { $0.left != nil }) {
                    HStack(spacing: 14) {
                        legend(tr("Right"), Color.mgSeries1, dashed: false)
                        legend(tr("Left"), Color.mgSeries2, dashed: true)
                    }
                }
                Text(latestText(points, row)).font(.caption).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .mgCard(padding: 14)
        }
    }

    private func legend(_ name: String, _ color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height / 2))
                p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: dashed ? [5, 3] : []))
            }
            .frame(width: 22, height: 8)
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(Color.uxText)
        }
        .accessibilityElement(children: .combine)
    }

    /// The two latest days as they are (no "better", no "worse").
    private func latestText(_ points: [NeuroTrendPoint], _ row: NeuroMeasureRow) -> String {
        guard let last = points.last else { return "" }
        func pair(_ p: NeuroTrendPoint) -> String {
            p.left == nil && p.right != nil ? row.text(p.right) : tr("right %1$@, left %2$@", row.text(p.right), row.text(p.left))
        }
        guard points.count >= 2 else { return tr("%1$@: %2$@", L10n.date(last.date, .abbreviated), pair(last)) }
        let before = points[points.count - 2]
        return tr("%1$@: %2$@. Before, on %3$@: %4$@.", L10n.date(last.date, .abbreviated), pair(last), L10n.date(before.date, .abbreviated), pair(before))
    }

    private func card(_ e: NeuroTimelineEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.date(e.date, .long, time: .shortened)).font(.subheadline.weight(.bold)).foregroundStyle(Color.uxText)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
            }
            if let headline = e.headline {
                Text(headline).font(.title3.weight(.semibold)).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if e.rows.isEmpty {
                Text(e.pending ? tr("No numbers from this recording yet: its video has not been analysed, or nothing could be measured in it.")
                               : tr("Could not do it"))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                NeuroResultTable(rows: e.rows)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mgCard(padding: 14)
    }
}

/// A measure over the dates: one point a day, evenly spaced in order; right solid, left dashed.
struct NeuroTrendChart: View {
    let points: [NeuroTrendPoint]
    let unit: NeuroMeasureRow.Unit

    private static let left: CGFloat = 8, right: CGFloat = 8, top: CGFloat = 16, bottom: CGFloat = 20

    var body: some View {
        Canvas { ctx, size in
            let values = points.flatMap { [$0.right, $0.left].compactMap { $0 } }
            guard let least = values.min(), let most = values.max(), !points.isEmpty else { return }
            var lo = least, hi = most
            if hi - lo < 1e-9 { lo -= 1; hi += 1 }
            let pad = (hi - lo) * 0.15
            lo -= pad; hi += pad
            let plot = CGRect(x: Self.left, y: Self.top, width: max(1, size.width - Self.left - Self.right),
                              height: max(1, size.height - Self.top - Self.bottom))
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: size.height), cornerRadius: 8),
                     with: .color(Color.primary.opacity(0.05)))
            func x(_ i: Int) -> CGFloat {
                points.count == 1 ? plot.midX : plot.minX + plot.width * CGFloat(i) / CGFloat(points.count - 1)
            }
            func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat((v - lo) / (hi - lo)) * plot.height }
            func draw(_ value: (NeuroTrendPoint) -> Double?, _ color: Color, dashed: Bool) {
                var path = Path()
                var drawing = false
                for (i, p) in points.enumerated() {
                    guard let v = value(p) else { drawing = false; continue }
                    let pt = CGPoint(x: x(i), y: y(v))
                    if drawing { path.addLine(to: pt) } else { path.move(to: pt); drawing = true }
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(color))
                }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: dashed ? [5, 3] : []))
            }
            draw({ $0.right }, Color.mgSeries1, dashed: false)
            draw({ $0.left }, Color.mgSeries2, dashed: true)
            let topText = ctx.resolve(Text(NeuroMeasureRow.text(most, unit)).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
            ctx.draw(topText, at: CGPoint(x: size.width - 4, y: 8), anchor: .trailing)
            let bottomText = ctx.resolve(Text(NeuroMeasureRow.text(least, unit)).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
            ctx.draw(bottomText, at: CGPoint(x: size.width - 4, y: size.height - Self.bottom - 6), anchor: .trailing)
            if let first = points.first, let last = points.last {
                let a = ctx.resolve(Text(L10n.date(first.date, .abbreviated)).font(.system(size: 10)).foregroundColor(.secondary))
                ctx.draw(a, at: CGPoint(x: 4, y: size.height - 9), anchor: .leading)
                if points.count > 1 {
                    let b = ctx.resolve(Text(L10n.date(last.date, .abbreviated)).font(.system(size: 10)).foregroundColor(.secondary))
                    ctx.draw(b, at: CGPoint(x: size.width - 4, y: size.height - 9), anchor: .trailing)
                }
            }
        }
    }
}
