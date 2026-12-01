// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Follow Along's live picture ("Show me", on by default): the front camera beside the demonstration figure, the
// person's skeleton drawn over it, so they see themselves move next to the figure they follow.
//
// What it is not: nothing is recorded, nothing is stored, nothing is measured, compared or scored. The camera's frames
// go to the screen (LiveCameraView) and to the live pose for the skeleton (LivePipeline, on the device), and nowhere
// else; no file, no album entry, no analysis. Filming a session is the separate recorded exercise
// (Features/RecordedExercise), chosen each time.
//
// When: while Follow Along shows its session on this phone's own screen and "Show me" is on — not while the phone is
// the TV's remote (it is in the hand then), not at the summary. Kept apart from the exercise library, which itself
// touches no camera and no pose model (Checks/static-check.py).

import Foundation
import Combine

@MainActor
final class ExerciseMirror: ObservableObject {
    /// The person's choice, remembered (Follow Along's setup and the run screen's camera button).
    static let showKey = "exercise.followAlong.showMe"
    static let showDefault = true

    let camera = CameraController()
    private let live = LivePipeline()
    @Published private(set) var pose: LivePose?
    @Published private(set) var aspect = 9.0 / 16
    @Published private(set) var running = false
    @Published private(set) var denied = false
    /// Nobody seen for a few seconds while running: the screen says how to stand the phone.
    @Published private(set) var nobody = false
    private var lastSeen = 0.0
    private var started = false
    private var links = Set<AnyCancellable>()

    init() {
        camera.live = live
        // The screen faces the person: the front camera, upright, at the usual size; no sound, nothing recorded.
        camera.facing = .front
        camera.landscape = false
        camera.frameRate = 30
        camera.listensForBeep = false
        live.wantsPicture = false
        live.onResult = { [weak self] r in self?.handle(r) }
        camera.$running.sink { [weak self] on in
            MainActor.assumeIsolated {
                self?.running = on
                if on { self?.lastSeen = LivePipeline.hostNow }
            }
        }.store(in: &links)
        camera.$denied.sink { [weak self] d in MainActor.assumeIsolated { self?.denied = d } }.store(in: &links)
    }

    func start() {
        guard !started else { return }
        started = true
        nobody = false
        live.resetSubject()
        camera.start()
    }

    func stop() {
        guard started else { return }
        started = false
        camera.stopSession()
        pose = nil
        nobody = false
    }

    private func handle(_ r: LiveResult) {
        guard started else { return }
        pose = r.pose
        if aspect != r.aspect { aspect = r.aspect }
        if r.pose != nil { lastSeen = r.hostTime }
        let gone = r.hostTime - lastSeen > 4
        if gone != nobody { nobody = gone }
    }
}
