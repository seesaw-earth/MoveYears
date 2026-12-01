// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Share-sheet items that produce their file only when the parent picks a destination, so the
// menus open instantly and nothing large is written unless it is actually shared.

import Foundation
import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers

/// Research pose JSON (PoseArchive), converted from the binary track on demand.
struct PoseJSONExport: Transferable {
    let memoryID: UUID
    let raw: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let id = item.memoryID, raw = item.raw
            let url = try await Task.detached(priority: .userInitiated) { try PoseStore.exportJSON(id: id, raw: raw) }.value
            return SentTransferredFile(url)
        }
    }
}

/// The stored results of the movement checks for one video, as JSON, for research. The app does not
/// display them (see DisplayPolicy); a deliberate export is the only way they leave the phone.
struct CheckResultsExport: Transferable, Sendable {
    let memoryID: UUID
    let context: String
    let videoFPS: Double?
    let recordedInApp: Bool
    let steadiness: CaptureSteadiness?

    init(memory: Memory) {
        memoryID = memory.id
        context = memory.context.rawValue
        videoFPS = memory.videoFPS
        recordedInApp = memory.dateOrigin == .recorded
        steadiness = memory.steadiness
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let request = item
            let url = try await Task.detached(priority: .userInitiated) { try request.write() }.value
            return SentTransferredFile(url)
        }
    }

    /// /2 (MoveWell): this identifier, an accurate notice, and the app and its version; every other field is as in /1
    /// (MoveGrow's), so a reader of /1 reads /2 by ignoring the new fields. Export only: the app never reads it back.
    private struct File: Encodable {
        let format = "movewell.check-results/2"
        let app = "MoveYears"
        let appVersion: String
        let notice = "Research build only. These are MoveGrow's experimental movement checks for infants, run on this device as a library: they describe infants, do not apply to adults, and their thresholds are engineering priors that have not been validated. MoveYears does not show them. Not a measurement, a screening result or a diagnosis."
        let memoryID: UUID
        let context: String
        let videoFPS: Double?
        let recordedInApp: Bool
        let steadiness: CaptureSteadiness?
        let report: MotorReport
    }

    func write() throws -> URL {
        guard let report = AnalysisPipeline.loadMotor(id: memoryID) else { throw CocoaError(.fileNoSuchFile) }
        let encoder = LocalFiles.jsonEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(memoryID).checks.json")
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = (info?["CFBundleVersion"] as? String).map { "(\($0))" }
        let version = [short, build].compactMap { $0 }.joined(separator: " ")
        let file = File(appVersion: version.isEmpty ? "unknown" : version, memoryID: memoryID, context: context, videoFPS: videoFPS,
                        recordedInApp: recordedInApp, steadiness: steadiness, report: report)
        try encoder.encode(file).write(to: url, options: .atomic)
        return url
    }
}

/// A section of a recording, cut without re-encoding (passthrough), e.g. to show a clinician.
struct VideoClipExport: Transferable {
    let source: URL
    let start: Double
    let end: Double

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .quickTimeMovie) { clip in
            SentTransferredFile(try await clip.export())
        }
    }

    func export() async throws -> URL {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(tr("MoveYears clip %1$@–%2$@", clock(start).replacingOccurrences(of: ":", with: "."), clock(end).replacingOccurrences(of: ":", with: ".")) + ".mov")
        session.timeRange = CMTimeRange(start: CMTime(seconds: max(0, start), preferredTimescale: 600),
                                        end: CMTime(seconds: end, preferredTimescale: 600))
        if #available(iOS 18.0, *) {
            try await session.export(to: url, as: .mov)
        } else {
            session.outputURL = url
            session.outputFileType = .mov
            await session.export()
            guard session.status == .completed else { throw session.error ?? CocoaError(.fileWriteUnknown) }
        }
        return url
    }
}
