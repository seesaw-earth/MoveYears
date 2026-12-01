// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Processing is a ring: progress and time left. Shown as a floating pill above the album and the checks
// (Liquid Glass on iOS 26), as the processing panel when the pill is tapped (every video in the queue, pause,
// only while charging, notifications), and on iOS 26 as the system Live Activity of the continued background task
// (BackgroundWork).

import SwiftUI

extension View {
    /// Liquid Glass on iOS 26, a material elsewhere.
    @ViewBuilder func mgGlass<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
        #else
        self.background(.regularMaterial, in: shape)
        #endif
    }
}

// MARK: - Pill

struct ProcessingPill: View {
    @ObservedObject var monitor: AnalysisMonitor
    @ObservedObject var importer: BatchImporter
    var open: () -> Void
    @State private var hiddenBatch: [UUID]?

    var body: some View {
        let batch = monitor.batch
        let importing = importer.isImporting
        // An import that finished with something to say (not added, no filming date) keeps the pill until the panel
        // is opened: the processing sheet no longer opens by itself after Photos (UX roadmap 2.2).
        let note = importNote
        let visible = importing || note != nil || (batch.map { !($0.isComplete && hiddenBatch == $0.ids) } ?? false)
        Group {
            if visible {
                Button(action: open) {
                    HStack(spacing: 10) {
                        if let note, !importing {
                            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                            Text(note).font(.subheadline.weight(.semibold))
                        } else if let batch, batch.isComplete, !importing {
                            Text(batch.total == 1 ? tr("Video ready") : tr("%lld videos ready", batch.total))
                                .font(.subheadline.weight(.semibold))
                        } else {
                            StatRing(value: importing ? importer.fraction : (batch?.fraction ?? 0), size: 26)
                            Text(text(batch)).font(.subheadline.weight(.semibold).monospacedDigit())
                                .contentTransition(.numericText())
                        }
                    }
                    .foregroundStyle(Color.mgInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .mgGlass(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityLabel(note.map { tr("%@. Opens the details.", $0) } ?? accessibility(batch))
            }
        }
        .animation(.spring(duration: 0.35), value: visible)
        .task(id: batch?.isComplete == true && !importing) {
            // A finished batch stays visible for a moment, then gets out of the way.
            guard let batch, batch.isComplete, !importing else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { hiddenBatch = batch.ids }
        }
    }

    /// What the finished import has to say first: videos that could not be added, then too long, then undated.
    private var importNote: String? {
        guard let s = importer.state, s.finished else { return nil }
        if s.failed > 0 { return s.failed == 1 ? tr("1 video couldn’t be added") : tr("%lld videos couldn’t be added", s.failed) }
        if s.skippedForLength > 0 {
            return s.skippedForLength == 1 ? tr("1 video not added: over 20 minutes in total")
                                           : tr("%lld videos not added: over 20 minutes in total", s.skippedForLength)
        }
        if s.undated > 0 { return s.undated == 1 ? tr("1 video needs a filming date") : tr("%lld videos need a filming date", s.undated) }
        return nil
    }

    private func text(_ batch: BatchProgress?) -> String {
        if let s = importer.state, !s.finished { return "\(min(s.done + 1, s.total))/\(s.total)" }
        return batch?.shortText ?? ""
    }

    private func accessibility(_ batch: BatchProgress?) -> String {
        if importer.isImporting { return tr("Adding videos") }
        guard let batch else { return "" }
        return batch.isComplete ? (batch.total == 1 ? tr("Video ready") : tr("%lld videos ready", batch.total))
            : tr("Analysing video %1$lld of %2$lld", min(batch.finished + 1, batch.total), batch.total)
    }
}

// MARK: - Panel

/// The processing panel, opened from the pill or the home screen: the batch's progress, every video in the queue
/// (analysing, waiting, not analysed with Retry, just finished — a test's video opens its result), and what the
/// person controls: pause, only while charging, notifications. It says plainly what iOS allows in the background.
struct ProcessingSheet: View {
    @ObservedObject var monitor: AnalysisMonitor
    @ObservedObject var importer: BatchImporter
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var openRecord: UUID?
    @State private var notify = AnalysisNotifier.enabled

    var body: some View {
        let items = store.processingItems()
        let active = items.filter(\.isActive)
        let failed = items.filter { $0.state == .failed }
        let done = items.filter { $0.state == .done }
        // Analysis when asked: videos nobody asked for yet are not in the queue; the panel says so and where to ask.
        let unasked = store.analysisDays().reduce(0) { $0 + $1.toAnalyse }
        NavigationStack {
            List {
                Section { header(active: active.count, unasked: unasked) }
                if unasked > 0 {
                    Section {
                        Text(unasked == 1 ? tr("1 video is not analysed yet: open Records and tap Analyse beside its day.")
                                          : tr("%lld videos are not analysed yet: open Records and tap Analyse beside the day.", unasked))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if store.analysisHeld && !active.isEmpty {
                    Section {
                        Label(store.analysisPausedByUser ? tr("Analysis is paused.") : tr("Waiting for the charger."),
                              systemImage: store.analysisPausedByUser ? "pause.circle" : "bolt.circle")
                            .font(.headline)
                        Button(store.analysisPausedByUser ? tr("Continue analysing") : tr("Analyse now, without charging")) {
                            if store.analysisPausedByUser { store.setAnalysisPaused(false) } else { store.setAnalyseOnlyWhileCharging(false) }
                        }
                        .font(.headline)
                    }
                }
                if !active.isEmpty {
                    Section(tr("In the queue")) { ForEach(active) { row($0) } }
                }
                if !failed.isEmpty {
                    Section {
                        ForEach(failed) { row($0) }
                    } header: {
                        Text(tr("Not analysed"))
                    } footer: {
                        Text(tr("The videos themselves are safe. Retry, or analyse them again later from Records."))
                    }
                }
                if !done.isEmpty {
                    Section(tr("Just finished")) { ForEach(done) { row($0) } }
                }
                importNotes
                Section {
                    Toggle(tr("Pause analysis"), isOn: Binding(get: { store.analysisPausedByUser },
                                                               set: { store.setAnalysisPaused($0) }))
                    Toggle(tr("Analyse only while charging"), isOn: Binding(get: { store.analyseOnlyWhileCharging },
                                                                            set: { store.setAnalyseOnlyWhileCharging($0) }))
                    Toggle(tr("Notify me when videos are analysed"), isOn: Binding(get: { notify }, set: { on in
                        notify = on
                        Task { @MainActor in notify = await AnalysisNotifier.setEnabled(on) }
                    }))
                } header: {
                    Text(tr("Background analysis"))
                } footer: {
                    Text(tr("You can leave MoveYears or lock the iPhone: the analysis carries on for a while. When iOS stops it, it continues while the iPhone charges or when you open MoveYears, from where it stopped. Notifications never show a result."))
                }
            }
            .navigationTitle(tr("Video analysis"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            .navigationDestination(item: $openRecord) { CheckResultView(recordID: $0) }
        }
        .onDisappear { importer.clearIfFinished() }
    }

    /// The batch's ring, percentage and time left, or what the queue is doing.
    private func header(active: Int, unasked: Int) -> some View {
        let b = monitor.batch
        let importing = importer.isImporting
        let fraction = importing && (b?.fraction ?? 0) == 0 ? importer.fraction : (b?.fraction ?? 0)
        let complete = b?.isComplete == true && !importing
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.uxRecords.opacity(0.15), lineWidth: 8)
                Circle().trim(from: 0, to: complete ? 1 : max(0.005, min(1, fraction)))
                    .stroke(Color.uxRecords, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: fraction)
                if complete {
                    Image(systemName: "checkmark").font(.title2.weight(.semibold)).foregroundStyle(Color.uxRecords)
                } else {
                    Text(L10n.percent((fraction * 100).rounded(.down) / 100))
                        .font(.headline.monospacedDigit()).foregroundStyle(Color.mgInk)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(active: active, complete: complete, unasked: unasked)).font(.headline).foregroundStyle(Color.mgInk)
                if let b, !complete {
                    Text(b.paused ? tr("Paused") : (b.remainingSeconds.flatMap(AnalysisProgress.eta).map { tr("%@ left", $0) } ?? "…"))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func headline(active: Int, complete: Bool, unasked: Int) -> String {
        if importer.isImporting { return tr("Adding videos") }
        if active == 0 {
            // "All videos are analysed" only when that is so: videos that wait to be asked for are not analysed.
            if unasked > 0 { return tr("Nothing is being analysed") }
            return complete || monitor.batch != nil ? tr("All videos are analysed") : tr("Nothing to analyse")
        }
        return active == 1 ? tr("1 video to analyse") : tr("%lld videos to analyse", active)
    }

    @ViewBuilder private func row(_ item: ProcessingItem) -> some View {
        let record = store.check(forMemory: item.id)
        let line = ProcessingRowLine(item: item, monitor: monitor)
        if let record {
            Button { openRecord = record.id } label: { line }
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) { retry(item) }
        } else {
            line.overlay(alignment: .trailing) { retry(item) }
        }
    }

    @ViewBuilder private func retry(_ item: ProcessingItem) -> some View {
        if item.state == .failed {
            Button(tr("Retry")) { store.analyze(item.id) }
                .buttonStyle(.bordered)
                .tint(Color.uxRecords)
        }
    }

    /// What the last import of videos left behind (no date, too long, could not be added).
    @ViewBuilder private var importNotes: some View {
        if let s = importer.state, s.finished, s.skippedForLength > 0 || s.failed > 0 || s.undated > 0 {
            Section {
                if s.undated > 0 {
                    Text(s.undated == 1 ? tr("1 video needs a filming date") : tr("%lld videos need a filming date", s.undated))
                        .foregroundStyle(Color.uxCautionText)
                }
                if s.skippedForLength > 0 {
                    Text(s.skippedForLength == 1 ? tr("1 video not added: over 20 minutes in total")
                                                 : tr("%lld videos not added: over 20 minutes in total", s.skippedForLength))
                }
                if s.failed > 0 {
                    Text(s.failed == 1 ? tr("1 video couldn’t be added") : tr("%lld videos couldn’t be added", s.failed))
                }
            }
            .font(.subheadline)
        }
    }
}

/// One video in the panel: its first frame, the test it recorded (or its title), when, and its state. Only this
/// view watches the 5 Hz progress.
private struct ProcessingRowLine: View {
    let item: ProcessingItem
    @ObservedObject var monitor: AnalysisMonitor
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        let memory = store.memory(item.id)
        let record = store.check(forMemory: item.id)
        HStack(spacing: 12) {
            Thumbnail(filename: memory?.thumbnail, maxPixel: 160)
                .frame(width: 64, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.map { CheckCatalog.info($0.kind).title } ?? memory.flatMap { $0.title.isEmpty ? nil : $0.title } ?? tr("Video"))
                    .font(.body.weight(.semibold)).foregroundStyle(Color.mgInk).lineLimit(2)
                Text(state(memory?.date)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if item.state == .running, let p = monitor.progress[item.id] {
                StatRing(value: p.fraction, size: 30).opacity(p.paused ? 0.5 : 1).accessibilityHidden(true)
            } else if item.state == .done {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.uxRecords).accessibilityHidden(true)
            } else if item.state == .failed {
                Color.clear.frame(width: 72, height: 1)        // room for the Retry button on top
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func state(_ date: Date?) -> String {
        let when = date.map { L10n.date($0, .abbreviated, time: .shortened) } ?? ""
        let what: String
        switch item.state {
        case .running:
            let p = monitor.progress[item.id]
            if p?.paused == true { what = tr("Paused") }
            else if let p { what = [p.title, L10n.percent((p.fraction * 100).rounded(.down) / 100), p.etaText].compactMap { $0 }.joined(separator: " · ") }
            else { what = tr("Analysing") }
        case .waiting(let n): what = n == 1 ? tr("Next") : tr("Waiting · %lld in the queue", n)
        case .failed: what = tr("Not analysed")
        case .done: what = tr("Analysed")
        }
        return when.isEmpty ? what : tr("%1$@ · %2$@", what, when)
    }
}
