// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The export screen as the app opens it (Settings › On this device, and Records › Trends): ExchangeExportView with
// what this device holds — the album, the session records on disk, the person's stamps and plans (UserDefaults) and
// the library's names. The only part of the export that reaches the store; everything else is checked on Linux.

import SwiftUI

struct ExchangeExportScreen: View {
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        ExchangeExportView(gather: { await ExchangeGather.source(store: store) }, app: ExchangeGather.app)
            .uxArea(.records)
    }
}

@MainActor
enum ExchangeGather {
    /// This app and its version, for the manifest.
    static var app: ExchangeManifest.App {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = (info?["CFBundleVersion"] as? String).map { " (\($0))" } ?? ""
        return ExchangeManifest.App(name: Brand.name, version: short + build, platform: "iOS")
    }

    static func source(store: LocalStore) async -> ExchangeSource {
        let library = ExerciseLibrary()
        await library.load()
        let plans = ExercisePlans()
        // The session records are files: read off the main thread.
        let sessions = await Task.detached(priority: .userInitiated) { ExerciseSessionStore.all() }.value
        var exerciseNames: [String: [String: String]] = [:]
        for e in library.exercises {
            var names = ["en": e.name.en]
            if let zh = e.name.zh { names["zh-Hans"] = zh }
            if let es = e.name.es { names["es"] = es }
            exerciseNames[e.id] = names
        }
        var planNames: [String: String] = [:]
        for p in plans.all { planNames[p.id] = p.name }
        let marks = Set(UserDefaults.standard.stringArray(forKey: ExerciseNotes.doneKey) ?? [])
        let stamps = plans.marks.map { ExchangePlanStamp(planID: $0.planID, session: $0.session, day: $0.day) }
        return ExchangeSource(memories: store.album.memories, checks: store.checks, abilities: store.album.abilities ?? [],
                              sessions: sessions, doneMarks: marks, planStamps: stamps, person: store.album.person,
                              exerciseNames: exerciseNames, planNames: planNames)
    }
}
