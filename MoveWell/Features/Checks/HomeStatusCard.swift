// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The top of the home screen, only when there is something to act on or something new: the analysis is paused or
// waiting for the charger (Continue), videos could not be analysed (Retry), or results whose video estimate arrived
// since they were last opened (each opens its result; Got it clears them). Progress itself is the pill at the
// bottom and the ring on each test's tile, so nothing here repeats it.

import SwiftUI

struct HomeStatusCard: View {
    var openProcessing: () -> Void
    var openResult: (UUID) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var showAll = false

    var body: some View {
        let waiting = store.videosToAnalyse
        let failed = store.failedVideos
        let fresh = store.newResults
        let held = store.analysisHeld && waiting > 0
        VStack(spacing: 0) {
            if store.analysisPausedByUser && waiting > 0 {
                notice(symbol: "pause.circle.fill", title: tr("Video analysis is paused"),
                       detail: waiting == 1 ? tr("1 video is waiting.") : tr("%lld videos are waiting.", waiting),
                       action: tr("Continue")) { store.setAnalysisPaused(false) }
            } else if store.waitingForPower && waiting > 0 {
                notice(symbol: "bolt.circle.fill", title: tr("Analysing when the iPhone charges"),
                       detail: waiting == 1 ? tr("1 video is waiting.") : tr("%lld videos are waiting.", waiting),
                       action: tr("Analyse now")) { store.setAnalyseOnlyWhileCharging(false) }
            }
            if !failed.isEmpty {
                if held { divider }
                notice(symbol: "exclamationmark.circle.fill",
                       title: failed.count == 1 ? tr("1 video could not be analysed") : tr("%lld videos could not be analysed", failed.count),
                       detail: tr("The videos themselves are safe."),
                       action: tr("Retry")) { store.retryFailed() }
            }
            if !fresh.isEmpty {
                if held || !failed.isEmpty { divider }
                newResults(fresh)
            }
        }
        .uxRowCard()
    }

    /// Whether the card has anything to show (the home screen leaves it out otherwise).
    @MainActor static func isNeeded(_ store: LocalStore) -> Bool {
        let waiting = store.videosToAnalyse > 0
        return (store.analysisHeld && waiting) || !store.failedVideos.isEmpty || !store.newResults.isEmpty
    }

    @ViewBuilder private var divider: some View {
        Divider().padding(.leading, 58)
    }

    private func notice(symbol: String, title: String, detail: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.uxChecks)
                .frame(width: 34)
                .accessibilityHidden(true)
            Button(action: openProcessing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.mgInk)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: perform) {
                Text(action).font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(Color.uxChecks)
        }
        .padding(12)
    }

    /// Up to three new results, each opening its result; "Got it" clears them all.
    private func newResults(_ records: [CheckRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Color.uxChecks)
                    .frame(width: 34)
                    .accessibilityHidden(true)
                Text(records.count == 1 ? tr("A video is analysed") : tr("%lld videos are analysed", records.count))
                    .font(.headline).foregroundStyle(Color.mgInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(tr("Got it")) { store.markAllSeen() }
                    .font(.subheadline.weight(.semibold))
                    .tint(Color.uxChecks)
            }
            ForEach(showAll ? records : Array(records.prefix(3))) { r in
                Button { openResult(r.id) } label: {
                    HStack(spacing: 10) {
                        Thumbnail(filename: r.memoryID.flatMap { store.memory($0) }?.thumbnail, maxPixel: 160)
                            .frame(width: 52, height: 39)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(CheckCatalog.info(r.kind).title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mgInk)
                            Text(tr("%1$@ · %2$@", TestTile.valueLine(r, analysing: false), L10n.ago(r.date)))
                                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.leading, 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if records.count > 3 && !showAll {
                Button(tr("Show all %lld", records.count)) { showAll = true }
                    .font(.footnote.weight(.semibold))
                    .tint(Color.uxChecks)
                    .padding(.leading, 46)
            }
        }
        .padding(12)
    }
}
