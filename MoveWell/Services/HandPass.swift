// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The hand points for the hand-movement test (finger tapping, opening and closing the hand, turning it): Apple
// Vision's hand pose (21 points per hand, VNDetectHumanHandPoseRequest) on every frame of the parts of the video
// the app timed, at the video's own frame rate (the test records at 60 fps). The body engines see a hand as a few
// pixels at the end of an arm; Vision's hand model is made for fingers. On the device, nothing leaves it.
//
// Stored beside the video as "<id>.hands" (Services/HandTrack.swift).

import Foundation
import AVFoundation
import Vision
import ImageIO

/// Runs Vision's hand pose over the timed parts of a video.
enum HandPoseAnalyzer {
    /// Vision's joints in HJ order.
    private static let joints: [VNHumanHandPoseObservation.JointName] = [
        .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP, .indexTip,
        .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP, .ringTip,
        .littleMCP, .littlePIP, .littleDIP, .littleTip,
    ]

    /// Frames within these windows (± half a second) are analysed; the rest of the video is skipped.
    static func run(url: URL, windows: [TaskWindow], control: AnalysisControl,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> HandTrack {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let transform = try await track.load(.preferredTransform)
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        let orientation = VideoAnalyzer.displayOrientation(for: transform)
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        let aspect = abs(bounds.width) / max(1, abs(bounds.height))
        let spans = windows.map { ($0.start - 0.5, $0.start + $0.planned + 0.5) }
        let total = max(0.1, spans.map { min($0.1, duration) - max(0, $0.0) }.filter { $0 > 0 }.reduce(0, +))
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw CocoaError(.fileReadUnknown) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        defer { if reader.status == .reading { reader.cancelReading() } }
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        var times: [Double] = []
        var values: [Float] = []
        var done = 0.0, lastT = -1.0, lastReport = 0.0
        while let sample = output.copyNextSampleBuffer() {
            if control.isCancelled { throw CancellationError() }
            control.waitIfNeeded()
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard t.isFinite, spans.contains(where: { $0.0 <= t && t <= $0.1 }), let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            if lastT >= 0 { done += min(0.2, max(0, t - lastT)) }
            lastT = t
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:])
            try autoreleasepool { try handler.perform([request]) }
            values.append(contentsOf: frame(request.results ?? [], aspect: aspect))
            times.append(t)
            if done - lastReport >= 0.5 {
                lastReport = done
                progress(min(1, done / total))
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }
        progress(1)
        return HandTrack(times: times, values: values)
    }

    /// One frame: two hands (left, right) × 21 × (x, y, confidence). Vision's chirality decides the hand when it
    /// tells two hands apart; otherwise the picture decides: the phone faces the person, so their right hand is on
    /// the picture's left.
    private static func frame(_ results: [VNHumanHandPoseObservation], aspect: Double) -> [Float] {
        let empty = [Float](repeating: .nan, count: HJ.count * 3).enumerated().map { $0.offset % 3 == 2 ? 0 : $0.element }
        var slots: [[Float]?] = [nil, nil]
        var points: [(chirality: VNChirality, x: Double, row: [Float])] = []
        for obs in results.prefix(2) {
            guard let all = try? obs.recognizedPoints(.all) else { continue }
            var row: [Float] = []
            var xs: [Double] = []
            for j in joints {
                if let p = all[j], p.confidence > 0 {
                    let x = Double(p.location.x) * aspect, y = 1 - Double(p.location.y)
                    row += [Float(x), Float(y), p.confidence]
                    xs.append(x)
                } else {
                    row += [.nan, .nan, 0]
                }
            }
            let cx = xs.isEmpty ? aspect / 2 : xs.reduce(0, +) / Double(xs.count)
            points.append((obs.chirality, cx, row))
        }
        if points.count == 2, Set([points[0].chirality, points[1].chirality]) == Set([VNChirality.left, .right]) {
            for p in points { slots[p.chirality == .left ? 0 : 1] = p.row }
        } else if points.count == 2 {
            let sorted = points.sorted { $0.x < $1.x }
            slots[1] = sorted[0].row                    // the picture's left: the person's right hand
            slots[0] = sorted[1].row
        } else if let p = points.first {
            switch p.chirality {
            case .left: slots[0] = p.row
            case .right: slots[1] = p.row
            default: slots[p.x < aspect / 2 ? 1 : 0] = p.row
            }
        }
        return (slots[0] ?? empty) + (slots[1] ?? empty)
    }
}
