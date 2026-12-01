// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The Records tab (2026-11-28, the simpler pages): what was two tabs — Recordings and Progress — is one, with a
// switch at the top between its two halves: the videos (MemoriesView, unchanged: arranged by date, plan or exercise,
// in days or months) and the trends (ProgressTab, unchanged: each test over time, the movement in each video, the
// recorded exercises, the movement record, the report for the doctor). The half last shown comes back (RecordsSection).
//
// Nothing about the videos, the results or their analysis changes here; only where they are found. Left to Xcode
// (it stands on the album's screens); the tab's names and the stored half are checked on Linux (App/UX/RootTabs.swift).

import SwiftUI

struct RecordsTab: View {
    /// The empty album's two buttons and the + menu (RootView presents the recorder and Photos).
    var record: () -> Void = {}
    var choose: () -> Void = {}
    /// An import is running (Photos cannot be opened again yet).
    var choosing = false
    var openSettings: () -> Void = {}
    @AppStorage(RecordsSection.key) private var stored = RecordsSection.videos.rawValue

    private var section: RecordsSection { RecordsSection.current(stored) }

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Show"), selection: $stored) {
                Text(tr("Videos")).tag(RecordsSection.videos.rawValue)
                Text(tr("Trends")).tag(RecordsSection.trends.rawValue)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            switch section {
            case .videos:
                MemoriesView(record: record, choose: choose, choosing: choosing)
            case .trends:
                ProgressTab()
            }
        }
        .background(Color.mgPaper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: openSettings) { Image(systemName: "gearshape") }.accessibilityLabel(tr("Settings"))
            }
            ToolbarItem(placement: .topBarTrailing) { LanguageMenuButton() }
            ToolbarItem(placement: .topBarTrailing) {
                // Adding a video belongs to the videos.
                if section == .videos {
                    Menu {
                        Button(tr("Record"), action: record)
                        Button(tr("Choose from Photos (up to %lld)", BatchImporter.maxVideos), action: choose)
                            .disabled(choosing)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(tr("Add video"))
                }
            }
        }
    }
}
