// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The live pose for the unattended mode: YOLO26n-Pose on the Neural Engine (Apple Vision when the model is missing),
// a ByteTrack-style tracker that keeps following the person being tested (not a passer-by, not the picture on the
// TV), and One Euro smoothing. Adapted from Bopstep 2.7 (Pose/YOLOPoseEstimator, LetterboxRenderer,
// MultiPersonTracker, PoseFilters), the same author's dance app.
//
// Everything stays on the phone. The live pose only runs the test (LiveEvents.swift) and the pointing cursor; the
// measurements come from the recorded video's own analysis afterwards.

import Foundation
import CoreGraphics
import CoreImage
import CoreML
import CoreVideo
import Metal
import Vision

// MARK: - Pose

/// A keypoint in the oriented picture: x, y in 0…1 from the top left; c is the confidence.
struct LiveKeypoint: Equatable, Sendable {
    var x: Float
    var y: Float
    var c: Float

    static let missing = LiveKeypoint(x: 0, y: 0, c: 0)
    var isVisible: Bool { c >= LivePose.visibilityThreshold }
}

/// COCO-17 keypoints (YOLO pose order; LJ in LiveEvents.swift names the indices).
struct LivePose: Equatable, Sendable {
    static let visibilityThreshold: Float = 0.3
    var keypoints: [LiveKeypoint]

    init(keypoints: [LiveKeypoint]) {
        var k = Array(keypoints.prefix(LJ.count))
        while k.count < LJ.count { k.append(.missing) }
        self.keypoints = k
    }

    subscript(_ i: Int) -> LiveKeypoint {
        get { keypoints[i] }
        set { keypoints[i] = newValue }
    }

    var visibleCount: Int { keypoints.reduce(0) { $0 + ($1.isVisible ? 1 : 0) } }

    /// The points the live events read: x × aspect, y (both in picture heights); NaN where unseen.
    func frame(aspect: Double) -> [Vec2] {
        keypoints.map { $0.isVisible ? Vec2(Double($0.x) * aspect, Double($0.y)) : Vec2(.nan, .nan) }
    }

    /// Box around the visible keypoints (0…1), padded.
    func boundingBox(padding: CGFloat = 0.1) -> CGRect? {
        let v = keypoints.filter(\.isVisible)
        guard v.count >= 2, let x0 = v.map(\.x).min(), let x1 = v.map(\.x).max(),
              let y0 = v.map(\.y).min(), let y1 = v.map(\.y).max() else { return nil }
        let r = CGRect(x: CGFloat(x0), y: CGFloat(y0), width: CGFloat(x1 - x0), height: CGFloat(y1 - y0))
        return r.insetBy(dx: -r.width * padding - 0.01, dy: -r.height * padding - 0.01)
    }

    /// Shoulder midpoint to hip midpoint, in aspect-corrected picture heights (nil when unseen).
    func torsoLength(aspect: Double) -> Double? {
        let t = Live.torso(frame(aspect: aspect))
        return t.isFinite && t > 0 ? t : nil
    }
}

struct LiveDetection: Sendable {
    var box: CGRect
    var score: Float
    var pose: LivePose
}

private extension CGRect {
    var liveArea: CGFloat { max(0, width) * max(0, height) }
    func liveIoU(_ o: CGRect) -> CGFloat {
        let i = intersection(o)
        guard !i.isNull else { return 0 }
        let u = liveArea + o.liveArea - i.liveArea
        return u > 0 ? i.liveArea / u : 0
    }
}

// MARK: - Estimators

protocol LivePoseEstimating: AnyObject {
    func detect(in image: CIImage) throws -> [LiveDetection]
}

enum LiveEstimatorFactory {
    static let modelName = "yolo26n-pose"

    /// YOLO26n-Pose (compiled into the app from MoveWell/Live/Models), else Apple Vision.
    static func make() -> LivePoseEstimating {
        if let url = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc"),
           let yolo = try? LiveYOLOEstimator(modelURL: url, confidence: 0.3) {
            return yolo
        }
        return LiveVisionEstimator()
    }
}

/// Core ML inference for Ultralytics YOLO26-Pose: end-to-end [1, 300, 57] (no NMS) or classic [1, 56, N].
final class LiveYOLOEstimator: LivePoseEstimating {
    var confidence: Float
    private let model: MLModel
    private let inputName: String
    private let outputName: String
    private let renderer: LiveLetterbox

