// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Writes an exchange folder (ExchangeFormat.swift) from the app's data folder. What goes in is decided by
// ExchangeBuilder; this file only makes the folder:
//  • in a place of its own, under a name ending in ".partial", renamed when everything is in it — a folder with its
//    final name is complete, and the manifest, written last, says what "everything" was;
//  • each file copied (on the iPhone a copy inside one volume is a clone: it takes no time and no space) and read
//    once for its SHA-256, so the reader can tell a file that did not arrive whole;
//  • stopped between two files when asked to, leaving nothing behind;
//  • the app's own files are only read.
//
// Foundation only. The SHA-256 is the app's own plain-Swift one (Protocol/ContentDigest.swift): one code path on the
// iPhone, the Mac and Linux, whose digests the Python reader checks. It reads a video at some hundred megabytes a
// second — slower than the system's would be, and the same everywhere.

import Foundation

struct ExchangeProgress: Equatable, Sendable {
    /// Bytes copied and checked so far, of all.
    var doneBytes: Int64
    var totalBytes: Int64
    var doneFiles: Int
    var totalFiles: Int
    var fraction: Double { totalBytes > 0 ? min(1, Double(doneBytes) / Double(totalBytes)) : (totalFiles > 0 ? Double(doneFiles) / Double(totalFiles) : 1) }
}

enum ExchangeError: Error, Equatable {
    /// No day was chosen.
    case nothingChosen
    case cancelled
    /// A file to copy was there when the export began and could not be read or copied: its name in the app's data
    /// folder, and the system's reason (no space left, for one).
    case copyFailed(name: String, reason: String)
}

enum ExchangeWriter {
    static let partialSuffix = ".partial"

    /// Makes the folder in `parent` and returns it. `dataRoot`: the app's data folder. `progress` is called on the
    /// calling thread after each file; `isCancelled` is asked before each.
    static func write(source: ExchangeSource, options: ExchangeOptions, dataRoot: URL, parent: URL, app: ExchangeManifest.App,
                      calendar: Calendar, exportID: UUID = UUID(), now: Date = Date(),
                      progress: (ExchangeProgress) -> Void = { _ in }, isCancelled: () -> Bool = { false }) throws -> URL {
        guard !options.days.isEmpty else { throw ExchangeError.nothingChosen }
        let fm = FileManager.default
        func size(_ name: String) -> Int64? {
            (try? fm.attributesOfItem(atPath: dataRoot.appendingPathComponent(name).path)[.size] as? NSNumber)?.int64Value
        }
        let copies = ExchangeBuilder.copies(source, options, calendar: calendar) { size($0) != nil }
        let diary = ExchangeBuilder.diary(source, options, calendar: calendar, copies: copies)
        let days = options.days.sorted()
        let name = freeName(ExchangeFormat.folderName(days: days), in: parent)
        let final = parent.appendingPathComponent(name, isDirectory: true)
        let work = parent.appendingPathComponent(name + partialSuffix, isDirectory: true)
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        var finished = false
        defer { if !finished { try? fm.removeItem(at: work) } }

        var files: [ExchangeManifest.File] = []
        func add(_ data: Data, _ path: String, _ role: ExchangeManifest.File.Role) throws {
            try data.write(to: work.appendingPathComponent(path), options: .atomic)
            files.append(ExchangeManifest.File(path: path, bytes: Int64(data.count), sha256: sha256(data), role: role, memoryID: nil))
        }
        let encoder = ExchangeFormat.encoder()
        try add(encoder.encode(diary), ExchangeFormat.diaryName, .diary)
        if options.person, let person = source.person { try add(encoder.encode(person), ExchangeFormat.personName, .person) }

        let total = copies.reduce(Int64(0)) { $0 + (size($1.source) ?? 0) }
        var done = Int64(0)
        progress(ExchangeProgress(doneBytes: 0, totalBytes: total, doneFiles: 0, totalFiles: copies.count))
        for (i, copy) in copies.enumerated() {
            if isCancelled() { throw ExchangeError.cancelled }
            let from = dataRoot.appendingPathComponent(copy.source)
            let to = work.appendingPathComponent(copy.path)
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from, to: to)
                let (digest, bytes) = try sha256(of: to, isCancelled: isCancelled)
                files.append(ExchangeManifest.File(path: copy.path, bytes: bytes, sha256: digest, role: copy.role, memoryID: copy.memoryID))
                done += bytes
            } catch ExchangeError.cancelled {
                throw ExchangeError.cancelled
            } catch {
                throw ExchangeError.copyFailed(name: copy.source, reason: error.localizedDescription)
            }
            progress(ExchangeProgress(doneBytes: done, totalBytes: max(total, done), doneFiles: i + 1, totalFiles: copies.count))
        }
        if isCancelled() { throw ExchangeError.cancelled }

        var manifest = ExchangeManifest(exportID: exportID, createdAt: now, app: app, timeZone: calendar.timeZone.identifier,
                                        calendar: calendarName(calendar), days: days, contents: options.contents,
                                        counts: ExchangeBuilder.counts(diary, copies: copies), files: [])
        try add(Data(ExchangeBuilder.readme(manifest).utf8), ExchangeFormat.readmeName, .readme)
        manifest.files = files.sorted { $0.path < $1.path }
        // The manifest last: a folder without it is not complete.
        try encoder.encode(manifest).write(to: work.appendingPathComponent(ExchangeFormat.manifestName), options: .atomic)
        try fm.moveItem(at: work, to: final)
        finished = true
        return final
    }

    /// `name`, or "name 2", "name 3"… when a folder of that name is already there.
    static func freeName(_ name: String, in parent: URL) -> String {
        let fm = FileManager.default
        var candidate = name, n = 2
        while fm.fileExists(atPath: parent.appendingPathComponent(candidate).path) {
            candidate = "\(name) \(n)"
            n += 1
        }
        return candidate
    }

    /// Removes what earlier exports left in `parent`: finished folders that were shared or abandoned, and partial
    /// ones a crash left behind. The folder is the app's own temporary place for exports, so everything in it goes.
    static func clear(_ parent: URL) {
        let fm = FileManager.default
        for item in (try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: item) }
    }

    // MARK: SHA-256

    static func sha256(_ data: Data) -> String { ContentDigest.hex(ContentDigest.sha256(data)) }

    /// A file's digest and length, read a megabyte at a time (a video is never held in memory).
    static func sha256(of url: URL, isCancelled: () -> Bool = { false }) throws -> (digest: String, bytes: Int64) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Int64(0)
        var hasher = SHA256Hasher()
        while true {
            if isCancelled() { throw ExchangeError.cancelled }
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            bytes += Int64(chunk.count)
            hasher.update(chunk)
        }
        return (ContentDigest.hex(hasher.finalize()), bytes)
    }

    static func calendarName(_ calendar: Calendar) -> String {
        calendar.identifier == .gregorian ? "gregorian" : String(describing: calendar.identifier)
    }
}
