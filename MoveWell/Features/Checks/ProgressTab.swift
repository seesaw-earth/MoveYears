// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The trends, one half of the Records tab (Features/Dashboard/RecordsTab.swift): each test over time, with the guideline lines that matter for the chosen standards,
// and the latest change judged against the test's measurement error (only changes beyond it are called
// changes). Standard values are filled dots; video-only estimates are open dots and never joined to the line.

import SwiftUI
import Charts

struct ProgressTab: View {
    @EnvironmentObject private var store: LocalStore
    @State private var report = false

    // The dual-task TUG and the turn on the spot are recorded for the doctor, not charted as a trend.
    private let kinds: [CheckKind] = [.walk4m, .tug, .chair5, .chair30, .balance, .armCurl, .step2min, .sitReach, .backScratch]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = CheckSummary(store: store) {
                    if s.records.filter({ $0.kind.isTest }).isEmpty {
                        ContentUnavailableView(tr("No results yet"), systemImage: "chart.xyaxis.line",
                                               description: Text(tr("Results of the tests in Checks appear here, so changes over months can be seen.")))
                    }
                    ForEach(kinds) { kind in
                        if s.records.contains(where: { $0.kind == kind }) { MeasureTrendCard(kind: kind, summary: s) }
                    }
                }
                NavigationLink { MovementTrendsScreen() } label: {
                    row(tr("Movement in each video"), tr("Speeds, joint ranges and left–right balance measured in every recording (descriptive)."),
                        symbol: "figure.walk.motion")
                }
                .buttonStyle(.plain)
                // The recorded exercises' own measures, day by day (Features/ExerciseReview). Not test results: video
                // estimates of how far the person moved while following a figure; never in the report for the doctor.
                if store.album.memories.contains(where: { $0.exercise != nil }) {
                    NavigationLink { ExerciseTrendsScreen() } label: {
                        row(tr("Recorded exercises"), tr("How far you moved in each recorded exercise, day by day (video estimates)."),
                            symbol: UXArea.exercise.symbol)
                    }
                    .buttonStyle(.plain)
                }
                // The neurological tests by date: what each recording measured, right and left (Features/CheckReview).
                // A record for the doctor, not a trend of scores: nothing is graded.
                if store.checks.contains(where: { NeuroTimeline.kinds.contains($0.kind) }) {
                    NavigationLink { NeuroTimelineScreen() } label: {
                        row(tr("Movement record"), tr("The neurological tests by date: what each recording measured on the right and the left side (recorded, not scored)."),
                            symbol: "hand.raised")
                    }
                    .buttonStyle(.plain)
                }
                if DisplayPolicy.showsMovementChecks { MotorTrendsSection() }
                // Several days of the training diary and their videos, as one folder for the Mac (Features/Exchange).
                NavigationLink { ExchangeExportScreen() } label: {
                    row(tr("Export for the Mac"), tr("Several days of your training diary and their videos, as one folder."),
                        symbol: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                // The report is the checks' own: its button wears Checks' indigo on this teal page, as a row that leads to
                // another function wears that function's chip.
                Button { report = true } label: {
                    Label(tr("Report for the doctor"), systemImage: "doc.richtext").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.uxFilled)
                .uxArea(.checks)
            }
            .padding()
        }
        .background(Color.mgPaper)
        // One half of the Records tab (RecordsTab).
        .navigationTitle(tr("Records"))
        .sheet(isPresented: $report) { NavigationStack { ClinicianReportView() }.environmentObject(store) }
    }

    /// A row that leads to more of the records: its symbol on Records' chip, what it holds, and where it goes.
    private func row(_ title: String, _ supporting: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            UXSymbolChip(systemImage: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.uxText)
                Text(supporting).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                .accessibilityHidden(true)
        }
        .mgCard(padding: 14)
    }
}

