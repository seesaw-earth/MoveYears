// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The 3D figure of a video that did not have the legs in the picture (the phone on a table, the person seated behind
// it). InstantHMR returns a whole body all the same, and the legs it guesses — often standing, and wandering from
// frame to frame — would be drawn as if they had been filmed. Here they are replaced by legs at rest on a chair:
// thighs forward from the hips, shanks down, feet flat, placed once from the person's typical trunk, so they stay
// still while the trunk, head and arms move as filmed.
// For drawing only: nothing is measured from these legs (the review reports nothing about legs that were not seen;
// Motor/BodyCoverage.swift). Foundation only; checked in Checks/linux/check_review_main.swift.

import Foundation

extension HMRTrack {
    /// The legs' joints that are replaced.
    static let seatedJoints = [MHR70.leftKnee, MHR70.rightKnee, MHR70.leftAnkle, MHR70.rightAnkle, MHR70.leftHeel, MHR70.rightHeel,
                               MHR70.leftBigToe, MHR70.rightBigToe, MHR70.leftSmallToe, MHR70.rightSmallToe]

    func seatedForDisplay() -> HMRTrack {
        let frames = (0..<count).filter { valid[$0] }
        guard !frames.isEmpty else { return self }
        func median(_ values: [Float]) -> Float {
            let v = values.filter { $0.isFinite }.sorted()
            return v.isEmpty ? .nan : v[v.count / 2]
        }
        func typical(_ j: Int) -> SIMD3<Float> {
            let p = frames.map { point3D($0, j) }
            return SIMD3(median(p.map(\.x)), median(p.map(\.y)), median(p.map(\.z)))
        }
        func length(_ v: SIMD3<Float>) -> Float { (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot() }
        func unit(_ v: SIMD3<Float>) -> SIMD3<Float>? {
            let n = length(v)
            return n.isFinite && n > 1e-6 ? v / n : nil
        }
        func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
        let lh = typical(MHR70.leftHip), rh = typical(MHR70.rightHip)
        let ls = typical(MHR70.leftShoulder), rs = typical(MHR70.rightShoulder)
        // The trunk's own frame: up along the trunk, the person's left, and forward (left × up, right-handed).
        guard let up = unit((ls + rs) * 0.5 - (lh + rh) * 0.5) else { return self }
        let across = lh - rh
        guard let left = unit(across - up * dot(across, up)) else { return self }
        let forward = cross(left, up)
        func bone(_ a: Int, _ b: Int, fallback: Float) -> Float {
            let m = median(frames.map { length(point3D($0, a) - point3D($0, b)) })
            return m.isFinite && m > 0.15 && m < 0.8 ? m : fallback
        }
        let thigh = (bone(MHR70.leftHip, MHR70.leftKnee, fallback: 0.42) + bone(MHR70.rightHip, MHR70.rightKnee, fallback: 0.42)) / 2
        let shank = (bone(MHR70.leftKnee, MHR70.leftAnkle, fallback: 0.40) + bone(MHR70.rightKnee, MHR70.rightAnkle, fallback: 0.40)) / 2
        var out = self
        func set(_ t: Int, _ j: Int, _ p: SIMD3<Float>) {
            let o = (t * Self.J + j) * 3
            out.j3d[o] = p.x; out.j3d[o + 1] = p.y; out.j3d[o + 2] = p.z
        }
        for (hip, side, knee, ankle, heel, big, small) in [
            (lh, Float(1), MHR70.leftKnee, MHR70.leftAnkle, MHR70.leftHeel, MHR70.leftBigToe, MHR70.leftSmallToe),
            (rh, Float(-1), MHR70.rightKnee, MHR70.rightAnkle, MHR70.rightHeel, MHR70.rightBigToe, MHR70.rightSmallToe)] {
            let k = hip + forward * thigh
            let a = k - up * shank
            let h = a - up * 0.06 - forward * 0.04
            let b = a - up * 0.07 + forward * 0.16
            let s = b + left * (side * 0.05) - forward * 0.03
            for t in frames {
                set(t, knee, k); set(t, ankle, a); set(t, heel, h); set(t, big, b); set(t, small, s)
            }
        }
        return out
    }
}
