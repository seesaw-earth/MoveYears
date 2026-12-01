// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// State of the review screen's 3D tab for one memory: the 3D track written by the analysis (InstantHMR
// engine), its smoothed copy for display, and what the 3D figure needs (body scale, the mat or rug
// under it). Also the 3D data export.

import Foundation
import CoreTransferable
import UniformTypeIdentifiers

@MainActor final class Pose3DModel: ObservableObject {
    @Published private(set) var track: HMRTrack?
    @Published private(set) var smoothedTrack: HMRTrack?
    @Published private(set) var loaded = false
    @Published var smooth = true
    /// Typical body extent (m) of the track, so the 3D view keeps one scale.
    @Published private(set) var radius: Float = 1
    /// The person's proportions over the video (the figure's thickness and trunk widths).
    @Published private(set) var shape = BodyShape.unknown
    /// The mat or rug under the 3D figure (none for people being helped).
    @Published private(set) var floor: FigureFloor?
    /// The legs were not in the picture (YOLO's keypoints): the figure is drawn seated (HMRTrack.seatedForDisplay)
    /// and the panel says so; its legs are not the model's guess and not measured.
    @Published private(set) var legsNotSeen = false

    /// What the 3D view draws.
    var shown: HMRTrack? { smooth ? (smoothedTrack ?? track) : track }

    /// (Re)reads the memory's 3D track, e.g. after its analysis finished.
    func load(memoryID: UUID, context: RecordingContext) async {
        let stored = await Task.detached(priority: .userInitiated) { () -> (HMRTrack, HMRTrack, Float, BodyShape, FigureFloor?, Bool)? in
            guard let raw = HMRTrack.load(memoryID: memoryID), raw.detectedCount > 0 else { return nil }
            let unseen = raw.yoloTrack().map { !BodyCoverage.of(track: $0).legsSeen } ?? false
            let t = unseen ? raw.seatedForDisplay() : raw
            let shape = BodyFigure.measure(t)
            // Smoothed first, then seated again: the legs at rest stay exactly still.
            let smooth = unseen ? raw.smoothed().seatedForDisplay() : t.smoothed()
            return (t, smooth, t.typicalRadius, shape, FigureFloor.make(track: t, context: context, torso: shape.torso), unseen)
        }.value
        if let stored {
            track = stored.0
            smoothedTrack = stored.1
            radius = stored.2
            shape = stored.3
            floor = stored.4
            legsNotSeen = stored.5
        } else {
            track = nil
            smoothedTrack = nil
            floor = nil
            legsNotSeen = false
        }
        loaded = true
    }
}

/// The 3D track as research JSON, written only when a share destination is chosen.
struct HMRJSONExport: Transferable {
    let memoryID: UUID

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let id = item.memoryID
            let url = try await Task.detached(priority: .userInitiated) { () throws -> URL in
                guard let track = HMRTrack.load(memoryID: id) else { throw CocoaError(.fileReadNoSuchFile) }
                return try track.exportJSON(memoryID: id)
            }.value
            return SentTransferredFile(url)
        }
    }
}
