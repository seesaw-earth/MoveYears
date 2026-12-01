// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// One video test, by day: the latest day's videos side by side (trial 1, 2, …, the one that counts marked), its
// result, and two ways to do it again — record it now (as the day's next trial), or choose videos filmed earlier —
// with the 3D guide to how it is done (TestGuideView); then the earlier days. Plus the home screen's pieces: the
// test tile (the counted video, how many videos that day, a video still being analysed, a new result, a small
// trend) and the small icon that stands for a questionnaire or a measurement (with how long ago it was done).
// Days are worked out from the records (TestSessions.swift).

import SwiftUI

/// Which test to start, and how.
struct TestStart: Identifiable, Hashable {
    let kind: CheckKind
    /// From videos chosen in Photos instead of one recorded now.
    var importing = false
    /// The trial number on the day (2 when the test was already done today).
    var trial = 1
    var id: String { kind.rawValue + (importing ? ".import" : ".record.\(trial)") }
}

struct TestHubView: View {
    let kind: CheckKind
    @EnvironmentObject private var store: LocalStore
    @State private var start: TestStart?
    @State private var openRecord: UUID?

    var body: some View {
        let info = CheckCatalog.info(kind)
        let summary = CheckSummary(store: store)
        let sessions = TestSessions.of(kind, records: store.checks, summary: summary)
        let today = sessions.first.flatMap { $0.isToday ? $0 : nil }
        List {
            Section {
                if let s = sessions.first {
                    latest(s)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: CheckCatalog.symbol(kind))
                            .font(.title2)
                            .foregroundStyle(Color.uxChecks)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(Color.uxChecksSoft))
                            .accessibilityHidden(true)
                        Text(tr("Not done yet")).font(.headline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                HStack(spacing: 10) {
                    Button { start = TestStart(kind: kind, trial: (today?.records.count ?? 0) + 1) } label: {
                        Label(kind.isTouch ? (today == nil ? tr("Start the test") : tr("Do it again")) : (today == nil ? tr("Record now") : tr("Record again")),
                              systemImage: kind.isTouch ? "hand.tap.fill" : "video.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.uxFilled)
                    if kind.importable {
                        Button { start = TestStart(kind: kind, importing: true) } label: {
                            Label(tr("Choose videos"), systemImage: "photo.on.rectangle")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .tint(Color.uxChecks)
                if kind == .walk4m, let today, today.records.count == 1 {
                    Text(tr("The SPPB walks twice; the faster walk counts. Record the second walk now."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if TestGuide.has(kind) {
                Section {
                    NavigationLink { TestGuideView(kind: kind) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("See how it is done")).font(.headline).foregroundStyle(Color.mgInk)
                                Text(tr("A 3D figure shows the movement, where the phone goes and the common mistakes."))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "play.rectangle.fill").foregroundStyle(Color.uxChecks)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            Section {
                Text(info.shows).font(.body)
                if !info.camera.isEmpty {
                    Label { Text(info.camera).font(.subheadline) } icon: { Image(systemName: "iphone") }
                        .foregroundStyle(.secondary)
                }
                LabeledContent(tr("Takes about"), value: tr("%lld min", info.minutes))
                Text(verbatim: info.source).font(.caption).foregroundStyle(.secondary)
            } header: {
                Text(tr("About this test"))
            }
            if sessions.count > 1 {
                Section(tr("Earlier days")) {
                    ForEach(sessions.dropFirst()) { earlier($0) }
                }
            }
        }
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openRecord) { CheckResultView(recordID: $0) }
        .fullScreenCover(item: $start) { s in
            NavigationStack { SingleCheckView(kind: s.kind, importing: s.importing, trial: s.trial) }.environmentObject(store)
        }
    }

    /// The latest day: one video large, several side by side; then the day's result.
    private func latest(_ s: TestSession) -> some View {
        let counted = s.counted
        let analysing = counted.memoryID.map { store.analyzing.contains($0) } ?? false
        return VStack(alignment: .leading, spacing: 10) {
            Text(s.records.count > 1 ? tr("%1$@ · %2$lld times", L10n.date(s.day, .long), s.records.count) : L10n.date(s.day, .long))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if kind.isTouch {
                EmptyView()                        // no video: the drawing and the numbers are in the result
            } else if s.records.count == 1 {
                if counted.memoryID != nil {
                    Button { openRecord = counted.id } label: { TrialCard(record: counted, number: nil, counts: false, large: true) }
                        .buttonStyle(.plain)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(s.records.enumerated()), id: \.element.id) { i, r in
                            Button { openRecord = r.id } label: {
                                TrialCard(record: r, number: i + 1, counts: r.id == counted.id, large: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Button { openRecord = counted.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(TestTile.valueLine(counted, analysing: analysing))
                        .font(.title2.weight(.semibold)).foregroundStyle(Color.mgInk)
                    if CheckCatalog.value(counted) == nil, CheckCatalog.videoValue(counted) != nil {
                        Text(tr("Video estimate · experimental")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxCautionText)
                    }
                    if s.records.count > 1 {
                        Text(TestSessions.rule(kind)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(L10n.ago(s.latest.date)).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    /// An earlier day: its date and result, and a strip of its videos when there are several.
    private func earlier(_ s: TestSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { openRecord = s.counted.id } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TestTile.valueLine(s.counted, analysing: false)).font(.body).foregroundStyle(Color.mgInk)
                        Text(s.records.count > 1 ? tr("%1$@ · %2$lld times", L10n.date(s.day, .long), s.records.count) : L10n.date(s.day, .long))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if s.records.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(s.records.enumerated()), id: \.element.id) { i, r in
                            Button { openRecord = r.id } label: {
                                TrialCard(record: r, number: i + 1, counts: r.id == s.counted.id, large: false, compact: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// One video of a day: its first frame (with the analysis ring while it is analysed), which trial it was, its
/// value, and whether it is the one that counts.
struct TrialCard: View {
    let record: CheckRecord
    /// Trial 1, 2, … (nil when it is the day's only video).
    let number: Int?
    let counts: Bool
    let large: Bool
    var compact = false
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        let memory = record.memoryID.flatMap { store.memory($0) }
        let analysing = memory.map { store.analyzing.contains($0.id) } ?? false
        let width: CGFloat? = large ? nil : (compact ? 112 : 168)
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                if let memory {
                    Thumbnail(filename: memory.thumbnail, maxPixel: large ? 700 : 360)
                } else {
                    ZStack {
                        Color.uxChecksSoft
                        Image(systemName: CheckCatalog.symbol(record.kind)).font(.title2).foregroundStyle(Color.uxChecks)
                    }
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if memory != nil, !compact {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: large ? 40 : 28))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.35))
                }
            }
            .overlay(alignment: .topLeading) {
                if counts, !compact { PictureChip(text: tr("Counts"), symbol: "checkmark", strong: true).padding(6) }
                else if store.newVideoResults.contains(record.id) { PictureChip(text: tr("New"), strong: true).padding(6) }
            }
            .overlay(alignment: .topTrailing) {
                if let memory, analysing { AnalysisBadge(memoryID: memory.id, monitor: store.monitor).padding(6) }
            }
            .clipShape(RoundedRectangle(cornerRadius: large ? 12 : 10, style: .continuous))
            .overlay {
                if counts, !large {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.uxChecks, lineWidth: 2)
                }
            }
            if !large {
                VStack(alignment: .leading, spacing: 1) {
                    if let number {
                        Text(tr("Trial %lld", number)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Text(TestTile.valueLine(record, analysing: analysing))
                        .font((compact ? Font.caption : Font.subheadline).weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.mgInk)
                        .lineLimit(2)
                }
            }
        }
        .frame(width: width)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibility(analysing))
    }

    private func accessibility(_ analysing: Bool) -> String {
        var parts: [String] = []
        if let number { parts.append(tr("Trial %lld", number)) }
        parts.append(TestTile.valueLine(record, analysing: analysing))
        if counts { parts.append(tr("Counts")) }
        return parts.joined(separator: ", ")
    }
}

/// A test on the home screen: the video the latest day's result rests on (or the test's picture), how many videos
/// that day, a ring while one of its videos is analysed, "New" when an estimate has not been seen; its name, the
/// result, how long ago, and a small trend of the latest days.
struct TestTile: View {
    let kind: CheckKind
    @EnvironmentObject private var store: LocalStore

    /// The value to show: the standard one, else the video's estimate, else what is happening.
    static func valueLine(_ r: CheckRecord, analysing: Bool) -> String {
        if let v = CheckCatalog.value(r) { return v }
        if let v = CheckCatalog.videoValue(r) { return v }
        if analysing { return tr("Analysing the video…") }
        if [.tremor, .armDrift, .handMoves, .footMoves].contains(r.kind) { return tr("Recorded") }
        return r.memoryID == nil ? tr("No result") : tr("No estimate from the video")
    }

    var body: some View {
        let info = CheckCatalog.info(kind)
        let summary = CheckSummary(store: store)
        let sessions = TestSessions.of(kind, records: store.checks, summary: summary)
        let session = sessions.first
        let shown = session?.counted
        let memory = shown?.memoryID.flatMap { store.memory($0) }
        // Any video of this test still being analysed (an older day's included).
        let busy = sessions.flatMap(\.videoIDs).filter { store.analyzing.contains($0) }
        let isNew = session?.records.contains { store.newVideoResults.contains($0.id) } ?? false
        let videos = session?.videoIDs.count ?? 0
        let trend = TestSessions.trend(sessions, summary: summary)
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let memory {
                    Thumbnail(filename: memory.thumbnail, maxPixel: 400)
                } else {
                    ZStack {
                        Color.uxChecksSoft
                        Image(systemName: CheckCatalog.symbol(kind))
                            .font(.system(size: 34))
                            .foregroundStyle(Color.uxChecks)
                    }
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    if isNew { PictureChip(text: tr("New"), strong: true) }
                    if videos > 1 { PictureChip(text: "\(videos)", symbol: "square.stack.fill") }
                }
                .padding(6)
            }
            .overlay(alignment: .topTrailing) {
                if let first = busy.first {
                    HStack(spacing: 3) {
                        if busy.count > 1 { PictureChip(text: "\(busy.count)") }
                        AnalysisBadge(memoryID: first, monitor: store.monitor)
                    }
                    .padding(6)
                }
            }
            .clipped()
            VStack(alignment: .leading, spacing: 3) {
                Text(info.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mgInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let shown, let session {
                    Text(Self.valueLine(shown, analysing: shown.memoryID.map { store.analyzing.contains($0) } ?? false))
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.mgInk)
                        .lineLimit(1)
                    Text(L10n.ago(session.latest.date)).font(.footnote).foregroundStyle(.secondary)
                    if trend.count > 1 { MiniTrend(values: trend).padding(.top, 2) }
                } else {
                    Text(tr("Not done yet")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.mgCard)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibility(isNew: isNew, videos: videos, busy: busy.count))
    }

    private func accessibility(isNew: Bool, videos: Int, busy: Int) -> String {
        var parts: [String] = []
        if isNew { parts.append(tr("New result")) }
        if videos > 1 { parts.append(tr("%lld videos that day", videos)) }
        if busy > 0 { parts.append(busy == 1 ? tr("1 video being analysed") : tr("%lld videos being analysed", busy)) }
        return parts.joined(separator: ", ")
    }
}

/// A questionnaire or measurement as a small round icon with its name and how long ago it was done. A gold dot
/// marks one that guidelines say is due again.
struct SmallCheckIcon: View {
    let title: String
    let symbol: String
    let last: Date?
    var due = false

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.uxChecks)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.uxChecksSoft))
                .overlay(alignment: .topTrailing) {
                    if due {
                        Circle().fill(Color.uxCautionMark).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Color.mgCard, lineWidth: 2))
                    }
                }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.mgInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(last.map { L10n.ago($0) } ?? tr("Not done yet"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(due ? tr("Due again") : "")
    }
}
