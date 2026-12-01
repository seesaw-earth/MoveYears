// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Analysis when the person asks for it. A video is no longer analysed just because it was saved: it waits until the
// person asks — for a whole day at once (Records: "Analyse this day"), or for one video from its own page. "Analyse
// new videos automatically" in Settings brings the earlier behaviour back.
//
// The rules are here, apart from the queue (LocalStore+Analysis.swift), so that they can be read and checked on their
// own:
//  • which steps wait to be asked for — the ones that read the video (the first pass, the full-rate pass, the hand
//    points). What only rewrites data the app already has (a format migration, the rule engine on a stored track)
//    never waits: it costs seconds and no battery to speak of;
//  • what "this day's videos to analyse" are — what automatic analysis would have done for that day, and the ones
//    that failed before, tried again because the person asks;
//  • the days that have something to analyse, newest first, for the card at the top of Records.
//
// Foundation only: checked on Linux (Checks/linux/unit_main.swift) and, end to end with the queue, in store_main.swift.

import Foundation

/// A video as these rules see it.
struct AnalysisCandidate: Equatable, Sendable {
    /// Where its analysis stands.
    enum State: Equatable, Sendable {
        /// Nothing is missing.
        case analysed
        /// It lacks a pass that reads the video (never analysed, the full-rate pass not finished, the hand points, or
        /// analysed with another engine than the one in use).
        case toAnalyse
        /// Its analysis failed; the video is safe. Tried again when the person asks.
        case failed
        /// Asked for and waiting, or being analysed now.
        case inProgress
        /// It cannot be analysed here now (its pinned model is not in this build, or its earlier analysis is still to
        /// be put back): asking changes nothing, so it is not counted or queued.
        case unavailable
    }

    var id: UUID
    var date: Date
    var state: State

    init(id: UUID, date: Date, state: State) {
        self.id = id
        self.date = date
        self.state = state
    }
}

/// One day's videos, as the card and the day's button show them.
struct AnalysisDay: Identifiable, Equatable, Sendable {
    /// The day's start.
    var date: Date
    /// All of the day's videos.
    var total: Int
    /// Videos that lack a pass and were not asked for yet: what the button counts.
    var toAnalyse: Int
    /// Videos whose analysis failed before.
    var failed: Int
    /// What the button asks for: the videos to analyse and the failed ones (tried again, since the person asks),
    /// oldest first — a day is analysed in the order it was recorded.
    var request: [UUID]
    /// Asked for already: waiting in the queue or being analysed.
    var inProgress: Int
    var analysed: Int

    var id: Date { date }
    /// Shown in the card and given a button: something to analyse, or something being analysed. A day whose only
    /// unfinished videos are failed ones is not listed — it would stay there for ever; a failed video says so on its
    /// own page and in the processing panel, with Retry.
    var isListed: Bool { toAnalyse > 0 || inProgress > 0 }
}

enum AnalysisRequests {
    static let automaticKey = "analysis.automatic"
    static let askedKey = "analysis.asked"

    /// Whether a step may run for a video: always when analysis is automatic or the person asked for this video;
    /// otherwise only the steps that do not read the video.
    static func mayRun(readsVideo: Bool, automatic: Bool, asked: Bool) -> Bool {
        automatic || asked || !readsVideo
    }

    /// The videos of the day that contains `day`, summed up. `calendar` decides where a day begins and ends.
    static func day(containing day: Date, of candidates: [AnalysisCandidate], calendar: Calendar = .current) -> AnalysisDay {
        let start = calendar.startOfDay(for: day)
        return summary(start, candidates.filter { calendar.isDate($0.date, inSameDayAs: start) })
    }

    /// Every day that has a video to analyse or one in progress, newest first.
    static func days(of candidates: [AnalysisCandidate], calendar: Calendar = .current) -> [AnalysisDay] {
        var byDay: [Date: [AnalysisCandidate]] = [:]
        for c in candidates { byDay[calendar.startOfDay(for: c.date), default: []].append(c) }
        return byDay.map { summary($0.key, $0.value) }.filter(\.isListed).sorted { $0.date > $1.date }
    }

    private static func summary(_ start: Date, _ members: [AnalysisCandidate]) -> AnalysisDay {
        let request = members.filter { $0.state == .toAnalyse || $0.state == .failed }
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.id.uuidString < $1.id.uuidString }
        func count(_ state: AnalysisCandidate.State) -> Int { members.filter { $0.state == state }.count }
        return AnalysisDay(date: start, total: members.count, toAnalyse: count(.toAnalyse), failed: count(.failed),
                           request: request.map(\.id), inProgress: count(.inProgress), analysed: count(.analysed))
    }

    // MARK: what was asked for, kept across launches

    /// The videos the person asked for and that are not finished: an analysis iOS stopped, or the app closing,
    /// carries on at the next launch without being asked again.
    static func loadAsked(_ defaults: UserDefaults = .standard) -> Set<UUID> {
        Set((defaults.stringArray(forKey: askedKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    static func saveAsked(_ ids: Set<UUID>, _ defaults: UserDefaults = .standard) {
        defaults.set(ids.map(\.uuidString).sorted(), forKey: askedKey)
    }
}
