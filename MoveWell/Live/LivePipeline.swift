// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The camera's live frames in the unattended mode: the person's pose about 15 times a second (LivePose.swift), the
// light in the picture (for the setup check), and — only when a screen asks (wantsPicture) — a small picture made from
// the analysed frames; the live picture on screen is the camera's own feed (LiveCameraView). Runs on the camera's pose
// queue, one frame at a time, and hands each result to the main actor. Nothing is stored; the recording itself is the
// camera's movie file as for every test.

import Foundation
import AVFoundation
import CoreImage
import ImageIO

/// The brightness of the picture on an 8 × 8 grid (in the oriented picture, like the keypoints), and the share of
/// almost-white samples (a window or lamp in view). After Bopstep's CameraLight.
struct LiveLight: Sendable, Equatable {
    static let gridSize = 8
    var grid: [Float]
    var mean: Float
    var blownOut: Float

    /// Average brightness inside and outside a box (0…1, the oriented picture).
    func brightness(inside box: CGRect) -> (inside: Float, outside: Float)? {
        let n = Self.gridSize
        var si: Float = 0, ni: Float = 0, so: Float = 0, no: Float = 0
        for gy in 0..<n {
            for gx in 0..<n {
                let c = CGPoint(x: (CGFloat(gx) + 0.5) / CGFloat(n), y: (CGFloat(gy) + 0.5) / CGFloat(n))
                if box.contains(c) { si += grid[gy * n + gx]; ni += 1 } else { so += grid[gy * n + gx]; no += 1 }
            }
        }
        guard ni > 0, no > 0 else { return nil }
        return (si / ni, so / no)
    }

    /// Samples the luma plane (4:2:0) or BGRA; `orientation` turns the camera's frame upright.
    init?(pixelBuffer pb: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(pb)
        let yuv = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let base: UnsafeMutableRawPointer?
        let width: Int, height: Int, bytesPerRow: Int
        if yuv {
            base = CVPixelBufferGetBaseAddressOfPlane(pb, 0)
            width = CVPixelBufferGetWidthOfPlane(pb, 0)
            height = CVPixelBufferGetHeightOfPlane(pb, 0)
            bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        } else if format == kCVPixelFormatType_32BGRA {
            base = CVPixelBufferGetBaseAddress(pb)
            width = CVPixelBufferGetWidth(pb)
            height = CVPixelBufferGetHeight(pb)
            bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        } else {
            return nil
        }
        guard let base, width > 16, height > 16 else { return nil }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let n = Self.gridSize
        var sums = [Float](repeating: 0, count: n * n), counts = [Float](repeating: 0, count: n * n)
        var total: Float = 0, samples: Float = 0, blown: Float = 0
        let step = max(4, min(width, height) / 90)
        var y = step / 2
        while y < height {
            let row = pixels + y * bytesPerRow
            var x = step / 2
            while x < width {
                let v: Float
                if yuv {
                    v = Float(row[x])
                } else {
                    let p = row + x * 4
                    v = 0.114 * Float(p[0]) + 0.587 * Float(p[1]) + 0.299 * Float(p[2])
                }
                let (u, w) = Self.oriented(Double(x) / Double(width), Double(y) / Double(height), orientation)
                let cell = min(n - 1, Int(w * Double(n))) * n + min(n - 1, Int(u * Double(n)))
                sums[cell] += v; counts[cell] += 1
                total += v; samples += 1
                if v > 242 { blown += 1 }
                x += step
            }
            y += step
        }
        guard samples > 0 else { return nil }
        grid = (0..<(n * n)).map { counts[$0] > 0 ? sums[$0] / counts[$0] / 255 : 0 }
        mean = total / samples / 255
        blownOut = blown / samples
    }

    /// A point of the camera's frame (0…1) in the upright picture.
    static func oriented(_ x: Double, _ y: Double, _ o: CGImagePropertyOrientation) -> (Double, Double) {
        switch o {
        case .right: return (1 - y, x)
        case .left: return (y, 1 - x)
        case .down: return (1 - x, 1 - y)
        default: return (x, y)
        }
    }
}

/// A picture for the screens (Sendable wrapper).
struct LivePicture: @unchecked Sendable {
    let image: CGImage
}

/// One analysed frame, on the main actor.
struct LiveResult: Sendable {
    /// Host-clock seconds of the frame (the same clock as the recording's start and the start beep).
    var hostTime: Double
    var pose: LivePose?
    /// Width / height of the upright picture.
    var aspect: Double
    var people: Int
    var light: LiveLight?
    var picture: LivePicture?
    /// The tracker's ID for the person followed (a change means another person is followed now).
    var subject: Int? = nil
}

final class LivePipeline: @unchecked Sendable {
    /// At most this many analyses a second (YOLO26n takes a few milliseconds on the Neural Engine).
    var rate = 15.0
    /// Deliver a small picture of the room with each result (about 6 a second). Off by default: the screens show
    /// the camera's own feed (LiveCameraView), which is faster and costs no conversion here.
    var wantsPicture = false
    var onResult: (@MainActor (LiveResult) -> Void)?

    private var estimator: LivePoseEstimating?
    private let tracker = LiveSubjectTracker()
    private var smoother = LivePoseSmoother()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var lastRun = -1.0
    private var frames = 0
    private let lock = NSLock()
    private var resetRequested = false

    /// Forget the person followed (a new station or a new test): whoever is in view next is followed.
    func resetSubject() {
        lock.lock(); resetRequested = true; lock.unlock()
    }

    /// Called on the camera's pose queue, one frame at a time: each frame the camera delivers while no other is
    /// being analysed.
    func process(_ sampleBuffer: CMSampleBuffer, orientation: CGImagePropertyOrientation, clock: CMClock?) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let host = clock.map { CMSyncConvertTime(pts, from: $0, to: CMClockGetHostTimeClock()).seconds } ?? pts.seconds
        guard host - lastRun >= 1 / rate - 0.004, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastRun = host
        lock.lock()
        let reset = resetRequested
        resetRequested = false
        lock.unlock()
        if reset {
            tracker.reset()
            smoother.reset()
        }
        if estimator == nil { estimator = LiveEstimatorFactory.make() }
        let image = CIImage(cvPixelBuffer: pixels).oriented(orientation)
        let extent = image.extent
        let aspect = extent.height > 0 ? Double(extent.width / extent.height) : 1
        let detections = (try? estimator?.detect(in: image)) ?? []
        let subject = tracker.update(detections, at: host)
        let pose = subject.map { smoother.smooth($0.pose, at: host) }
        frames += 1
        let light = frames % 8 == 1 ? LiveLight(pixelBuffer: pixels, orientation: orientation) : nil
        var picture: LivePicture?
        if wantsPicture && frames % 2 == 0 {
            let scale = 360 / max(extent.height, 1)
            let small = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            if let cg = context.createCGImage(small, from: small.extent) { picture = LivePicture(image: cg) }
        }
        let result = LiveResult(hostTime: host, pose: pose, aspect: aspect, people: tracker.peopleInView, light: light, picture: picture,
                                subject: subject == nil ? nil : tracker.subjectID)
        let deliver = onResult
        DispatchQueue.main.async {
            MainActor.assumeIsolated { deliver?(result) }
        }
    }

    static var hostNow: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
}
