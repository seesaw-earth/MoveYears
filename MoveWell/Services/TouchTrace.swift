// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The touchscreen tests' raw touches, kept beside album.json as "<record id>.touch.json" so the result and the report
// can draw the spiral and the taps as they were made. Removed with the record. Foundation only.

import Foundation

/// One hand's two-target tapping: the circles, the touches and the test's length; the screen it was done on (points).
/// Fields after `height` were added with the attempt model (TapAttempt) and are nil in older traces.
struct TapTrial: Codable, Hashable, Sendable {
    var targets: [TouchTarget]
    var events: [TouchTap]
    var duration: Double
    var width: Double
    var height: Double
    /// The attempt the touches belong to.
    var attemptID: UUID?
    /// What Go's time is ("speechStarted": speech of "Go!" reported as starting) and the clock of Go and touches.
    var goSource: String?
    var clock: String?
    /// Touches down after the window but before the timer (not counted), and still down when the hand was saved (not
    /// counted).
    var lateTouches: Int?
    var heldAtEnd: Int?
}

/// One hand's spiral: the line shown and the finger's trace; the drawing area (points).
struct SpiralTrial: Codable, Hashable, Sendable {
    var template: SpiralTemplate
    var points: [TracePoint]
    var width: Double
    var height: Double
}

struct TouchTrace: Codable, Hashable, Sendable {
    var taps: [String: TapTrial]?
    var spirals: [String: SpiralTrial]?
}

enum TouchTraceStore {
    static func name(_ recordID: UUID) -> String { "\(recordID).touch.json" }

    static func save(_ trace: TouchTrace, for recordID: UUID) throws {
        try LocalFiles.write(trace, to: name(recordID))
    }

    static func load(_ recordID: UUID) -> TouchTrace? {
        guard let data = try? Data(contentsOf: LocalFiles.url(name(recordID))) else { return nil }
        return try? LocalFiles.jsonDecoder().decode(TouchTrace.self, from: data)
    }

    static func remove(_ recordID: UUID) { LocalFiles.remove(name(recordID)) }
}
