// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell: from a video's stored pose tracks to the experimental video estimates of the test it recorded.
// The 3D track (InstantHMR, metres) is used when there is one; otherwise the 2D track (YOLO, normalized) with
// the person's height for scale. Called off the main actor after each analysis pass; Foundation only.

import Foundation

enum AssessmentPipeline {
    /// 2D keypoints below this confidence count as missing (as in MotorPose).
    static let confidenceFloor: Float = 0.30

    /// The 26 keypoints from InstantHMR's MHR70 (heels, toes, middle and index fingertips, and the index and
    /// little-finger knuckles included).
    static let mhrIndex: [AJ: Int] = [
        .nose: MHR70.nose, .neck: MHR70.neck, .lShoulder: MHR70.leftShoulder, .rShoulder: MHR70.rightShoulder,
        .lElbow: MHR70.leftElbow, .rElbow: MHR70.rightElbow, .lWrist: MHR70.leftWrist, .rWrist: MHR70.rightWrist,
        .lHip: MHR70.leftHip, .rHip: MHR70.rightHip, .lKnee: MHR70.leftKnee, .rKnee: MHR70.rightKnee,
        .lAnkle: MHR70.leftAnkle, .rAnkle: MHR70.rightAnkle, .lHeel: MHR70.leftHeel, .rHeel: MHR70.rightHeel,
        .lToe: MHR70.leftBigToe, .rToe: MHR70.rightBigToe, .lFinger: MHR70.leftMiddleTip, .rFinger: MHR70.rightMiddleTip,
        .lIndexTip: MHR70.leftIndexTip, .rIndexTip: MHR70.rightIndexTip, .lIndexBase: MHR70.leftIndexKnuckle,
        .rIndexBase: MHR70.rightIndexKnuckle, .lPinkyBase: MHR70.leftPinkyKnuckle, .rPinkyBase: MHR70.rightPinkyKnuckle,
    ]

    /// The YOLO / MoveWell 19-joint index for the keypoints a 2D track has (no heels, toes or fingertips; neck is
    /// derived).
    static let mjIndex: [AJ: Int] = [
        .nose: MJ.nose, .lShoulder: MJ.leftShoulder, .rShoulder: MJ.rightShoulder, .lElbow: MJ.leftElbow,
        .rElbow: MJ.rightElbow, .lWrist: MJ.leftWrist, .rWrist: MJ.rightWrist, .lHip: MJ.leftHip, .rHip: MJ.rightHip,
        .lKnee: MJ.leftKnee, .rKnee: MJ.rightKnee, .lAnkle: MJ.leftAnkle, .rAnkle: MJ.rightAnkle,
    ]

    static func series(hmr t: HMRTrack) -> BodySeries {
        var xyz: [[Vec3]] = []
        xyz.reserveCapacity(t.count)
        for i in 0..<t.count {
            var row = [Vec3](repeating: BM.nanVec, count: AJ.count)
            if t.valid[i] {
                for joint in AJ.allCases {
                    guard let k = mhrIndex[joint] else { continue }
                    let p = t.point3D(i, k)
                    row[joint.rawValue] = Vec3(Double(p.x), Double(p.y), Double(p.z))
                }
            }
            xyz.append(row)
        }
        return BodySeries(times: t.times, xyz: xyz, is3D: true, metric: true, source: "instanthmr")
    }

    static func series(pose t: PoseTrack, aspect: Double) -> BodySeries {
        let a = aspect > 0.1 ? aspect : 9.0 / 16.0
        var xyz: [[Vec3]] = []
        xyz.reserveCapacity(t.count)
        for i in 0..<t.count {
            var row = [Vec3](repeating: BM.nanVec, count: AJ.count)
            for (joint, k) in mjIndex where t.conf(i, k) >= confidenceFloor {
                let x = Double(t.x(i, k)), y = Double(t.y(i, k))
                if x.isFinite && y.isFinite { row[joint.rawValue] = Vec3(x * a, y, 0) }
            }
            xyz.append(row)
        }
        return BodySeries(times: t.times, xyz: xyz, is3D: false, metric: false, source: t.header.poseEstimator)
    }

    /// The best series stored for a memory: 3D when there is one with people in it, else 2D.
    static func series(memoryID id: UUID, aspect: Double?) -> BodySeries? {
        if let hmr = HMRTrack.load(memoryID: id), hmr.detectedCount > 0 { return series(hmr: hmr) }
        guard let url = PoseStore.rawURL(for: id), let raw = try? PoseStore.load(url), raw.count > 0 else { return nil }
        return series(pose: raw.sortedByTime(), aspect: aspect ?? raw.header.aspectRatio ?? 9.0 / 16.0)
    }

    /// The video estimates for one test record from its video's tracks (nil without tracks). The hand-movement test
    /// reads the hand points of the hand pass instead, and has no estimate until that pass has run.
    static func estimates(for record: CheckRecord, memoryID id: UUID, aspect: Double?, heightM: Double?) -> VideoEstimates? {
        let segments = record.conditions?.segments ?? []
        if record.kind == .handMoves {
            guard let hands = HandTrack.load(memoryID: id) else { return nil }
            var out = VideoEstimates(engine: "apple-vision-hand-pose")
            out.hands = NeuroMeasures.handMoves(hands.series, segments: segments)
            return out
        }
        guard let s = series(memoryID: id, aspect: aspect) else { return nil }
        let cue = record.conditions?.cueOffset
        var out = VideoEstimates(engine: s.source)
        switch record.kind {
        case .chair5: out.chair = VideoMeasures.chairStands(s, mode: "five", cue: cue)
        case .chair30: out.chair = VideoMeasures.chairStands(s, mode: "thirty", cue: cue)
        case .tug, .tugDual: out.tug = VideoMeasures.tug(s, cue: cue)
        case .walk4m: out.walk = VideoMeasures.walk(s, cue: cue, heightM: heightM)
        case .balance: out.balance = VideoMeasures.balance(s, windows: record.conditions?.windows ?? [])
        case .tremor: out.tremor = VideoMeasures.tremor(s)
        case .armCurl: out.armCurl = VideoMeasures.armCurl(s, cue: cue, side: record.conditions?.side)
        case .step2min: out.step = VideoMeasures.stepInPlace(s, cue: cue)
        case .sitReach: out.sitReach = VideoMeasures.sitReach(s, side: record.conditions?.side)
        case .backScratch: out.backScratch = VideoMeasures.backScratch(s, side: record.conditions?.side)
        case .turn180: out.turn = VideoMeasures.turnInPlace(s, cues: record.conditions?.cueOffsets)
        case .armDrift:
            out.armExam = NeuroMeasures.armExam(s, segments: segments)
            out.neuro = NeuroTracks.extras(s, segments: segments)
        case .footMoves: out.feet = NeuroMeasures.footMoves(s, segments: segments)
        case .heelToeWalk: out.heelToe = NeuroMeasures.heelToeWalk(s, segments: segments)
        case .tandemWalk:
            let w = segments.first { $0.task == "tandem" }
            out.tandem = NeuroMeasures.tandemWalk(s, cue: w?.start ?? cue, end: w.map { $0.start + $0.planned })
        default: return nil
        }
        return out
    }
}
