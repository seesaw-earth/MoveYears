// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Test doubles for the parts of the app that need Apple frameworks (video decoding, Core ML).
import Foundation
import CoreGraphics

struct VideoInfo {
    var duration: Double
    var aspect: Double
    var nominalFPS: Double
    var orientation: CGImagePropertyOrientation
    var naturalSize: CGSize
}

struct PassResult {
    var frames: [AnalyzedFrame]
    var estimator: String
}

enum YOLOPoseModelProvider { static let estimatorID = "ultralytics-yolo26l-pose-coreml-bundled" }
enum PoseNet { static func prewarm() {} }
enum HMRFrameBackend { static func prewarm() {} }
final class ThumbnailCache: @unchecked Sendable { static let shared = ThumbnailCache(); func invalidate(_ name: String) {} }

extension ProcessInfo { var isLowPowerModeEnabled: Bool { FakeEnv.lowPower } }
extension Notification.Name { static let NSProcessInfoPowerStateDidChange = Notification.Name("NSProcessInfoPowerStateDidChange") }

enum FakeEnv {
    nonisolated(unsafe) static var lowPower = false
    nonisolated(unsafe) static var perFrameDelay: useconds_t = 2000
    nonisolated(unsafe) static var estimator = YOLOPoseModelProvider.estimatorID
    nonisolated(unsafe) static var failInferenceAt: Int?
    nonisolated(unsafe) static var runs: [(id: String, pass: String, frames: Int, skipped: Int)] = []
    static let fixtures = URL(fileURLWithPath: (ProcessInfo.processInfo.environment["MOVEWELL_ROOT"] ?? FileManager.default.currentDirectoryPath) + "/Tests/MotorKitTests/Fixtures")
}

enum VideoAnalyzer {
    static func fixture(_ url: URL) throws -> PoseTrack {
        let parts = try String(contentsOf: url, encoding: .utf8).split(separator: ":")
        guard parts.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
        return try PoseBinary.decode(Data(contentsOf: FakeEnv.fixtures.appendingPathComponent("\(parts[1]).mgpose")))
    }

    static func probe(url: URL) async throws -> VideoInfo {
        let t = try fixture(url)
        let fps = Double(t.count - 1) / max(1e-6, (t.times.last ?? 0) - (t.times.first ?? 0))
        return VideoInfo(duration: t.header.durationSeconds, aspect: t.header.aspectRatio ?? 9.0 / 16, nominalFPS: fps.rounded(),
                         orientation: .up, naturalSize: CGSize(width: 720, height: 1280))
    }

    static func thumbnail(url: URL, duration: Double, maxSide: CGFloat = 400) async -> Data? { Data("jpeg".utf8) }

    static func run(url: URL, info: VideoInfo, plan: AnalysisPlan, pass: AnalysisPlan.Pass, skip: Set<Int64>,
                    control: AnalysisControl, checkpointEvery: Int = 0, estimatorID: String? = nil,
                    progress: @escaping @Sendable (Int, Int) -> Void,
                    checkpoint: (@Sendable ([AnalyzedFrame]) -> Void)? = nil) async throws -> PassResult {
        let track = try fixture(url)
        let all = AnalysisPipeline.frames(from: track)
        let expected = pass == .quick ? plan.frameCount(.quick) : max(1, (plan.estimatedFrames + plan.fullStride - 1) / plan.fullStride - skip.count)
        let name = url.lastPathComponent
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<PassResult, Error>) in
                DispatchQueue.global(qos: .utility).async {
                    var frames: [AnalyzedFrame] = []
                    var failure = false
                    for (k, f0) in all.enumerated() {
                        if control.isCancelled { break }
                        guard plan.includes(frame: k, in: pass), !skip.contains(AnalysisPlan.timeKey(f0.time)) else { continue }
                        control.waitIfNeeded()
                        if let at = FakeEnv.failInferenceAt, frames.count == at { failure = true; control.cancel(); break }
                        usleep(FakeEnv.perFrameDelay)
                        var f = f0
                        f.index = Int32(k)
                        frames.append(f)
                        if frames.count % 25 == 0 { progress(frames.count, max(expected, frames.count)) }
                        if checkpointEvery > 0, frames.count % checkpointEvery == 0, let checkpoint { checkpoint(frames) }
                    }
                    FakeEnv.runs.append((name, pass.rawValue, frames.count, skip.count))
                    if control.isCancelled {
                        if let checkpoint, !frames.isEmpty { checkpoint(frames) }
                        cont.resume(throwing: failure ? AnalysisInterrupted() : CancellationError())
                    } else {
                        progress(frames.count, frames.count)
                        cont.resume(returning: PassResult(frames: frames, estimator: FakeEnv.estimator))
                    }
                }
            }
        } onCancel: { control.cancel() }
    }
}

/// The hand pass without Vision: no hands found (the harness's fixtures have none).
enum HandPoseAnalyzer {
    static func run(url: URL, windows: [TaskWindow], control: AnalysisControl,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> HandTrack {
        progress(1)
        return HandTrack(times: [], values: [])
    }
}

/// The kept analysis's file operations, failing when `fail` says so (store checks R5; the reliability checks have a
/// fuller one).
final class FailingSafekeepingFS: SafekeepingFileSystem {
    struct Injected: Error {}
    private let live = LiveSafekeepingFileSystem()
    var fail: ((String, URL, URL?) -> Bool)?
    private func change(_ op: String, _ a: URL, _ b: URL? = nil, _ body: () throws -> Void) throws {
        if fail?(op, a, b) == true { throw Injected() }
        try body()
    }
    func fileExists(_ url: URL) -> Bool { live.fileExists(url) }
    func createDirectory(_ url: URL) throws { try change("mkdir", url) { try live.createDirectory(url) } }
    func move(_ from: URL, to: URL) throws { try change("move", from, to) { try live.move(from, to: to) } }
    func remove(_ url: URL) throws { try change("remove", url) { try live.remove(url) } }
    func read(_ url: URL) throws -> Data { try live.read(url) }
    func write(_ data: Data, to url: URL) throws { try change("write", url) { try live.write(data, to: url) } }
    func contents(_ url: URL) throws -> [String] { try live.contents(url) }
}
