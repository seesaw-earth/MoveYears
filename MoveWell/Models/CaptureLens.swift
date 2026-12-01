// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Which camera films, and which of its pictures (Foundation only; checked on Linux by Checks/linux/ux_main.swift).
//
// Every camera the app uses takes the widest picture the phone has on that side: on most iPhones the back camera's
// ultra-wide lens (0.5×), on the front the widest of its formats — so the whole body fits from closer, in a small
// room. The picture stays 1280 × 720 at the frame rate the test asks for, as before, so the files, the analysis and the
// storage estimates do not change; only the lens and how much of the room it sees.
//
// Which side films: the back camera, except when the person films themselves with no TV to show the instructions (the
// recorded exercise, the tests on your own): then the front camera, so the phone's screen — the instructions, the
// picture, the choices — faces the person. Chosen when the session's camera starts; never changed while it runs (the
// person would have to turn the phone round).
//
// The lens is kept with each recording (Memory.lens, RecordingSegmentRecord.lens): the 3D analysis still assumes
// InstantHMR's default focal length, and a later analysis can use the real one.

import Foundation

/// The side of the phone that films the person.
enum CameraFacing: String, Codable, Hashable, Sendable {
    case back, front
}

/// The lens and picture a recording was made with.
struct CaptureLens: Codable, Hashable, Sendable {
    var facing: CameraFacing
    /// "ultraWide", "wide", "trueDepth" or "other".
    var kind: String
    /// The format's field of view along the picture's long side, in degrees (AVCaptureDevice.Format.videoFieldOfView).
    var fieldOfView: Double
    /// The picture as the camera delivers it (landscape: width ≥ height).
    var width: Int
    var height: Int
}

/// The widest picture on one side of the phone, at the size and rate the app records.
enum CameraLensChooser {
    /// One of a camera's formats, as AVFoundation describes it.
    struct Format: Equatable, Sendable {
        /// Its place in the device's `formats`.
        var index: Int
        var width: Int
        var height: Int
        var fieldOfView: Double
        var maxFrameRate: Double
    }

    /// One physical camera (no virtual multi-camera device: those switch lenses by themselves).
    struct Camera: Equatable, Sendable {
        /// Its place in the list given.
        var index: Int
        var kind: String
        var facing: CameraFacing
        var formats: [Format]
    }

    struct Choice: Equatable, Sendable {
        var camera: Int
        /// nil: no format of this size; the session preset chooses one on this camera, as before.
        var format: Int?
        var fieldOfView: Double?
    }

    /// Fields of view this close count as the same; the wide lens is then kept (it focuses and is sharper).
    static let sameFieldOfView = 0.5

    /// The camera and format with the widest field of view on `facing`, among the formats of exactly `width` × `height`
    /// that reach `fps` (else 30 frames a second). nil: no camera on that side.
    static func choose(_ cameras: [Camera], facing: CameraFacing, width: Int = 1280, height: Int = 720, fps: Int = 30) -> Choice? {
        let side = cameras.filter { $0.facing == facing }
        guard !side.isEmpty else { return nil }
        func candidates(_ rate: Int) -> [(camera: Camera, format: Format)] {
            side.flatMap { c in
                c.formats.filter { $0.width == width && $0.height == height && $0.maxFrameRate + 0.5 >= Double(rate) }.map { (c, $0) }
            }
        }
        var found = candidates(fps)
        if found.isEmpty, fps > 30 { found = candidates(30) }
        guard let widest = found.map(\.format.fieldOfView).max() else {
            // No format of that size: the wide lens with the session preset, as the app always did.
            let fallback = side.first { $0.kind == "wide" } ?? side[0]
            return Choice(camera: fallback.index, format: nil, fieldOfView: nil)
        }
        let best = found
            .filter { widest - $0.format.fieldOfView <= sameFieldOfView }
            .min { a, b in
                let aw = a.camera.kind == "wide", bw = b.camera.kind == "wide"
                if aw != bw { return aw }
                if a.format.fieldOfView != b.format.fieldOfView { return a.format.fieldOfView > b.format.fieldOfView }
                if a.camera.index != b.camera.index { return a.camera.index < b.camera.index }
                return a.format.index < b.format.index
            }!
        return Choice(camera: best.camera.index, format: best.format.index, fieldOfView: best.format.fieldOfView)
    }

    /// The side that films: the front camera when the person films themselves and no TV shows the instructions, so
    /// the screen faces them; otherwise the back camera.
    static func facing(selfFilming: Bool, tvConnected: Bool) -> CameraFacing {
        selfFilming && !tvConnected ? .front : .back
    }
}
