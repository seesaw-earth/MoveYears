// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// The lines "analysis when asked" and the export for the Mac added to RootView.swift (Records' card of days, Settings'
// switch and the way into the export), as written there, for Checks/linux/review-ui-typecheck.sh — which compiles the
// card itself, the wordings and the real models. Checks/static-check.py keeps these lines in step with RootView.
import SwiftUI

/// LocalStore as far as the lines of "analysis when asked" call it. The real signatures are in
/// Services/LocalStore+Analysis.swift, which Checks/linux/store_main.swift compiles and runs; these are the same names,
/// labels and types, so that the screens' lines are compiled as written.
final class FakeAnalysisStore: ObservableObject {
    var analyseAutomatically = false
    var analysisHeld = false
    func analysisDays(calendar: Calendar = .current) -> [AnalysisDay] { [] }
    @discardableResult func analyzeDay(containing date: Date, calendar: Calendar = .current) -> Int { 0 }
    func setAnalyseAutomatically(_ on: Bool) {}
}

/// Records' card of the days to analyse and Settings' switch, as RootView.swift writes them (Checks/static-check.py
/// keeps the two in step).
struct AnalysisCallSites: View {
    @StateObject private var store = FakeAnalysisStore()
    @State private var selecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
                if !selecting {
                    AnalysisDaysCard(days: store.analysisDays(), held: store.analysisHeld) { day in store.analyzeDay(containing: day) }
                }
                Toggle(tr("Analyse new videos automatically"), isOn: Binding(get: { store.analyseAutomatically },
                                                                            set: { store.setAnalyseAutomatically($0) }))
                Text(AnalysisWords.switchFooter + " " + tr("Analysis pauses while the camera is open and keeps going in the background on iOS 26 (shown as a Live Activity you can stop)."))
                NavigationLink(tr("Export for the Mac")) { Text(verbatim: "export") }
        }
    }
}