    init(modelURL: URL, confidence: Float) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .all
        model = try MLModel(contentsOf: modelURL, configuration: config)
        let desc = model.modelDescription
        guard let input = desc.inputDescriptionsByName.first(where: { $0.value.type == .image }),
              let output = desc.outputDescriptionsByName.first(where: { $0.value.type == .multiArray }) else {
            throw CocoaError(.featureUnsupported)
        }
        inputName = input.key
        outputName = output.key
        renderer = LiveLetterbox(side: input.value.imageConstraint?.pixelsWide ?? 640)
        self.confidence = confidence
    }

    func detect(in image: CIImage) throws -> [LiveDetection] {
        guard let rendered = renderer.render(image) else { return [] }
        let (buffer, transform) = rendered
        let provider = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(pixelBuffer: buffer)])
        let result = try model.prediction(from: provider)
        guard let array = result.featureValue(for: outputName)?.multiArrayValue else { return [] }
        return LiveYOLODecoder.decode(array, transform: transform, confidence: confidence, iou: 0.6, maxDetections: 10)
    }
}

/// Apple Vision's body pose, mapped to COCO-17 (used only when the YOLO model is not in the app).
final class LiveVisionEstimator: LivePoseEstimating {
    private static let map: [(VNHumanBodyPoseObservation.JointName, Int)] = [
        (.nose, 0), (.leftEye, 1), (.rightEye, 2), (.leftEar, 3), (.rightEar, 4),
        (.leftShoulder, 5), (.rightShoulder, 6), (.leftElbow, 7), (.rightElbow, 8), (.leftWrist, 9), (.rightWrist, 10),
        (.leftHip, 11), (.rightHip, 12), (.leftKnee, 13), (.rightKnee, 14), (.leftAnkle, 15), (.rightAnkle, 16),
    ]

    func detect(in image: CIImage) throws -> [LiveDetection] {
        let request = VNDetectHumanBodyPoseRequest()
        try VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { obs in
            var k = [LiveKeypoint](repeating: .missing, count: LJ.count)
            for (name, i) in Self.map {
                if let p = try? obs.recognizedPoint(name), p.confidence > 0 {
                    k[i] = LiveKeypoint(x: Float(p.location.x), y: Float(1 - p.location.y), c: p.confidence)
                }
            }
            let pose = LivePose(keypoints: k)
            guard let box = pose.boundingBox(padding: 0.05) else { return nil }
            return LiveDetection(box: box, score: obs.confidence, pose: pose)
        }
    }
}

// MARK: - Letterbox (Ultralytics' preprocessing, pad value 114)

struct LiveLetterboxTransform: Sendable {
    let scale: Float, padX: Float, padY: Float, sourceWidth: Float, sourceHeight: Float

    func normalize(x: Float, y: Float) -> (Float, Float) {
        (((x - padX) / scale) / sourceWidth, ((y - padY) / scale) / sourceHeight)
    }

    func normalizedRect(x1: Float, y1: Float, x2: Float, y2: Float) -> CGRect {
        let a = normalize(x: x1, y: y1), b = normalize(x: x2, y: y2)
        return CGRect(x: CGFloat(min(a.0, b.0)), y: CGFloat(min(a.1, b.1)),
                      width: CGFloat(abs(b.0 - a.0)), height: CGFloat(abs(b.1 - a.1)))
    }
}

final class LiveLetterbox {
    let side: Int
    private let context: CIContext
    private var pool: CVPixelBufferPool?
    private let background: CIImage

    init(side: Int) {
        self.side = side
        let options: [CIContextOption: Any] = [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false]
        if let device = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: device, options: options)
        } else {
            context = CIContext(options: options)
        }
        let gray = CIColor(red: 114.0 / 255, green: 114.0 / 255, blue: 114.0 / 255)
        background = CIImage(color: gray).cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: side,
            kCVPixelBufferHeightKey as String: side,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
    }

    func render(_ image: CIImage) -> (CVPixelBuffer, LiveLetterboxTransform)? {
        guard let pool else { return nil }
        let extent = image.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else { return nil }
        var output: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &output)
        guard let buffer = output else { return nil }
        let sideF = CGFloat(side)
        let s = min(sideF / extent.width, sideF / extent.height)
        let w = extent.width * s, h = extent.height * s
        let px = (sideF - w) / 2, py = (sideF - h) / 2
        let placed = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
            .transformed(by: CGAffineTransform(translationX: px, y: py))
            .composited(over: background)
            .cropped(to: CGRect(x: 0, y: 0, width: sideF, height: sideF))
        context.render(placed, to: buffer, bounds: CGRect(x: 0, y: 0, width: sideF, height: sideF), colorSpace: nil)
        return (buffer, LiveLetterboxTransform(scale: Float(s), padX: Float(px), padY: Float(py),
                                               sourceWidth: Float(extent.width), sourceHeight: Float(extent.height)))
    }
}

