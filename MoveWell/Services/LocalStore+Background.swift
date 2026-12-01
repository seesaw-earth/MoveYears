// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Background analysis as the person sees and steers it. The queue itself (LocalStore+Analysis.swift) and the time
// iOS gives it (BackgroundWork.swift) are unchanged; this adds what a family needs around them:
//  • pause and continue, and "only while charging" (both kept across launches);
//  • the list of videos in the queue — analysing, waiting, not analysed (Retry), just finished;
//  • the test results whose video estimate is new since they were last opened (the home screen's card);
//  • notifications, opt-in, when a batch is finished or iOS paused it (AnalysisNotifier: never a result on the
//    lock screen).

import Foundation
import UIKit

enum BackgroundPrefs {
    static let paused = "analysis.pausedByUser"
    static let chargingOnly = "analysis.onlyWhileCharging"
    static let notify = "analysis.notifyWhenDone"
    static let notifyAsked = "analysis.notifyAsked"
    static let newResults = "results.newVideoEstimates"

    static func loadNewResults() -> Set<UUID> {
        Set((UserDefaults.standard.stringArray(forKey: newResults) ?? []).compactMap(UUID.init(uuidString:)))
    }

    static func saveNewResults(_ ids: Set<UUID>) {
        UserDefaults.standard.set(ids.map(\.uuidString).sorted(), forKey: newResults)
    }
}

/// One video in the processing panel.
struct ProcessingItem: Identifiable, Equatable {
    enum State: Equatable {
        case running
        /// Its place in the queue (1 = next).
        case waiting(Int)
        /// The analysis failed; the video itself is safe (Retry).
        case failed
        /// Finished in the current batch.
        case done
    }
    let id: UUID
    let state: State

    /// Analysing or waiting (not failed, not finished).
    var isActive: Bool {
        switch state {
        case .running, .waiting: return true
        case .failed, .done: return false
        }
    }
}

extension LocalStore {
    // MARK: pause, charging

    /// Analysis may not start now: paused by the person, or waiting for the charger.
    var analysisHeld: Bool { analysisPausedByUser || waitingForPower }

    var waitingForPower: Bool { analyseOnlyWhileCharging && !onExternalPower }

    func setAnalysisPaused(_ paused: Bool) {
        guard analysisPausedByUser != paused else { return }
        analysisPausedByUser = paused
        holdChanged()
    }

    func setAnalyseOnlyWhileCharging(_ on: Bool) {
        guard analyseOnlyWhileCharging != on else { return }
        analyseOnlyWhileCharging = on
        observeBattery()
        holdChanged()
    }

    /// Stops the running pass (it checkpoints and is queued again) or starts the queue, after a change of hold.
    func holdChanged() {
        monitor.setPaused(captureActive || analysisHeld)
        if analysisHeld {
            if let job = currentJob, job.step.showsProgress {
                analysisControl.cancel()                 // jobDidFinish → startNextAnalysis sees the hold
            } else if currentJob == nil {
                background.suspendAll()
            }
            updateBatch()
        } else {
            resumePending()
        }
    }

    /// Charging or full; unknown (battery not watched, Simulator) counts as charging, so nothing waits for nothing.
    static func pluggedIn() -> Bool {
        switch UIDevice.current.batteryState {
        case .unplugged: return false
        default: return true
        }
    }

    /// Watches the charger only while "only while charging" is on.
    func observeBattery() {
        UIDevice.current.isBatteryMonitoringEnabled = analyseOnlyWhileCharging
        onExternalPower = Self.pluggedIn()
        guard batteryObserver == nil else { return }
        batteryObserver = NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification,
                                                                 object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let store = LocalStore.shared
                let now = LocalStore.pluggedIn()
                guard store.onExternalPower != now else { return }
                store.onExternalPower = now
                store.holdChanged()
            }
        }
    }

    // MARK: the processing panel

    /// Every video the panel shows: the one being analysed, the queue in order, the ones that failed, and the
    /// current batch's finished ones.
    func processingItems() -> [ProcessingItem] {
        var items: [ProcessingItem] = []
        var listed = Set<UUID>()
        func add(_ id: UUID, _ state: ProcessingItem.State) {
            guard memory(id) != nil, listed.insert(id).inserted else { return }
            items.append(ProcessingItem(id: id, state: state))
        }
        if let job = currentJob, analyzing.contains(job.id), !analysisHeld { add(job.id, .running) }
        var place = 0
        let queued = pendingIDs.filter { analyzing.contains($0) && !listed.contains($0) }
        let others = analyzing.subtracting(queued).subtracting(listed)
            .sorted { (memory($0)?.date ?? .distantPast) > (memory($1)?.date ?? .distantPast) }
        for id in queued + others {
            place += 1
            add(id, .waiting(place))
        }
        for m in album.memories.sorted(by: { $0.date > $1.date }) where m.analysisError != nil { add(m.id, .failed) }
        for id in batch.reversed() where batchFinished.contains(id) { add(id, .done) }
        return items
    }

    /// Videos still to analyse (running or waiting).
    var videosToAnalyse: Int { analyzing.filter { memory($0) != nil }.count }

    /// Videos whose analysis failed.
    var failedVideos: [UUID] {
        album.memories.filter { $0.analysisError != nil }.sorted { $0.date > $1.date }.map(\.id)
    }

    func retryFailed() {
        for id in failedVideos { analyze(id) }
    }

    // MARK: new results

    /// New results, newest first (records that still exist).
    var newResults: [CheckRecord] {
        newVideoResults.compactMap { check($0) }.sorted { $0.date > $1.date }
    }

    func markSeen(_ recordID: UUID) {
        if newVideoResults.contains(recordID) { newVideoResults.remove(recordID) }
    }

    func markAllSeen() {
        if !newVideoResults.isEmpty { newVideoResults = [] }
    }
}
