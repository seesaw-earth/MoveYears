// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The UX roadmap's pure parts, checked without iOS (Checks/linux/run.sh): the root's one modal at a time and the
// tips → Photos chain without a timer (App/UX/PresentationCoordinator.swift; regression matrix "Modal coordination"),
// the Exercise workspace that survives tab switches and language redraws (ExerciseWorkspaceState.swift;
// "Navigation"), the exercise screen's projection (ux_stage_checks.swift), and which camera films with which picture
// (Models/CaptureLens.swift); and opening a part of the app by voice (voice_checks.swift).
import Foundation

private var passed = 0
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

private struct LibraryFile: Decodable { let exercises: [Exercise] }

/// The bundled library (motions.json), as the app reads it.
func exercises() -> [Exercise] {
    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
    return try! JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
}

@main struct UXHarness {
    @MainActor static func main() {
        presentation()
        workspace()
        tabs()
        stage()
        lens()
        voice()
        print("ux: \(passed) checks passed")
    }

    // MARK: one root modal, one chained intent, no timer

    static func presentation() {
        var p = PresentationState()
        check(p.idle && p.request(.settings) && p.modal == .settings, "a sheet opens when nothing else is up")
        check(!p.request(.settings) && !p.request(.processing) && p.modal == .settings, "a second tap, or another sheet, is refused — not queued")
        check(!p.requestPhotos() && !p.photos, "Photos does not open over a sheet")
        p.setModal(nil)
        check(p.idle && p.leaving == .settings, "swiped down: the sheet is on its way out")
        p.sheetDismissed()
        check(p.idle && p.leaving == nil && !p.photos, "gone: nothing opens by itself afterwards")

        // First import: the tips, then Photos once the tips' sheet has really gone.
        check(p.request(.importTips), "the recording tips open first")
        p.chainPhotosAfterTips()
        p.setModal(nil)
        check(!p.photos, "Photos waits while the tips' sheet is still closing (no guessed delay)")
        p.sheetDismissed()
        check(p.photos && p.modal == nil && p.chained == nil, "…and opens once it has gone")
        check(!p.request(.processing), "no sheet over Photos")
        p.photosClosed()
        check(p.idle, "Photos closed with a selection: idle — the import runs and the pill shows it, no sheet")
        check(p.request(.processing) && p.modal == .processing, "the processing panel opens when the person taps the pill")
        p.close()
        p.sheetDismissed()
        check(p.idle, "the panel's own Done closes it")

        // Tips closed without choosing: no Photos.
        p.request(.importTips)
        p.close()
        p.sheetDismissed()
        check(p.idle && !p.photos, "tips closed without “Choose videos”: Photos does not open")

        // Photos cancelled: no import, no sheet.
        check(p.requestPhotos() && p.photos, "Photos opens directly once the tips were seen")
        p.photosClosed()
        check(p.idle && p.modal == nil, "Photos cancelled: idle, nothing else opens")

        // The chain belongs to the tips only, and yields to anything opened meanwhile.
        p.request(.settings)
        p.chainPhotosAfterTips()
        check(p.chained == nil, "only the tips can chain Photos")
        p.close(); p.sheetDismissed()
        p.request(.importTips); p.chainPhotosAfterTips(); p.setModal(nil)
        check(p.request(.profile), "a sheet asked for while the tips are still closing is accepted")
        p.sheetDismissed()
        check(!p.photos && p.modal == .profile && p.chained == nil, "…and the tips' chained Photos is dropped, not stacked over it")
        p.sheetDismissed()
        check(p.modal == .profile, "an onDismiss with no sheet leaving changes nothing")
        p.close(); p.close(); p.sheetDismissed()
        check(p.idle, "closing twice is harmless")
    }

    // MARK: the Exercise workspace

    @MainActor static func workspace() {
        let w = ExerciseWorkspaceState()
        check(!w.filtering && w.selection == nil && w.followAlong == nil, "an empty workspace at first")
        w.query = "  "
        check(!w.filtering, "spaces are not a search")
        w.query = "neck"
        w.area = nil
        check(w.filtering, "a search hides the landing promotion (filtering)")
        w.query = ""
        w.position = .seated
        check(w.filtering, "so does a position filter")
        w.position = nil
        let r = w.routines.create(name: "Kept for the workspace check")
        w.selection = r.tag
        w.validate()
        check(w.selection == r.tag, "a selected routine that exists stays selected")
        w.routines.delete(r.id)
        w.validate()
        check(w.selection == nil, "a deleted routine's selection returns to the list (a safe parent)")
        w.selection = "deskbreak_neck_nod"
        w.validate()
        check(w.selection == "deskbreak_neck_nod", "an exercise ID is kept while the library is still opening (not yet checkable)")
        let ex = exercises()[0]
        w.startFollowAlong(.single(ex))
        let first = w.followAlong?.id
        w.startFollowAlong(.single(ex))
        check(first != nil && w.followAlong?.id == first, "one Follow Along cover at a time: a second request is dropped")
        w.followAlong = nil
        // The page shown (2026-11-28): today first; the library and the person's plans and routines one level down.
        check(w.page == .today, "the Exercise tab opens on today")
        w.show(.library)
        w.query = "neck"
        w.position = .seated
        w.show(.today)
        check(w.page == .today && w.query == "neck" && w.position == .seated, "back on today: the library's search and filters are not thrown away")
        w.show(.library)
        check(w.page == .library && w.filtering, "…and are there again when the library is opened")
        w.show(.mine)
        check(w.page == .mine, "the person's plans and routines, one level down")
        w.query = ""; w.position = nil
        w.show(.today)
    }

