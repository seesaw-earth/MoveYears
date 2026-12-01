// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The hand points of the hand-movement test's video (Services/HandPass.swift), stored beside it as "<id>.hands"
// (PoseFiles.hands): a small header, the frame times and, per frame, two hands (the person's left, then right) × 21
// points × (x, y, confidence), 32-bit floats; x × aspect and y in units of the frame height, y down (the analysis's
// 2D convention). Foundation only.

import Foundation

/// The hand points of one video.
struct HandTrack: Sendable {
    static let magic: UInt32 = 0x4D57_4854          // "MWHT"
    static let version: UInt32 = 1
    static let confidenceFloor: Float = 0.3

    var times: [Double]
    /// count × 2 × 21 × 3 (x, y, confidence); NaN, NaN, 0 where a point was not found.
    var values: [Float]
    var count: Int { times.count }

    func data() -> Data {
        var d = Data()
        func put<T>(_ v: T) { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
        put(Self.magic.littleEndian)
        put(Self.version.littleEndian)
        put(UInt32(count).littleEndian)
        for t in times { put(t.bitPattern.littleEndian) }
        for v in values { put(v.bitPattern.littleEndian) }
        return d
    }

    init(times: [Double], values: [Float]) {
        self.times = times
        self.values = values
    }

    init?(data d: Data) {
        let per = 2 * HJ.count * 3
        let parsed: ([Double], [Float])? = d.withUnsafeBytes { raw -> ([Double], [Float])? in
            guard raw.count >= 12 else { return nil }
            func u32(_ o: Int) -> UInt32 { UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)) }
            guard u32(0) == Self.magic, u32(4) == Self.version else { return nil }
            let n = Int(u32(8))
            guard raw.count == 12 + n * 8 + n * per * 4 else { return nil }
            var t: [Double] = []
            t.reserveCapacity(n)
            for k in 0..<n {
                t.append(Double(bitPattern: UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: 12 + k * 8, as: UInt64.self))))
            }
            let base = 12 + n * 8
            var v: [Float] = []
            v.reserveCapacity(n * per)
            for k in 0..<(n * per) { v.append(Float(bitPattern: u32(base + k * 4))) }
            return (t, v)
        }
        guard let parsed else { return nil }
        times = parsed.0
        values = parsed.1
    }

    static func load(memoryID id: UUID) -> HandTrack? {
        guard let d = try? Data(contentsOf: LocalFiles.url(PoseFiles.hands(id))) else { return nil }
        return HandTrack(data: d)
    }

    /// The series the measures read: points below the confidence floor are missing.
    var series: HandSeries {
        let per = 2 * HJ.count * 3
        var pts: [[[Vec2]]] = []
        pts.reserveCapacity(count)
        for i in 0..<count {
            var row: [[Vec2]] = []
            for hand in 0..<2 {
                var h: [Vec2] = []
                for j in 0..<HJ.count {
                    let o = i * per + (hand * HJ.count + j) * 3
                    let x = values[o], y = values[o + 1], c = values[o + 2]
                    h.append(c >= Self.confidenceFloor && x.isFinite && y.isFinite ? Vec2(Double(x), Double(y)) : Vec2(.nan, .nan))
                }
                row.append(h)
            }
            pts.append(row)
        }
        return HandSeries(times: times, pts: pts)
    }
}
