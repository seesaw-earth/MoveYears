// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What a result page must say beside its number, not behind a disclosure (UX roadmap 1.1): a trial that does not count
// (interrupted, or stopped without the tester's judgement — the same rule as CheckSummary.eligible), a time waiting for a
// person to check it, a video estimate standing in for a standard value, a chair-stand test done with the arms (shown,
// compared with nothing). Foundation only; Checks/linux/reliability_gates.swift checks it against the result gate.
// Nothing here changes a value, a score or a rule: it only names the record's existing state.

import Foundation

enum CheckResultStatus: Hashable, Sendable {
    /// The app left the screen, or the unattended session was stopped, while it ran: no value and not "not able".
    case interrupted
    /// Stopped by the safety questions or the Stop button without the tester judging the person unable.
    case stopped
    /// Timed from the video on one's own; a family member or health professional has not checked the start and end.
    case timingNeedsReview
    /// No standard value: the experimental video estimate is what is shown.
    case videoEstimate
    /// A chair-stand test done with the arms: kept and shown, compared with no standard.
    case armsUsed

    /// The statuses of a record, most important first. `showsVideoEstimate`: the page shows the video's estimate in
    /// place of a standard value.
    static func of(_ r: CheckRecord, showsVideoEstimate: Bool) -> [CheckResultStatus] {
        var out: [CheckResultStatus] = []
        if r.interrupted == true {
            out.append(.interrupted)
        } else if r.stopped == true && r.timed?.unable != true {
            out.append(.stopped)
        } else if r.conditions?.proposed != nil && r.timed?.review == nil {
            out.append(.timingNeedsReview)
        }
        if showsVideoEstimate { out.append(.videoEstimate) }
        if [.chair5, .chair30].contains(r.kind), r.conditions?.usedArms == true { out.append(.armsUsed) }
        return out
    }

    /// The trial does not count as a result (CheckSummary.eligible is false).
    var notCounted: Bool { self == .interrupted || self == .stopped }
}