    // MARK: three tabs, and the tags an earlier version kept

    static func tabs() {
        check(RootTabs.all == ["exercise", "checks", "records"], "three tabs, Exercise first")
        check(RootTabs.all.allSatisfy { RootTabs.current($0) == $0 }, "a tab that exists is itself")
        check(RootTabs.current("recordings") == RootTabs.records && RootTabs.current("progress") == RootTabs.records,
              "Recordings and Progress, kept by an earlier version, open Records (their two halves)")
        check(RootTabs.current("") == RootTabs.exercise && RootTabs.current("anything") == RootTabs.exercise,
              "an unknown tag lands on Exercise, never on an empty screen")
        check(RecordsSection.current("trends") == .trends && RecordsSection.current("videos") == .videos
              && RecordsSection.current("") == .videos && RecordsSection.current("progress") == .videos,
              "Records shows the videos unless the trends were the half last shown")
        check(RecordsSection.allCases.count == 2 && RecordsSection.key == "records.section", "two halves, one stored choice")
    }

    // MARK: the widest picture, and the side that films

    static func lens() {
        typealias F = CameraLensChooser.Format
        typealias C = CameraLensChooser.Camera
        // An iPhone with a wide and an ultra-wide lens at the back and one camera at the front (made-up but typical).
        let wide = C(index: 0, kind: "wide", facing: .back, formats: [
            F(index: 0, width: 1280, height: 720, fieldOfView: 58.0, maxFrameRate: 240),   // a cropped high-speed format
            F(index: 1, width: 1280, height: 720, fieldOfView: 69.4, maxFrameRate: 60),
            F(index: 2, width: 1920, height: 1080, fieldOfView: 70.2, maxFrameRate: 60)])
        let ultra = C(index: 1, kind: "ultraWide", facing: .back, formats: [
            F(index: 0, width: 1280, height: 720, fieldOfView: 106.2, maxFrameRate: 60),
            F(index: 1, width: 4032, height: 3024, fieldOfView: 108.0, maxFrameRate: 30)])
        let front = C(index: 2, kind: "wide", facing: .front, formats: [
            F(index: 0, width: 640, height: 480, fieldOfView: 60.0, maxFrameRate: 30),
            F(index: 1, width: 1280, height: 720, fieldOfView: 64.9, maxFrameRate: 60)])
        let phone = [wide, ultra, front]
        check(CameraLensChooser.choose(phone, facing: .back) == .init(camera: 1, format: 0, fieldOfView: 106.2),
              "the back: the ultra-wide lens, at the size the app records (not its larger photo format)")
        check(CameraLensChooser.choose(phone, facing: .front) == .init(camera: 2, format: 1, fieldOfView: 64.9), "the front: its widest 1280 × 720 format")
        let slowUltra = C(index: 1, kind: "ultraWide", facing: .back, formats: [F(index: 0, width: 1280, height: 720, fieldOfView: 106.2, maxFrameRate: 30)])
        check(CameraLensChooser.choose([wide, slowUltra], facing: .back, fps: 60) == .init(camera: 0, format: 1, fieldOfView: 69.4),
              "60 frames a second asked: the widest format that reaches it, not a wider one that cannot")
        check(CameraLensChooser.choose([wide, slowUltra], facing: .back, fps: 30)?.camera == 1, "…and at 30 the ultra-wide again")
        check(CameraLensChooser.choose([C(index: 0, kind: "wide", facing: .back, formats: [F(index: 0, width: 1280, height: 720, fieldOfView: 60, maxFrameRate: 30)])],
                                       facing: .back, fps: 60) == .init(camera: 0, format: 0, fieldOfView: 60),
              "no format reaches 60: the widest at 30 (the camera then records at 30, as before)")
        let nearlySame = C(index: 1, kind: "ultraWide", facing: .back, formats: [F(index: 0, width: 1280, height: 720, fieldOfView: 69.7, maxFrameRate: 60)])
        check(CameraLensChooser.choose([wide, nearlySame], facing: .back)?.camera == 0, "the same field of view: the wide lens is kept (it focuses, it is sharper)")
        let no720 = C(index: 0, kind: "wide", facing: .back, formats: [F(index: 0, width: 1920, height: 1080, fieldOfView: 70, maxFrameRate: 60)])
        check(CameraLensChooser.choose([no720], facing: .back) == .init(camera: 0, format: nil, fieldOfView: nil),
              "no 1280 × 720 format: the wide lens with the session preset, as before")
        check(CameraLensChooser.choose([wide, ultra], facing: .front) == nil, "no front camera: nothing (the controller then films with the back)")
        check(CameraLensChooser.facing(selfFilming: true, tvConnected: false) == .front, "filming yourself, no TV: the front camera, the screen towards you")
        check(CameraLensChooser.facing(selfFilming: true, tvConnected: true) == .back, "filming yourself with a TV: the back camera, the TV shows the words")
        check(CameraLensChooser.facing(selfFilming: false, tvConnected: false) == .back, "a helper at the phone: the back camera, the helper sees the screen")
        var segment = RecordingSegmentRecord(id: UUID(), fileName: "a.mov")
        let old = try! JSONDecoder().decode(RecordingSegmentRecord.self, from: JSONEncoder().encode(segment))
        check(old.lens == nil && old == segment, "a record without a lens still reads (records written before it was kept)")
        segment.lens = CaptureLens(facing: .front, kind: "wide", fieldOfView: 64.9, width: 1280, height: 720)
        check(try! JSONDecoder().decode(RecordingSegmentRecord.self, from: JSONEncoder().encode(segment)) == segment, "the lens is kept with the segment")
    }

}