enum LiveYOLODecoder {
    enum Layout: Equatable {
        case endToEnd(rowsAxis: Int)
        case raw(anchorsAxis: Int)
    }

    static let keypointCount = 17
    static let endToEndFeatures = 6 + keypointCount * 3   // 57
    static let rawFeatures = 5 + keypointCount * 3        // 56

    static func layout(for shape: [Int]) -> Layout? {
        guard shape.count >= 2 else { return nil }
        let d1 = shape[shape.count - 2], d2 = shape[shape.count - 1]
        if d2 == endToEndFeatures { return .endToEnd(rowsAxis: 0) }
        if d1 == endToEndFeatures && d2 != rawFeatures { return .endToEnd(rowsAxis: 1) }
        if d1 == rawFeatures { return .raw(anchorsAxis: 1) }
        if d2 == rawFeatures { return .raw(anchorsAxis: 0) }
        return nil
    }

    static func decode(_ array: MLMultiArray, transform: LiveLetterboxTransform, confidence: Float, iou: Float,
                       maxDetections: Int) -> [LiveDetection] {
        let shape = array.shape.map(\.intValue)
        let strides = array.strides.map(\.intValue)
        guard let layout = layout(for: shape) else { return [] }
        let n = shape.count
        let dimA = shape[n - 2], dimB = shape[n - 1]
        let strideA = strides[n - 2], strideB = strides[n - 1]
        return withReader(array) { read -> [LiveDetection] in
            switch layout {
            case .endToEnd(let rowsAxis):
                let rows = rowsAxis == 0 ? dimA : dimB
                let rowStride = rowsAxis == 0 ? strideA : strideB
                let fs = rowsAxis == 0 ? strideB : strideA
                var out: [LiveDetection] = []
                for r in 0..<rows {
                    let base = r * rowStride
                    let score = read(base + 4 * fs)
                    guard score >= confidence else { continue }
                    let box = transform.normalizedRect(x1: read(base), y1: read(base + fs), x2: read(base + 2 * fs), y2: read(base + 3 * fs))
                    out.append(LiveDetection(box: box, score: score,
                                             pose: readPose(read, base: base, first: 6, fs: fs, transform: transform)))
                }
                return nms(out, iou: max(iou, 0.75), limit: maxDetections)
            case .raw(let anchorsAxis):
                let anchors = anchorsAxis == 0 ? dimA : dimB
                let aStride = anchorsAxis == 0 ? strideA : strideB
                let fs = anchorsAxis == 0 ? strideB : strideA
                var candidates: [(Int, Float)] = []
                for a in 0..<anchors {
                    let s = read(a * aStride + 4 * fs)
                    if s >= confidence { candidates.append((a, s)) }
                }
                candidates.sort { $0.1 > $1.1 }
                if candidates.count > 200 { candidates.removeLast(candidates.count - 200) }
                var dets: [LiveDetection] = []
                for (a, s) in candidates {
                    let base = a * aStride
                    let cx = read(base), cy = read(base + fs), w = read(base + 2 * fs), h = read(base + 3 * fs)
                    let box = transform.normalizedRect(x1: cx - w / 2, y1: cy - h / 2, x2: cx + w / 2, y2: cy + h / 2)
                    dets.append(LiveDetection(box: box, score: s, pose: readPose(read, base: base, first: 5, fs: fs, transform: transform)))
                }
                return nms(dets, iou: iou, limit: maxDetections)
            }
        }
    }

    private static func readPose(_ read: (Int) -> Float, base: Int, first: Int, fs: Int, transform: LiveLetterboxTransform) -> LivePose {
        var k: [LiveKeypoint] = []
        k.reserveCapacity(keypointCount)
        for i in 0..<keypointCount {
            let o = base + (first + i * 3) * fs
            let (nx, ny) = transform.normalize(x: read(o), y: read(o + fs))
            k.append(LiveKeypoint(x: nx, y: ny, c: read(o + 2 * fs)))
        }
        return LivePose(keypoints: k)
    }

    static func nms(_ detections: [LiveDetection], iou: Float, limit: Int) -> [LiveDetection] {
        var kept: [LiveDetection] = []
        for d in detections.sorted(by: { $0.score > $1.score }) {
            if kept.contains(where: { Float($0.box.liveIoU(d.box)) > iou }) { continue }
            kept.append(d)
            if kept.count >= limit { break }
        }
        return kept
    }

