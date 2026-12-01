// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Checking an unattended timed test (five chair stands, the 4 m walk, the TUG): a family member or a health
// professional looks at the video frame by frame, sets the start and the end where the protocol puts them, and
// confirms. From then on the time counts as the standard value — the same rule a helper's stopwatch follows — and
// the record says who checked it and when. Until then the test has no standard value.

import SwiftUI
import AVFoundation

/// On a result: the check, or who did it.
struct TimingReviewSection: View {
    let record: CheckRecord

    var body: some View {
        if record.conditions?.proposed != nil {
            Section {
                if let review = record.timed?.review {
                    LabeledContent(tr("Checked by"), value: CheckCatalog.reviewerTitle(review.reviewer))
                    LabeledContent(tr("Checked on"), value: L10n.date(review.date, .abbreviated))
                    NavigationLink(tr("Check again")) { TimingReviewView(recordID: record.id) }
                } else {
                    Label(tr("Waiting for a check"), systemImage: "hourglass").font(.headline)
                    Text(tr("Done on your own: the app timed it from the video. It counts once a family member or a health professional has checked the start and the end, frame by frame."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    NavigationLink(tr("Check the timing")) { TimingReviewView(recordID: record.id) }
                        .font(.headline)
                }
            } header: {
                Text(tr("Timing"))
            }
        }
    }
}

struct TimingReviewView: View {
    let recordID: UUID
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var player = AVPlayer()
    @State private var duration = 0.0
    @State private var now = 0.0
    @State private var start: Double?
    @State private var end: Double?
    @State private var usedArms = false
    @State private var reviewer: Tester = .family
    @State private var observer: Any?
    @State private var loaded = false

    private var record: CheckRecord? { store.check(recordID) }
    private var fps: Double { 30 }

    var body: some View {
        Group {
            if let r = record {
                content(r)
            } else {
                ContentUnavailableView(tr("Result unavailable"), systemImage: "doc")
            }
        }
        .navigationTitle(tr("Check the timing"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear {
            if let observer { player.removeTimeObserver(observer) }
            player.pause()
        }
    }

    @ViewBuilder private func content(_ r: CheckRecord) -> some View {
        List {
            Section {
                PlayerLayerView(player: player)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                VStack(spacing: 10) {
                    Slider(value: Binding(get: { now }, set: { seek($0) }), in: 0...max(duration, 0.1))
                    Text(L10n.number(now, digits: 2) + " s").font(.title3.monospacedDigit().weight(.semibold))
                    HStack(spacing: 12) {
                        stepButton("backward.frame.fill", -1)
                        Button { player.rate == 0 ? player.play() : player.pause() } label: {
                            Image(systemName: "playpause.fill").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        stepButton("forward.frame.fill", 1)
                    }
                    Text(tr("Play, pause, then step one frame at a time.")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                Text(Self.startRule(r.kind)).font(.subheadline)
                HStack {
                    LabeledContent(tr("Start"), value: start.map { L10n.number($0, digits: 2) + " s" } ?? "—")
                    Button(tr("Go there")) { if let start { seek(start) } }.disabled(start == nil)
                    Button(tr("Set here")) { start = now }
                }
                .buttonStyle(.bordered)
                Text(Self.endRule(r.kind)).font(.subheadline)
                HStack {
                    LabeledContent(tr("End"), value: end.map { L10n.number($0, digits: 2) + " s" } ?? "—")
                    Button(tr("Go there")) { if let end { seek(end) } }.disabled(end == nil)
                    Button(tr("Set here")) { end = now }
                }
                .buttonStyle(.bordered)
                if let s = start, let e = end, e > s {
                    LabeledContent(tr("Time"), value: CheckCatalog.seconds(e - s)).font(.headline)
                }
                if r.conditions?.proposed?.startSource == "estimated" {
                    Text(tr("The start beep was not heard by the microphone: the start is when it was played plus the delay iOS reports. If the person clearly starts moving before it, set the start where the movement begins."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text(tr("Start and end"))
            }
            if r.kind == .chair5 {
                Section {
                    Toggle(tr("The arms were used to stand up (on the chair or the thighs)"), isOn: $usedArms)
                    if r.conditions?.proposed?.armsSeen == true {
                        Text(tr("The live view saw a wrist at hip height while standing up. Please look."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section(tr("Who is checking")) {
                Picker(tr("Who is checking"), selection: $reviewer) {
                    Text(CheckCatalog.reviewerTitle(.family)).tag(Tester.family)
                    Text(CheckCatalog.reviewerTitle(.professional)).tag(Tester.professional)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Button { save(r) } label: {
                    Text(tr("Confirm the timing")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.uxFilled)
                .disabled(!(start != nil && end != nil && (end ?? 0) > (start ?? 0)))
            } footer: {
                Text(tr("Confirmed, the time counts like a stopwatch time; the report says it was timed from the video and who checked it."))
            }
        }
    }

    private func stepButton(_ symbol: String, _ frames: Int) -> some View {
        Button {
            player.pause()
            seek(now + Double(frames) / fps)
        } label: {
            Image(systemName: symbol).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }

    private func load() {
        guard !loaded, let r = record, let id = r.memoryID, let m = store.memory(id) else { return }
        loaded = true
        let item = AVPlayerItem(url: LocalFiles.url(m.filename))
        player.replaceCurrentItem(with: item)
        Task { @MainActor in
            if let d = try? await item.asset.load(.duration) { duration = d.seconds.isFinite ? d.seconds : 0 }
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { t in
            Task { @MainActor in now = t.seconds }
        }
        if let review = r.timed?.review {
            start = review.start
            end = review.end
            usedArms = review.usedArms ?? false
            reviewer = review.reviewer
        } else {
            start = r.conditions?.proposed?.start
            end = r.conditions?.proposed?.end
            usedArms = r.conditions?.proposed?.armsSeen ?? false
        }
        if let e = end { seek(e) } else if let s = start { seek(s) }
    }

    private func seek(_ t: Double) {
        let c = min(max(0, t), max(duration, t))
        now = c
        player.seek(to: CMTime(seconds: c, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func save(_ r: CheckRecord) {
        guard let s = start, let e = end, e > s else { return }
        var next = r
        var timed = r.timed ?? TimedResult()
        timed.review = VideoTimingReview(start: s, end: e, reviewer: reviewer, date: Date(), usedArms: r.kind == .chair5 ? usedArms : nil)
        timed.seconds = ((e - s) * 100).rounded() / 100
        if r.kind == .chair5 {
            next.conditions?.usedArms = usedArms
            timed.unable = usedArms ? true : nil
        }
        next.timed = timed
        store.saveCheck(next)
        dismiss()
    }

    static func startRule(_ kind: CheckKind) -> String {
        tr("Start: Go, the moment of the start beep (the video has no sound, so the app marks it).")
    }

    static func endRule(_ kind: CheckKind) -> String {
        switch kind {
        case .chair5: return tr("End: the first frame standing fully upright after the fifth stand.")
        case .walk4m: return tr("End: the first frame with the heel of the leading foot past the 4 m line.")
        case .tug: return tr("End: the first frame seated back on the chair.")
        default: return tr("End: the end of the test.")
        }
    }
}

extension CheckCatalog {
    /// Who checked an unattended test's timing.
    static func reviewerTitle(_ t: Tester) -> String {
        switch t {
        case .professional: return tr("a health professional")
        default: return tr("a family member or friend")
        }
    }
}
