// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The app's three tabs (2026-11-28, the simpler pages): Exercise first — it opens on today's one thing to start —
// then Checks, then Records (the videos and the trends, which were two tabs: Recordings and Progress).
// Foundation only: checked on Linux (Checks/linux/ux_main.swift).
//
// The tab last used comes back on the next launch (RootView keeps its tag in scene storage). A tag kept by an earlier
// version is mapped to a tab that exists, so nobody lands on an empty screen after the update.

import Foundation

enum RootTabs {
    static let exercise = "exercise"
    static let checks = "checks"
    static let records = "records"

    /// Left to right.
    static let all = [exercise, checks, records]

    /// The tab to show for a stored tag: itself if it exists; Records for the two tabs it replaced; Exercise otherwise.
    static func current(_ stored: String) -> String {
        switch stored {
        case exercise, checks, records: return stored
        case "recordings", "progress": return records
        default: return exercise
        }
    }
}

/// The two halves of the Records tab.
enum RecordsSection: String, CaseIterable, Sendable {
    case videos
    case trends

    /// UserDefaults key of the half last shown.
    static let key = "records.section"

    /// The half to show for a stored value: the videos unless the trends were kept.
    static func current(_ stored: String) -> RecordsSection { RecordsSection(rawValue: stored) ?? .videos }
}