    private static func withReader<R>(_ array: MLMultiArray, _ body: ((Int) -> Float) -> R) -> R {
        switch array.dataType {
        case .float32:
            return array.withUnsafeBufferPointer(ofType: Float.self) { p in body { p[$0] } }
        case .double:
            return array.withUnsafeBufferPointer(ofType: Double.self) { p in body { Float(p[$0]) } }
        default:
            #if arch(arm64)
            if array.dataType == .float16 {
                return array.withUnsafeBufferPointer(ofType: Float16.self) { p in body { Float(p[$0]) } }
            }
            #endif
            return body { array[$0].floatValue }
        }
    }
}

// MARK: - Smoothing (One Euro filter: steady when still, quick when moving)

struct LiveOneEuro {
    var minCutoff: Double
    var beta: Double
    var dCutoff: Double
    private var xPrev: Double?
    private var dxPrev = 0.0
    private var tPrev: Double?

    init(minCutoff: Double = 1.4, beta: Double = 5.0, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    mutating func filter(_ x: Double, at t: Double) -> Double {
        guard let xp = xPrev, let tp = tPrev, t > tp else {
            xPrev = x
            tPrev = t
            return x
        }
        let dt = t - tp
        let ad = alpha(dt, dCutoff)
        let dxHat = ad * (x - xp) / dt + (1 - ad) * dxPrev
        let a = alpha(dt, minCutoff + beta * abs(dxHat))
        let xHat = a * x + (1 - a) * xp
        xPrev = xHat
        dxPrev = dxHat
        tPrev = t
        return xHat
    }

    mutating func reset() {
        xPrev = nil
        tPrev = nil
        dxPrev = 0
    }

    private func alpha(_ dt: Double, _ cutoff: Double) -> Double {
        1 / (1 + 1 / (2 * Double.pi * cutoff) / dt)
    }
}

/// One Euro smoothing for each keypoint; a joint starts afresh after 0.3 s unseen.
struct LivePoseSmoother {
    private var fx = [LiveOneEuro](repeating: LiveOneEuro(), count: LJ.count)
    private var fy = [LiveOneEuro](repeating: LiveOneEuro(), count: LJ.count)
    private var lastSeen = [Double](repeating: -1, count: LJ.count)

    mutating func smooth(_ pose: LivePose, at t: Double) -> LivePose {
        var out = pose.keypoints
        for i in 0..<LJ.count where out[i].isVisible {
            if lastSeen[i] < 0 || t - lastSeen[i] > 0.3 {
                fx[i].reset()
                fy[i].reset()
            }
            out[i].x = Float(fx[i].filter(Double(out[i].x), at: t))
            out[i].y = Float(fy[i].filter(Double(out[i].y), at: t))
            lastSeen[i] = t
        }
        return LivePose(keypoints: out)
    }

    mutating func reset() { self = LivePoseSmoother() }
}

// MARK: - Following the person being tested

/// ByteTrack-style tracking (Bopstep's MultiPersonTracker, live part) with one subject: the person in the chair or
/// on the start line when the test began. A helper walking past, or the person's picture on a TV in view, starts
/// its own track and is never measured. When the subject's track is lost for a moment, the track that appears
/// where it was, at about its size, takes over.
final class LiveSubjectTracker {
    final class Track {
        let id: Int
        var box: CGRect
        var velocity = CGVector.zero
        var lastTime: Double
        var lastPose: LivePose
        var seen = 1

        init(id: Int, detection: LiveDetection, time: Double) {
            self.id = id
            box = detection.box
            lastTime = time
            lastPose = detection.pose
        }

        func predictedBox(at t: Double) -> CGRect {
            let dt = CGFloat(min(max(t - lastTime, 0), 0.5))
            return box.offsetBy(dx: velocity.dx * dt, dy: velocity.dy * dt)
        }
    }

    var highThreshold: Float = 0.45
    var lowThreshold: Float = 0.15
    var maxLostTime = 1.5
    private(set) var active: [Track] = []
    private var nextID = 1
    private(set) var subjectID: Int?
    private var subjectBox: CGRect?
    private var subjectLostAt: Double?
    /// People in view in the latest frame.
    private(set) var peopleInView = 0

    /// Forget the subject (a new station: whoever is in the picture next).
    func reset() {
        active = []
        subjectID = nil
        subjectBox = nil
        subjectLostAt = nil
    }

