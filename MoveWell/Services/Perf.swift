// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Performance signposts for Instruments (os_signpost through OSSignposter): how long the expensive things take —
// opening and writing the album, warming the pose models, each analysis pass and its saving, the hand pass, video
// exports, the exercise page. They are local: nothing is logged to a file or sent anywhere, and only Instruments
// (or `log stream` on a connected Mac) can see them while it records. Names are fixed strings; no identifier, video,
// measurement or personal detail is ever passed.
//
// To measure: Xcode → Product → Profile → "Points of Interest" (or os_signpost) with Time Profiler / Allocations /
// Energy Log; the intervals appear under the subsystem's "Performance" category. VALIDATION.md lists the scenarios.
// Without the os module (the Linux checks), every call is a no-op.
//
// The UX intervals and events (roadmap PR0/PR4) use these fixed names only, so a trace compares like with like:
//   "UX action accepted"     a tap or a hands-free choice the session accepted (event)
//   "UX destination visible" a tab's or a pushed screen's first appearance after an action (event)
//   "UX renderer request"    an exercise figure asked of the shared page … "UX renderer ready" when the page confirms
//                            that figure's first drawn frame (an interval: Perf.begin … end / cancelled / failed)
//   "UX import presented"    the Photos selection handed to the importer (event; no sheet is opened for it)
//   "UX phase projected"     the exercise screen's projection changed (event)
// A signpost alone does not prove a frame reached the screen; VALIDATION.md says how to read them.

import Foundation
#if canImport(os)
import os
#endif

enum Perf {
    #if canImport(os)
    private static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "MoveWell", category: "Performance")

    /// An interval that ends when `body` returns or throws.
    static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        defer { signposter.endInterval(name, state) }
        return try body()
    }

    /// The same for async work (an analysis pass, an export). A name of its own: no overload ambiguity in async code.
    static func timed<T>(_ name: StaticString, _ body: () async throws -> T) async rethrows -> T {
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        defer { signposter.endInterval(name, state) }
        return try await body()
    }

    /// An interval begun here and ended elsewhere (a page load that ends in a delegate callback).
    /// Ended once, by whichever outcome comes first: `end()` (it happened), `cancelled()` (superseded or abandoned) or
    /// `failed()`. The outcome is one fixed word in the interval's end message, so a trace can pair all three.
    struct Interval {
        fileprivate let name: StaticString
        fileprivate let state: OSSignpostIntervalState
        func end() { Perf.signposter.endInterval(name, state) }
        func cancelled() { Perf.signposter.endInterval(name, state, "cancelled") }
        func failed() { Perf.signposter.endInterval(name, state, "failed") }
    }

    static func begin(_ name: StaticString) -> Interval {
        Interval(name: name, state: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    /// A moment (a session starting, a cache released).
    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }
    #else
    static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T { try body() }
    static func timed<T>(_ name: StaticString, _ body: () async throws -> T) async rethrows -> T { try await body() }
    struct Interval { func end() {}; func cancelled() {}; func failed() {} }
    static func begin(_ name: StaticString) -> Interval { Interval() }
    static func event(_ name: StaticString) {}
    #endif
}