struct MeasureTrendCard: View {
    let kind: CheckKind
    let summary: CheckSummary

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
        let standard: Bool
    }

    private var points: [Point] {
        summary.records.filter { $0.kind == kind }.compactMap { r in
            if let v = summary.scored(r) { return Point(id: r.id, date: r.date, value: v, standard: true) }
            guard let v = r.video else { return nil }
            switch kind {
            case .walk4m: return v.walk?.speed_mps.map { Point(id: r.id, date: r.date, value: $0, standard: false) }
            case .chair30: return v.chair?.count.map { Point(id: r.id, date: r.date, value: Double($0), standard: false) }
            case .tug, .chair5, .armCurl, .step2min, .sitReach, .backScratch: return v.primary.map { Point(id: r.id, date: r.date, value: $0, standard: false) }
            default: return nil
            }
        }
    }

    private struct RefLine: Identifiable {
        let value: Double
        let label: String
        var id: String { label }
    }

    /// The reference lines drawn for this measure under the chosen standards.
    private var lines: [RefLine] {
        let std = summary.std, asia = summary.region == .asia
        func v(_ id: String) -> Double? { std.cutoff(id)?.value }
        var out: [RefLine] = []
        switch kind {
        case .tug:
            if let x = v("tug.steadi") { out.append(RefLine(value: x, label: "STEADI")) }
            if let x = v("tug.wfg") { out.append(RefLine(value: x, label: asia ? "WS/T 887" : "WFG")) }
        case .walk4m:
            if let x = v("gait.wfg") { out.append(RefLine(value: x, label: asia ? "WS/T 887" : "WFG")) }
            if asia, let x = v("gait.awgs") { out.append(RefLine(value: x, label: "AWGS")) }
        case .chair5:
            if let x = v(asia ? "chair5.awgs" : "chair5.ewgsop2") { out.append(RefLine(value: x, label: asia ? "AWGS" : "EWGSOP2")) }
            if let x = v("chair5.icope") { out.append(RefLine(value: x, label: "ICOPE")) }
        case .chair30:
            if let age = summary.person.map({ $0.ageValue() }), let limit = Scoring.chair30Limit(std, age: age, sex: summary.sex) {
                out.append(RefLine(value: Double(limit), label: "STEADI"))
            }
        default: break
        }
        return out
    }

    private var unitTitle: String {
        switch kind {
        case .tug, .chair5: return tr("seconds (lower is better)")
        case .walk4m: return tr("metres per second (higher is better)")
        case .chair30: return tr("stands in 30 s (higher is better)")
        case .balance: return tr("SPPB balance points, 0 to 4")
        case .armCurl: return tr("curls in 30 s (higher is better)")
        case .step2min: return tr("right-knee lifts in 2 min (higher is better)")
        case .sitReach: return tr("cm past the toes (higher is better)")
        case .backScratch: return tr("cm of fingertip overlap (higher is better)")
        default: return ""
        }
    }

    var body: some View {
        let pts = points
        let std = pts.filter(\.standard)
        VStack(alignment: .leading, spacing: 10) {
            Text(CheckCatalog.info(kind).title).font(.mgSection).foregroundStyle(Color.mgInk)
            Text(unitTitle).font(.subheadline).foregroundStyle(.secondary)
            Chart {
                ForEach(lines) { l in
                    RuleMark(y: .value(tr("Reference"), l.value))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text(verbatim: l.label).font(.caption2).foregroundStyle(.secondary)
                        }
                }
                ForEach(std) { p in
                    LineMark(x: .value(tr("Date"), p.date), y: .value(tr("Value"), p.value))
                        .foregroundStyle(Color.mgSeries1)
                    PointMark(x: .value(tr("Date"), p.date), y: .value(tr("Value"), p.value))
                        .foregroundStyle(Color.mgSeries1)
                        .symbolSize(80)
                }
                ForEach(pts.filter { !$0.standard }) { p in
                    PointMark(x: .value(tr("Date"), p.date), y: .value(tr("Value"), p.value))
                        .symbol {
                            Circle().strokeBorder(Color.mgSeries2, lineWidth: 2).frame(width: 10, height: 10)
                        }
                }
            }
            .frame(height: 190)
            .accessibilityLabel(tr("%1$@ over time", CheckCatalog.info(kind).title))
            HStack(spacing: 14) {
                Label { Text(tr("Timed the standard way")) } icon: { Circle().fill(Color.mgSeries1).frame(width: 9, height: 9) }
                if pts.contains(where: { !$0.standard }) {
                    Label { Text(tr("Video estimate only (experimental)")) } icon: { Circle().strokeBorder(Color.mgSeries2, lineWidth: 2).frame(width: 9, height: 9) }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let last = summary.records.last(where: { $0.kind == kind && summary.scored($0) != nil }), let c = summary.change(for: last) {
                Text(changeLine(c.result)).font(.body)
            }
        }
        .mgCard(padding: 16, radius: 20)
    }

    private func changeLine(_ c: ChangeResult) -> String {
        switch c.direction {
        case "better": return tr("Latest result: better than last time by more than the measurement error.")
        case "worse": return tr("Latest result: worse than last time by more than the measurement error.")
        default: return tr("Latest result: within the measurement error of last time.")
        }
    }
}

/// MoveGrow's per-video kinematic trends, kept as a descriptive view.
struct MovementTrendsScreen: View {
    @State private var metric: TrendMetric = .activity
    @State private var byDay = false
    @State private var byAge = false

    var body: some View {
        ScrollView {
            KinematicTrendsSection(metric: $metric, byDay: $byDay, byAge: $byAge).padding()
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Movement in each video"))
    }
}
