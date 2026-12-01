// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What the app says about when a saved video is analysed. Since analysis waits to be asked for
// (Services/AnalysisRequests.swift), a screen must not promise an analysis that will not run by itself: every
// sentence that used to say "it is analysed after the session" is here, in two wordings, chosen by the Settings
// switch. One place, so that the two wordings stay in step and none is forgotten (Checks/static-check.py keeps the
// old sentences out of the screens).
//
// Foundation only.

import Foundation

enum AnalysisWords {
    /// "Analyse new videos automatically" (Settings).
    static var automatic: Bool { UserDefaults.standard.bool(forKey: AnalysisRequests.automaticKey) }

    /// Where to ask, in one sentence: what every "saved" message ends with when analysis waits.
    static var whereToAsk: String { tr("To analyse them, open Records and tap Analyse beside the day.") }

    // MARK: the recorded exercise

    /// One segment's file was saved (the notice under REC).
    static var segmentSaved: String {
        automatic ? tr("Video saved. The 3D movement analysis runs after the session.") : tr("Video saved.")
    }

    /// What happened to the session's videos, on the TV and the phone while the session ends.
    static var sessionVideosSaved: String {
        automatic ? tr("The videos are saved on this iPhone; their 3D movement analysis runs after the session.")
                  : tr("The videos are saved on this iPhone.") + " " + whereToAsk
    }

    /// The files' line under REC.
    static func filesSaved(_ count: Int) -> String {
        if automatic {
            return count == 1 ? tr("1 video saved · analysis after the session") : tr("%lld videos saved · analysis after the session", count)
        }
        return count == 1 ? tr("1 video saved") : tr("%lld videos saved", count)
    }

    /// The session's summary: how many videos, and what happens to them.
    static func sessionSummary(_ saved: Int) -> String {
        automatic
            ? tr("Videos saved on this iPhone: %lld. Their 3D movement analysis runs now, in the background: it estimates how far you moved in each exercise and does not score it. Find them in Records, and day by day under Movement trends on the Exercise screen.", saved)
            : tr("Videos saved on this iPhone: %lld. They are not analysed yet: open Records and tap Analyse beside the day. The 3D movement analysis estimates how far you moved in each exercise and does not score it; afterwards it shows day by day under Movement trends on the Exercise screen.", saved)
    }

    // MARK: the tests

    /// After a test whose result is the video's own (tremor): what was recorded and when its estimate comes.
    static var recordedRhythm: String {
        automatic ? tr("Recorded. The video will be analysed on this iPhone; the estimated rhythm appears with the result.")
                  : tr("Recorded. The estimated rhythm appears with the result once the video is analysed: open the result and tap Analyse this video, or analyse the day in Records.")
    }

    /// After the arm, hand and foot tests.
    static var recordedMeasures: String {
        automatic ? tr("Recorded. The video will be analysed on this iPhone; the measurements appear with the result.")
                  : tr("Recorded. The measurements appear with the result once the video is analysed: open the result and tap Analyse this video, or analyse the day in Records.")
    }

    /// The tests done on your own, at the end.
    static var unattendedDone: String {
        automatic ? tr("The results are in MoveYears. The videos are analysed on this iPhone in the next minutes.")
                  : tr("The results are in MoveYears, and the videos are saved.") + " " + whereToAsk
    }

    // MARK: videos brought in from Photos

    static func importButton(_ count: Int) -> String {
        if automatic { return count > 1 ? tr("Save and analyse %lld videos", count) : tr("Save and analyse") }
        return count > 1 ? tr("Save %lld videos", count) : tr("Save")
    }

    static var importedSeveral: String {
        automatic ? tr("The videos are copied into MoveYears on this iPhone; the originals stay in Photos. They are analysed one after another in the background.")
                  : tr("The videos are copied into MoveYears on this iPhone; the originals stay in Photos.") + " " + whereToAsk
    }

    // MARK: Settings

    /// Under the switch itself.
    static var switchFooter: String {
        automatic ? tr("On: every video is analysed as soon as it is saved, in the background.")
                  : tr("Off: a video is analysed when you ask — in Records, tap Analyse beside its day, or open the video and tap Analyse. Analysing takes time and battery; this way you decide when.")
    }

    /// Pose engine: what happens to videos analysed with the other engine.
    static var engineChange: String {
        automatic
            ? tr("Videos analysed earlier with YOLO are treated as new and analysed again with InstantHMR automatically. Videos made with other InstantHMR settings keep their results until you analyse them again. Notes, dates and test results are kept.")
            : tr("Videos analysed earlier with YOLO are treated as new: they are analysed again with InstantHMR when you ask for their day in Records. Videos made with other InstantHMR settings keep their results until you analyse them again. Notes, dates and test results are kept.")
    }
}
