// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

// Media, pose samples and metadata remain in Application Support, excluded from
// system backup. Export is always a deliberate user action. No network client.
enum LocalFiles {
    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    static var root: URL { applicationSupport.appendingPathComponent("MoveWell", isDirectory: true) }

    private static let prepareLock = NSLock()
    private static var prepared = false

    /// Creates and protects the album directory once per launch (cheap after the first call).
    static func prepare() throws {
        prepareLock.lock(); defer { prepareLock.unlock() }
        if prepared, FileManager.default.fileExists(atPath: root.path) { return }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try protect(root)
        prepared = true
    }

    static func protect(_ source: URL) throws {
        #if os(iOS)
        var url = source
        var flags = URLResourceValues(); flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }

    static func url(_ filename: String) -> URL { root.appendingPathComponent(filename) }
    static func exists(_ filename: String) -> Bool { FileManager.default.fileExists(atPath: url(filename).path) }

    /// Atomic write followed by backup exclusion and data protection.
    static func write(_ data: Data, to filename: String) throws {
        try prepare()
        let target = url(filename)
        try data.write(to: target, options: .atomic)
        try protect(target)
    }

    static func write<T: Encodable>(_ value: T, to filename: String) throws {
        try write(jsonEncoder().encode(value), to: filename)
    }

    /// Metrics can legitimately be NaN/∞ (e.g. "no interval" with fewer than two events). Plain JSON
    /// cannot hold them, so they are stored as strings — otherwise one NaN would make a whole save fail.
    static func jsonEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return e
    }

    static func jsonDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return d
    }

    static func remove(_ filename: String) {
        let target = url(filename)
        if FileManager.default.fileExists(atPath: target.path) { try? FileManager.default.removeItem(at: target) }
    }

    /// Bytes used by the album directory (videos, pose tracks, images).
    static func storageBytes() -> Int64 {
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) else { return 0 }
        return files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: Set(keys)).fileSize) ?? 0) }
    }
}

/// File names for one memory's derived data.
enum PoseFiles {
    static func raw(_ id: UUID) -> String { "\(id).raw.mgpose" }
    static func processed(_ id: UUID) -> String { "\(id).mgpose" }
    static func partial(_ id: UUID) -> String { "\(id).partial.mgpose" }
    static func motor(_ id: UUID) -> String { "\(id).motor.json" }
    static func review(_ id: UUID) -> String { "\(id).review.json" }
    static func legacyProcessed(_ id: UUID) -> String { "\(id).poses.json" }
    static func legacyRaw(_ id: UUID) -> String { "\(id).poses.raw.json" }
    /// Names used when exporting JSON for research (generated on demand).
    static func exportRawJSON(_ id: UUID) -> String { "\(id).poses.raw.json" }
    static func exportProcessedJSON(_ id: UUID) -> String { "\(id).poses.json" }
    /// InstantHMR 3D track (InstantHMR/HMRTrack.swift) and its detail-pass checkpoint.
    static func hmr(_ id: UUID) -> String { "\(id).hmr3d" }
    static func hmrPartial(_ id: UUID) -> String { "\(id).hmr3d.partial" }
    /// Apple Vision hand points of the hand-movement test (Services/HandPass.swift).
    static func hands(_ id: UUID) -> String { "\(id).hands" }
    static func all(_ id: UUID) -> [String] {
        [raw(id), processed(id), partial(id), motor(id), review(id), legacyProcessed(id), legacyRaw(id), hmr(id), hmrPartial(id), hands(id)]
    }
}

/// Serializes album.json writes off the main thread and coalesces bursts of commits.
///
/// A write that fails is never dropped: its snapshot stays pending (unless a newer one arrived meanwhile, which
/// replaces it) and is tried again after 1, 2, 4 … 60 s, and at every `flushNow()`. The error is reported once per
/// run of failures, not at every retry. `flushNow()` says whether everything submitted is on disk, so callers that
/// must not run ahead of the index (deleting files, discarding a kept analysis) can wait for it.
final class AlbumWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "movewell.album.writer", qos: .utility)
    private let lock = NSLock()
    private var latest: Album?
    private var scheduled = false
    private var retryScheduled = false
    private var failures = 0
    private let filename: String
    private let retryDelay: @Sendable (Int) -> Double
    private let onError: @Sendable (Error) -> Void

    /// `retryDelay(n)`: seconds before the n-th retry of a failed write.
    init(filename: String = "album.json",
         retryDelay: @escaping @Sendable (Int) -> Double = { n in min(60, Double(1 << min(max(n - 1, 0), 6))) },
         onError: @escaping @Sendable (Error) -> Void) {
        self.filename = filename
        self.retryDelay = retryDelay
        self.onError = onError
    }

    func submit(_ album: Album) {
        lock.lock()
        latest = album
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        if schedule { queue.async { self.flush() } }
    }

    /// Blocks until every submitted album is on disk (call before suspension), trying a failed one again.
    /// False if it still could not be written (it stays pending and is retried).
    @discardableResult
    func flushNow() -> Bool { queue.sync { self.flush() } }

    /// A snapshot is waiting to be written (after a failed write, until a retry succeeds).
    var hasPending: Bool {
        lock.lock(); defer { lock.unlock() }
        return latest != nil
    }

    @discardableResult
    private func flush() -> Bool {
        lock.lock()
        let next = latest
        latest = nil
        scheduled = false
        lock.unlock()
        guard let next else { return true }
        do {
            try Perf.measure("Album write") { try LocalFiles.write(next, to: filename) }
            lock.lock()
            failures = 0
            lock.unlock()
            return true
        } catch {
            lock.lock()
            if latest == nil { latest = next }              // a newer snapshot, if any, replaces the failed one
            failures += 1
            let n = failures
            let retry = !scheduled && !retryScheduled
            if retry { retryScheduled = true }
            lock.unlock()
            if n == 1 { onError(error) }
            if retry {
                queue.asyncAfter(deadline: .now() + retryDelay(n)) {
                    self.lock.lock()
                    self.retryScheduled = false
                    self.lock.unlock()
                    self.flush()
                }
            }
            return false
        }
    }
}
