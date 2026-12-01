// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The export screen's state (ExchangeExportView.swift): what the device holds, the days and contents the person
// chose, and the folder being made — choosing, writing (with progress, and a way to stop), ready, or failed. The
// rules are ExchangeBuilder's and the writing ExchangeWriter's; this only runs them off the main thread and keeps
// the screen informed.
//
// Foundation and Combine only: nothing here reaches the store. The screen hands in a function that gathers the
// source, so the Linux type-check opens this file and the view that uses it.

import Foundation
import Combine

/// Asked from the main thread, read by the writer between two files.
final class ExchangeCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func cancel() { lock.lock(); flag = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}

@MainActor
final class ExchangeExportModel: ObservableObject {
    enum Phase: Equatable {
        /// Reading what the device holds.
        case loading
        case choosing
        case writing(ExchangeProgress)
        /// The finished folder.
        case ready(URL)
        /// It was moved to where the person chose in Files.
        case saved
        case failed(String)
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var available: [ExchangeDaySummary] = []
    @Published var options = ExchangeOptions() { didSet { if options != oldValue { refreshEstimate() } } }
    /// Videos and bytes the folder would hold with the present choices.
    @Published private(set) var estimate: (videos: Int, files: Int, bytes: Int64) = (0, 0, 0)

    private var source = ExchangeSource()
    private var cancel: ExchangeCancel?
    private let dataRoot: URL
    private let calendar: Calendar
    /// The app's own place for the folders it makes: emptied when the screen opens and when it closes.
    let exportsFolder: URL

    init(dataRoot: URL = LocalFiles.root, calendar: Calendar = .current,
         exportsFolder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("MoveYearsExchange", isDirectory: true)) {
        self.dataRoot = dataRoot
        self.calendar = calendar
        self.exportsFolder = exportsFolder
    }

    private func bytes(_ name: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: dataRoot.appendingPathComponent(name).path)[.size] as? NSNumber)?.int64Value
    }

    /// The screen appeared: what earlier exports left is removed, and the days are listed. Nothing is chosen for
    /// the person: which days leave the phone is theirs to say.
    func load(_ gather: () async -> ExchangeSource) async {
        ExchangeWriter.clear(exportsFolder)
        source = await gather()
        available = ExchangeBuilder.availableDays(source, calendar: calendar) { self.bytes($0) }
        options.days = options.days.intersection(Set(available.map(\.day)))
        refreshEstimate()
        if phase == .loading { phase = .choosing }
    }

    private func refreshEstimate() {
        estimate = ExchangeBuilder.estimate(source, options, calendar: calendar) { self.bytes($0) }
    }

    // MARK: choosing

    func toggle(_ day: String) {
        if options.days.contains(day) { options.days.remove(day) } else { options.days.insert(day) }
    }

    func chooseLast(_ count: Int, today: Date = Date()) {
        options.days = ExchangeBuilder.recentDays(available, count: count, today: today, calendar: calendar)
    }

    func chooseAll() { options.days = Set(available.map(\.day)) }
    func chooseNone() { options.days = [] }

    var canExport: Bool { phase == .choosing && !options.days.isEmpty }

    // MARK: making the folder

    func export(app: ExchangeManifest.App) {
        guard canExport else { return }
        let cancel = ExchangeCancel()
        self.cancel = cancel
        phase = .writing(ExchangeProgress(doneBytes: 0, totalBytes: estimate.bytes, doneFiles: 0, totalFiles: estimate.files))
        let source = source, options = options, dataRoot = dataRoot, parent = exportsFolder, calendar = calendar
        Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<URL, Error>
            do {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                let url = try ExchangeWriter.write(source: source, options: options, dataRoot: dataRoot, parent: parent, app: app, calendar: calendar,
                                                   progress: { p in Task { @MainActor [weak self] in self?.progressed(p, cancel) } },
                                                   isCancelled: { cancel.isCancelled })
                result = .success(url)
            } catch {
                result = .failure(error)
            }
            await self?.finished(result, cancel)
        }
    }

    private func progressed(_ p: ExchangeProgress, _ token: ExchangeCancel) {
        guard cancel === token, case .writing = phase else { return }       // a stopped export says nothing more
        phase = .writing(p)
    }

    private func finished(_ result: Result<URL, Error>, _ token: ExchangeCancel) {
        guard cancel === token else { return }
        cancel = nil
        switch result {
        case .success(let url):
            phase = .ready(url)
        case .failure(let error):
            guard let known = error as? ExchangeError else { phase = .failed(error.localizedDescription); return }
            switch known {
            case .cancelled, .nothingChosen: phase = .choosing
            case .copyFailed(let name, let reason): phase = .failed(tr("A file could not be copied: %@.", name) + " " + reason)
            }
        }
    }

    /// Stop: the writer leaves nothing behind, and the choices are as they were.
    func stop() {
        cancel?.cancel()
    }

    /// Back to choosing; a folder that was made and not saved is removed.
    func startAgain() {
        cancel?.cancel()
        cancel = nil
        ExchangeWriter.clear(exportsFolder)
        phase = .choosing
    }

    /// Files took the folder (it was moved there), or the person closed Files without choosing.
    func moved(_ ok: Bool) {
        if ok { phase = .saved }
    }

    /// The screen closed: nothing of an export stays in the app's temporary place.
    func close() {
        cancel?.cancel()
        cancel = nil
        ExchangeWriter.clear(exportsFolder)
    }
}