    /// The subject's detection in this frame (nil: not seen).
    func update(_ detections: [LiveDetection], at time: Double) -> LiveDetection? {
        var assigned: [Int: LiveDetection] = [:]
        var freeTracks = Set(active.indices)
        var freeDets = Set(detections.indices)
        let high = detections.indices.filter { detections[$0].score >= highThreshold }
        let low = detections.indices.filter { detections[$0].score < highThreshold && detections[$0].score >= lowThreshold }

        func match(_ idx: [Int], minSimilarity: Double) {
            var pairs: [(t: Int, d: Int, s: Double)] = []
            for ti in freeTracks {
                let predicted = active[ti].predictedBox(at: time)
                for di in idx where freeDets.contains(di) {
                    let s = similarity(active[ti], predicted, detections[di])
                    if s >= minSimilarity { pairs.append((ti, di, s)) }
                }
            }
            pairs.sort { $0.s > $1.s }
            for p in pairs where freeTracks.contains(p.t) && freeDets.contains(p.d) {
                freeTracks.remove(p.t)
                freeDets.remove(p.d)
                apply(detections[p.d], to: active[p.t], at: time)
                assigned[active[p.t].id] = detections[p.d]
            }
        }
        match(high, minSimilarity: 0.25)
        match(low, minSimilarity: 0.45)
        for di in high where freeDets.contains(di) {
            let track = Track(id: nextID, detection: detections[di], time: time)
            nextID += 1
            active.append(track)
            assigned[track.id] = detections[di]
        }
        active.removeAll { time - $0.lastTime > maxLostTime }
        peopleInView = assigned.count

        // The subject: the biggest person when none is chosen yet; the same track after that.
        if subjectID == nil, let biggest = assigned.max(by: { $0.value.box.liveArea < $1.value.box.liveArea }) {
            subjectID = biggest.key
        }
        if let id = subjectID, let d = assigned[id] {
            subjectBox = d.box
            subjectLostAt = nil
            return d
        }
        // Lost: after a moment, take over a track where the subject was, about its size
        if subjectLostAt == nil { subjectLostAt = time }
        if let box = subjectBox, let lostAt = subjectLostAt, time - lostAt > 0.3 {
            let candidates = assigned.filter { _, d in
                let ratio = sqrt(d.box.liveArea / max(box.liveArea, 1e-5))
                let dist = hypot(d.box.midX - box.midX, d.box.midY - box.midY)
                return ratio > 0.5 && ratio < 2 && dist < max(box.width, box.height) * 1.5
            }
            if let best = candidates.min(by: { hypot($0.value.box.midX - box.midX, $0.value.box.midY - box.midY)
                                              < hypot($1.value.box.midX - box.midX, $1.value.box.midY - box.midY) }) {
                subjectID = best.key
                subjectBox = best.value.box
                subjectLostAt = nil
                return best.value
            }
        }
        return nil
    }

    private func apply(_ d: LiveDetection, to track: Track, at t: Double) {
        let dt = t - track.lastTime
        if dt > 1e-3 {
            let vx = (d.box.midX - track.box.midX) / CGFloat(dt)
            let vy = (d.box.midY - track.box.midY) / CGFloat(dt)
            track.velocity = CGVector(dx: track.velocity.dx * 0.6 + vx * 0.4, dy: track.velocity.dy * 0.6 + vy * 0.4)
        }
        track.box = d.box
        track.lastTime = t
        track.lastPose = d.pose
        track.seen += 1
    }

    private func similarity(_ track: Track, _ predicted: CGRect, _ d: LiveDetection) -> Double {
        let iou = Double(predicted.liveIoU(d.box))
        let scale = sqrt(max(predicted.liveArea, 1e-4))
        let ks = keypointSimilarity(track.lastPose, d.pose, scale: scale)
        let dist = hypot(predicted.midX - d.box.midX, predicted.midY - d.box.midY) / max(max(predicted.width, predicted.height), 0.05)
        if iou < 0.05 && dist > 1.0 { return 0 }
        return 0.55 * iou + 0.45 * ks
    }

    private func keypointSimilarity(_ a: LivePose, _ b: LivePose, scale: CGFloat) -> Double {
        var sum = 0.0, n = 0
        let s2 = Double(scale * scale)
        for i in 0..<LJ.count {
            let ka = a[i], kb = b[i]
            guard ka.isVisible, kb.isVisible else { continue }
            let dx = Double(ka.x - kb.x), dy = Double(ka.y - kb.y)
            sum += exp(-((dx * dx + dy * dy) / s2) / (2 * 0.1 * 0.1))
            n += 1
        }
        return n >= 3 ? sum / Double(n) : 0
    }
}
