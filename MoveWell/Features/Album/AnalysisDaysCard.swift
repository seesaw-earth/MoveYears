// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The card at the top of Records: the days that have videos to analyse, newest first, each with its button — the one
// place where the person asks for a day's analysis (Services/AnalysisRequests.swift). It shows nothing when every
// video is analysed.
//
// The card is given its days and a way to ask; it knows nothing of the store, so the Linux type-check opens it
// (Checks/linux/review-ui-typecheck.sh).

import SwiftUI

struct AnalysisDaysCard: View {
    /// The days with something to analyse or in progress, newest first (LocalStore.analysisDays).
    let days: [AnalysisDay]
    /// Analysis is paused, or waits for the charger: what was asked for does not start yet.
    var held = false
    /// The person asks for a day (its start).
    let analyse: (Date) -> Void
    /// How many days are shown before "Earlier days".
    static let shownFirst = 3
    @State private var showsEarlier = false

    var body: some View {
        if !days.isEmpty {
            let first = Array(days.prefix(Self.shownFirst))
            let earlier = Array(days.dropFirst(Self.shownFirst))
            let waiting = days.reduce(0) { $0 + $1.toAnalyse }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Label(tr("Videos to analyse"), systemImage: "waveform.path.ecg")
                        .font(.headline).foregroundStyle(Color.uxText)
                    Spacer(minLength: 8)
                    if waiting > 0 {
                        Text(Self.videos(waiting)).font(.subheadline).monospacedDigit().foregroundStyle(Color.uxSupportingText)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                ForEach(first) { row($0) }
                if !earlier.isEmpty {
                    DisclosureGroup(isExpanded: $showsEarlier) {
                        VStack(alignment: .leading, spacing: 10) { ForEach(earlier) { row($0) } }
                            .padding(.top, 6)
                    } label: {
                        Text(tr("Earlier days (%lld)", earlier.count)).font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .tint(Color.uxRecords)
                }
                Text(held ? tr("Analysis is paused: what you ask for starts when it continues.")
                          : tr("MoveYears analyses a video when you ask: a day at a time here, or one video from its own page."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .mgCard(padding: 14)
        }
    }

    /// A day: its date, how many videos wait, and the button — or that it is being analysed.
    private func row(_ day: AnalysisDay) -> some View {
        let date = Self.title(day.date)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(date).font(.body.weight(.semibold)).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.detail(day)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if day.toAnalyse > 0 {
                Button { analyse(day.date) } label: {
                    Text(tr("Analyse")).font(.subheadline.weight(.semibold)).frame(minWidth: 64, minHeight: 44)
                }
                .buttonStyle(.uxFilled)
                .accessibilityLabel(tr("Analyse the videos of %@", L10n.date(day.date, .long)))
                .accessibilityValue(Self.videos(day.toAnalyse))
            } else {
                // Asked for already: the processing pill and panel show how far it is.
                Label(tr("Analysing"), systemImage: "hourglass")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .contain)
    }

    static func videos(_ count: Int) -> String { count == 1 ? tr("1 video") : tr("%lld videos", count) }

    /// "Today · 29 November 2026" for today, the long date otherwise.
    static func title(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let long = L10n.date(date, .long)
        return calendar.isDate(date, inSameDayAs: now) ? tr("%1$@ · %2$@", tr("Today"), long) : long
    }

    /// "3 videos" — and how many of the day's are being analysed already.
    static func detail(_ day: AnalysisDay) -> String {
        var parts: [String] = []
        if day.toAnalyse > 0 { parts.append(videos(day.toAnalyse)) }
        if day.inProgress > 0 { parts.append(day.inProgress == 1 ? tr("1 video being analysed") : tr("%lld videos being analysed", day.inProgress)) }
        return parts.joined(separator: " · ")
    }
}
