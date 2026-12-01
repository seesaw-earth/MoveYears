// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Which parts of the body the camera had in the picture, from the 2D keypoints and their confidence (YOLO's own, kept
// with the 3D track as well). A 3D body model always returns a whole body: with the phone on a table and only the
// upper body in view it still draws legs, and their angles and speeds would be numbers about legs nobody filmed. So
// what is reported about the legs goes by whether the 2D detector saw them, not by the 3D model.
// Foundation only; checked in Checks/linux/check_review_main.swift.

import Foundation

struct BodyCoverage: Codable, Hashable, Sendable {
    /// Frames with the person in them (both shoulders seen).
    var frames: Int
    /// Of those, the share with a hip seen, and with a knee and the ankle below it seen.
    var hips: Double
    var legs: Double

    /// A part counts as in the picture when it was seen in a quarter of the person's frames or more (a leg that
    /// comes into view for one exercise of a session still counts; a knee glimpsed in a few frames does not).
    static let seenShare = 0.25
    /// YOLO's confidence below which a keypoint was not seen (as in the measures).
    static let floor: Float = 0.30

    /// The legs were in the picture. Unknown (no frames) counts as seen: nothing is hidden on a guess.
    var legsSeen: Bool { frames == 0 || legs >= BodyCoverage.seenShare }
    var hipsSeen: Bool { frames == 0 || hips >= BodyCoverage.seenShare }

    static func of(track t: PoseTrack) -> BodyCoverage {
        var frames = 0, hips = 0, legs = 0
        func seen(_ i: Int, _ j: Int) -> Bool { t.conf(i, j) >= floor && t.x(i, j).isFinite }
        for i in 0..<t.count where seen(i, MJ.leftShoulder) && seen(i, MJ.rightShoulder) {
            frames += 1
            if seen(i, MJ.leftHip) || seen(i, MJ.rightHip) { hips += 1 }
            if (seen(i, MJ.leftKnee) && seen(i, MJ.leftAnkle)) || (seen(i, MJ.rightKnee) && seen(i, MJ.rightAnkle)) { legs += 1 }
        }
        let n = Double(max(1, frames))
        return BodyCoverage(frames: frames, hips: Double(hips) / n, legs: Double(legs) / n)
    }
}

extension ReviewDigest {
    /// The digest with what the camera saw, and nothing reported about legs it did not see: their speed, activity,
    /// knee and hip angles, lift, left–right balance and the patterns that need all four limbs.
    func reporting(seen coverage: BodyCoverage?) -> ReviewDigest {
        var d = self
        d.seen = coverage
        guard let coverage, !coverage.legsSeen else { return d }
        let nan = PackedSeries([Float](repeating: .nan, count: count))
        for leg in [MotorChannel.L_leg.rawValue, MotorChannel.R_leg.rawValue] {
            d.speed[leg] = nil
            d.active[leg] = nil
            d.activeFraction[leg] = nil
            d.lift?[leg] = nil
            d.liftP90?[leg] = nil
        }
        for key in ["knee_L", "knee_R"] {
            d.angle[key] = nil
            d.angleRange[key] = nil
        }
        d.legBalanceSeries = nan
        d.legBalance = nil
        // Kept non-nil: `hip != nil` is what says the digest came from a 3D track.
        if d.hip != nil { d.hip = [:] }
        if d.hipRange != nil { d.hipRange = [:] }
        if d.legPhase != nil { d.legPhase = nan; d.legPhaseMean = nil }
        if d.sync != nil { d.sync = nan; d.syncMean = nil }
        return d
    }
}
