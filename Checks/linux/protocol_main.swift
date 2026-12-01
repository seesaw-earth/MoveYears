// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// ProtocolKit on Linux without XCTest (Checks/linux/run.sh), and the Gate C pilot:
//   - every compiled protocol in MoveWell/Protocol/Resources loads (its hash recomputed), passes the validator and is
//     in the lockfile with that hash; the data dictionary names the runtime's events;
//   - screenTap in shadow: the touchscreen screen's own tapping logic (TapSession, with TapAttempt) and the protocol
//     runtime get the same events — normal hands, the window's edges, a late timer, a finger held at Stop, a cancel
//     during "Ready…", stale and repeated callbacks, an interruption, and 400 seeded random runs — and must record
//     the same touches; the shadow must change nothing in what the screen saves.
import Foundation

nonisolated(unsafe) var passed = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]!)

@main struct ProtocolHarness {
    static func main() throws {
        let compiled = try compiledProtocols()
        try shadowParity(compiled)
        print("protocol: \(passed) checks passed")
    }

    static func compiledProtocols() throws -> CompiledProtocol {
        let dir = root.appendingPathComponent("MoveWell/Protocol/Resources")
        let lock = try CanonicalJSON.parse(Data(contentsOf: dir.appendingPathComponent("protocols.lock.json")))
        guard case .array(let entries)? = lock["protocols"] else { check(false, "a lockfile"); fatalError() }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".protocol.json") }.sorted()
        check(!files.isEmpty && files.count == entries.count, "every compiled protocol is in the lockfile (\(files.count))")
        var screenTap: CompiledProtocol?
        for f in files {
            let c = try CompiledProtocol.load(Data(contentsOf: dir.appendingPathComponent(f)))
            check(entries.contains { $0["file"] == .string(f) && $0["contentHash"] == .string(c.reference.contentHash) },
                  "\(f): loads, its hash recomputed is the lockfile's, and it passes the validator")
            if c.reference.id == "moveyears.assessment.screenTap" { screenTap = c }
        }
        let dict = try CanonicalJSON.parse(Data(contentsOf: root.appendingPathComponent("ProtocolLibrary/build/data-dictionary.json")))
        if case .object(let events)? = dict["events"] {
            check(Set(events.keys) == ProtocolEventPayload.types, "the data dictionary names exactly the runtime's events")
        } else { check(false, "the data dictionary has events") }
        guard let screenTap else { check(false, "screenTap is compiled"); fatalError() }
        return screenTap
    }

    // MARK: Gate C

    enum Step {
        case start(String)
        case go(Double)
        case down(Double, Double, Double)
        case up(Double)
        case deadline
        case cancel(String?)
        case staleGo(Double)
        case staleDeadline
    }

    static let targets = [TouchTarget(x: 100, y: 120, r: 50), TouchTarget(x: 100, y: 480, r: 50)]

    /// Runs the steps through TapSession as TouchTestView does (with or without the shadow); the trials and the
    /// shadow's divergences.
    static func run(_ steps: [Step], _ compiled: CompiledProtocol?) -> (trials: [String: TapTrial], divergences: [String], shadow: ScreenTapShadow?) {
        var s = TapSession()
        if let compiled {
            s.shadow = ScreenTapShadow(compiled: compiled, sessionID: UUID())
            s.shadow?.eligibility([false, false, false])
            s.shadow?.setUp()
        }
        var current: UUID?
        var previous: UUID?
        for step in steps {
            switch step {
            case .start(let hand):
                previous = current
                current = s.start(hand: hand, targets: targets, width: 200, height: 600, duration: 30)
            case .go(let t): if let id = current { _ = s.go(id, at: t) }
            case .down(let x, let y, let t): s.touchDown(x: x, y: y, at: t)
            case .up(let t): s.touchUp(at: t)
            case .deadline: if let id = current { _ = s.deadline(id) }
            case .cancel(let why): s.cancel(interruption: why)
            case .staleGo(let t): if let id = previous { _ = s.go(id, at: t) }
            case .staleDeadline: if let id = previous { _ = s.deadline(id) }
            }
        }
        let complete = s.finished.count == 2 && s.trials.count == 2
        let divergences = complete ? s.saved(trace: Data("trace".utf8)) : (s.shadow?.divergences ?? [])
        return (s.trials, divergences, s.shadow)
    }

    static func tap(_ t: Double, _ upAfter: Double = 0.08, top: Bool = true) -> [Step] {
        [.down(100, top ? 120 : 480, t), .up(t + upAfter)]
    }

    static func shadowParity(_ compiled: CompiledProtocol) throws {
        func both(_ name: String, _ steps: [Step], expect: [String: Int]? = nil) {
            let withShadow = run(steps, compiled)
            let without = run(steps, nil)
            check(withShadow.divergences.isEmpty, "\(name): the protocol records the same touches as the screen\(withShadow.divergences.isEmpty ? "" : ": " + withShadow.divergences.joined(separator: "; "))")
            check(withShadow.trials.mapValues(\.events) == without.trials.mapValues(\.events), "\(name): the shadow changes nothing the screen saves")
            if let expect { check(withShadow.trials.mapValues(\.events.count) == expect, "\(name): \(expect.sorted { $0.key > $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")) taps") }
            if withShadow.trials.count == 2, let sh = withShadow.shadow {
                check(compiled.definition.workflow.state(sh.state.state)?.terminal == "committed", "\(name): the protocol committed")
            }
        }
        var normal: [Step] = [.start("right"), .go(100)]
        for k in 0..<20 { normal += tap(100.5 + Double(k) * 1.2, top: k % 2 == 0) }
        normal += [.deadline, .start("left"), .go(300)]
        for k in 0..<15 { normal += tap(300.5 + Double(k) * 1.6, top: k % 2 == 0) }
        normal += [.deadline]
        both("normal hands", normal, expect: ["right": 20, "left": 15])

        var edges: [Step] = [.start("right"), .down(100, 120, 99.9), .up(99.95), .go(100)]   // touched before Go
        edges += tap(100)
        edges += tap(129.95, 0.3)                       // lifts after the end
        edges += tap(130)                               // exactly at the end
        edges += tap(130.02)                            // after the end, before the timer
        edges.append(.deadline)
        edges += tap(131)                               // after the timer
        edges += [.start("left"), .go(200)]
        edges += tap(201)
        edges.append(.deadline)
        both("the window's edges, a late timer", edges, expect: ["right": 3, "left": 1])

        var held: [Step] = [.start("right"), .go(10)]
        held += tap(11)
        held += [.down(100, 480, 39.8), .deadline, .up(40.3), .start("left"), .go(60)]
        held += tap(61)
        held += [.down(100, 120, 89.9), .deadline, .up(90.2)]
        both("a finger down at Stop lifts after it", held, expect: ["right": 2, "left": 2])

        var cancelled: [Step] = [.start("right"), .cancel(nil), .start("right"), .staleGo(5), .go(6)]
        cancelled += tap(7)
        cancelled += [.staleDeadline, .down(100, 480, 8), .up(8.1), .deadline, .start("left"), .go(50), .go(51)]
        cancelled += tap(52)
        cancelled += [.deadline, .deadline]
        both("cancelled during Ready…, stale and repeated callbacks", cancelled, expect: ["right": 2, "left": 1])

        var interrupted: [Step] = [.start("right"), .go(1)]
        interrupted += tap(2)
        interrupted += [.cancel("left the app"), .start("right"), .go(10)]
        interrupted += tap(11)
        interrupted += [.deadline, .start("left"), .go(45)]
        interrupted += tap(46)
        interrupted += [.cancel("the drawing area changed"), .start("left"), .go(80)]
        interrupted += tap(81)
        interrupted += tap(82)
        interrupted.append(.deadline)
        both("interruptions start a hand again", interrupted, expect: ["right": 1, "left": 2])

        // Seeded random runs: any order of the operations above (a finger held at Stop is lifted before the next hand).
        var rng = FixtureRandom(seed: 20261126)
        var failures = 0, runs = 0, tapsSeen = 0
        for _ in 0..<400 {
            var steps: [Step] = []
            for hand in ["right", "left"] {
                var t = Double(rng.next() % 1000)
                steps.append(.start(hand))
                if rng.next() % 4 == 0 { steps.append(.cancel(rng.next() % 2 == 0 ? nil : "left the app")); steps.append(.start(hand)); steps.append(.staleGo(t)) }
                if rng.next() % 3 == 0 { steps += tap(t - 0.5) }                      // before Go
                steps.append(.go(t))
                if rng.next() % 5 == 0 { steps.append(.go(t + 0.2)) }                 // repeated Go
                let n = Int(rng.next() % 40)
                for _ in 0..<n {
                    t += 0.05 + Double(rng.next() % 1000) / 1000
                    if t > steps.goTime + 31 { break }
                    steps += tap(t, Double(rng.next() % 300) / 1000)
                }
                let heldAtStop = rng.next() % 3 == 0
                if heldAtStop { steps.append(.down(100, 120, steps.goTime + 29.9)) }
                steps.append(.deadline)
                if rng.next() % 4 == 0 { steps.append(.deadline) }
                if heldAtStop { steps.append(.up(steps.goTime + 30.4)) }
                steps += tap(steps.goTime + 30.5)                                     // after the timer
            }
            let r = run(steps, compiled)
            let w = run(steps, nil)
            runs += 1
            tapsSeen += r.trials.values.map(\.events.count).reduce(0, +)
            if !r.divergences.isEmpty || r.trials.mapValues(\.events) != w.trials.mapValues(\.events) || r.trials.count != 2 { failures += 1 }
        }
        check(failures == 0, "\(runs) seeded random runs (\(tapsSeen) taps counted): the same touches, nothing changed by the shadow")
    }
}

extension Array where Element == ProtocolHarness.Step {
    /// The latest Go in the steps.
    var goTime: Double {
        for s in reversed() { if case .go(let t) = s { return t } }
        return 0
    }
}

struct FixtureRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
