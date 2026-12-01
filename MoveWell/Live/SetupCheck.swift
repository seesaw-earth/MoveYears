// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The setup check of the unattended mode and the recorded exercise, shown a few times a second while the person gets
// into place: the phone's tilt from the motion sensors (DeviceTilt), and the advisor (SetupAdvisor.swift: the phone,
// the light, where the person is) held steady — problems show after they have lasted a second and go away a second
// after they are fixed (SetupMonitor). Adapted from Bopstep 2.7 (Features/Setup/SetupMonitor.swift).

import Foundation
import CoreMotion
import QuartzCore

/// How the phone is standing, from the motion sensors (no permission needed).
final class DeviceTilt: @unchecked Sendable {
    static let shared = DeviceTilt()

    typealias Reading = DeviceTiltReading

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "movewell.tilt"
        return q
    }()
    private let lock = NSLock()
    private var users = 0
    private var latest: Reading?

    var reading: Reading? { lock.lock(); defer { lock.unlock() }; return latest }

    func retain() {
        lock.lock()
        users += 1
        let first = users == 1
        lock.unlock()
        guard first, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            let inPlane = atan2(g.x, -g.y) * 180 / .pi
            let quarter = (inPlane / 90).rounded()
            let roll = inPlane - quarter * 90
            let lean = asin(max(-1, min(1, -g.z))) * 180 / .pi
            let sideways = Int(quarter) % 2 != 0
            self.lock.lock()
            if let old = self.latest {
                self.latest = Reading(roll: old.roll * 0.7 + roll * 0.3, lean: old.lean * 0.7 + lean * 0.3, sideways: sideways)
            } else {
                self.latest = Reading(roll: roll, lean: lean, sideways: sideways)
            }
            self.lock.unlock()
        }
    }

    func release() {
        lock.lock()
        users = max(0, users - 1)
        let last = users == 0
        if last { latest = nil }
        lock.unlock()
        if last { manager.stopDeviceMotionUpdates() }
    }
}


/// Keeps the advice steady: a problem shows after a second, and goes a second after it is fixed.
@MainActor
@Observable
final class SetupMonitor {
    private(set) var report = SetupReport()
    @ObservationIgnored private var lastCheck: CFTimeInterval = 0
    @ObservationIgnored private var firstSeen: [SetupIssue.Kind: CFTimeInterval] = [:]
    @ObservationIgnored private var lastSeen: [SetupIssue.Kind: CFTimeInterval] = [:]
    @ObservationIgnored private var latestIssue: [SetupIssue.Kind: SetupIssue] = [:]
    @ObservationIgnored private var shown: Set<SetupIssue.Kind> = []
    @ObservationIgnored private var tiltOn = false
    @ObservationIgnored private var light: LiveLight?

    func update(_ result: LiveResult, fieldOfView: Double?, need: SetupNeed, heightM: Double, facing: CameraFacing = .back, now: CFTimeInterval) {
        if !tiltOn {
            DeviceTilt.shared.retain()
            tiltOn = true
        }
        if let l = result.light { light = l }
        guard now - lastCheck >= 0.25 else { return }
        lastCheck = now
        // The light inside and outside the person's box (for "light behind you"), measured here on the camera's grid.
        let box = result.pose?.boundingBox(padding: 0.08)
        let split = box.flatMap { light?.brightness(inside: $0) }
        let lit = light.map { SetupLight(mean: $0.mean, blownOut: $0.blownOut, inside: split?.inside, outside: split?.outside) }
        var next = SetupAdvisor.evaluate(.init(points: result.pose?.frame(aspect: result.aspect), aspect: result.aspect, light: lit,
                                              fieldOfView: fieldOfView, tilt: DeviceTilt.shared.reading, need: need,
                                              heightM: heightM, facing: facing))
        for issue in next.issues {
            if firstSeen[issue.kind] == nil { firstSeen[issue.kind] = now }
            lastSeen[issue.kind] = now
            latestIssue[issue.kind] = issue
        }
        let present = Set(next.issues.map(\.kind))
        for kind in Array(firstSeen.keys) where !present.contains(kind) { firstSeen[kind] = nil }
        var visible: [SetupIssue] = []
        for kind in SetupIssue.Kind.allCases {
            guard let issue = latestIssue[kind] else { continue }
            if present.contains(kind), let since = firstSeen[kind], now - since >= 1.0 {
                visible.append(issue)
            } else if shown.contains(kind), let seen = lastSeen[kind], now - seen < 1.2 {
                visible.append(issue)
            }
        }
        shown = Set(visible.map(\.kind))
        next.issues = SetupAdvisor.sorted(visible)
        if next != report { report = next }
    }

    func stop() {
        if tiltOn {
            DeviceTilt.shared.release()
            tiltOn = false
        }
    }
}
