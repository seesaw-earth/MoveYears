// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Opening a part of the app by voice (MoveWell/App/UX/VoiceCommand.swift), checked without iOS: where each command
// lands, when it is refused, and that an accepted request is carried out once, by its own screen, while it is fresh.
// Part of the ux harness (Checks/linux/ux_main.swift).
import Foundation

extension UXHarness {
    @MainActor static func voice() {
        let free = VoiceContext()
        let everything: [VoiceCommand] = [.todayExercise, .exerciseLibrary, .trends, .doctorReport, .getHelp]
            + VoiceTest.allCases.map(VoiceCommand.test) + VoiceGuidedCheck.allCases.map(VoiceCommand.guidedCheck)
        func landing(_ c: VoiceCommand, _ x: VoiceContext) -> VoiceLanding? { try? VoiceRouting.decide(c, x).get() }
        func refusal(_ c: VoiceCommand, _ x: VoiceContext) -> VoiceRefusal? {
            if case .failure(let r) = VoiceRouting.decide(c, x) { return r }
            return nil
        }

        // Where each command lands.
        check(landing(.todayExercise, free) == VoiceLanding(tab: RootTabs.exercise, step: .todayExercise), "today's exercise: the Exercise tab, then today's one thing to start")
        check(landing(.exerciseLibrary, free) == VoiceLanding(tab: RootTabs.exercise, step: .exerciseLibrary), "the library: the Exercise tab, one level down")
        check(VoiceTest.allCases.allSatisfy { landing(.test($0), free) == VoiceLanding(tab: RootTabs.checks, step: .test($0)) }, "each of the five tests: the Checks tab, then that test")
        check(VoiceGuidedCheck.allCases.allSatisfy { landing(.guidedCheck($0), free) == VoiceLanding(tab: RootTabs.checks, step: .guidedCheck($0)) },
              "each of the three guided checks: the Checks tab, then that check")
        check(landing(.trends, free) == VoiceLanding(tab: RootTabs.records, step: .showTrends), "my trends: the Records tab, its trends half")
        check(landing(.doctorReport, free) == VoiceLanding(tab: RootTabs.checks, step: .doctorReport), "the report for the doctor: the Checks tab, then the report")
        check(landing(.getHelp, free) == VoiceLanding(tab: nil, step: .getHelp), "when to get help: over the tab that is showing")
        check(everything.allSatisfy { c in landing(c, free)?.tab.map { RootTabs.all.contains($0) } ?? true }, "every tab named is one of the three")

        // Who opens what: the root, the Exercise tab, the Checks home.
        check(VoiceStep.todayExercise.owner == .exercise && VoiceStep.exerciseLibrary.owner == .exercise, "the Exercise tab opens today's exercise and the library")
        check(VoiceStep.test(.tug).owner == .checks && VoiceStep.guidedCheck(.falls).owner == .checks, "the Checks home opens a test and a guided check")
        check(VoiceStep.showTrends.owner == .root && VoiceStep.doctorReport.owner == .root && VoiceStep.getHelp.owner == .root,
              "the root opens the trends, the report and when to get help")

        // Never over something: every command is refused while a sheet, a cover or an alert is up.
        var busy = free; busy.modalUp = true
        check(everything.allSatisfy { refusal($0, busy) == .busy }, "a test, a session or a sheet is up: every command is refused, also when to get help")
        var welcome = free; welcome.tabsShown = false; welcome.hasProfile = false
        check(everything.allSatisfy { refusal($0, welcome) == .setupFirst }, "before the welcome pages and the first profile are done: refused")
        var broken = free; broken.recoveryRequired = true
        check(everything.allSatisfy { refusal($0, broken) == .recovering }, "the album cannot be opened: refused")
        var all = busy; all.recoveryRequired = true; all.tabsShown = false
        check(refusal(.todayExercise, all) == .recovering, "the reason given is the first that holds: the album, then the setup, then what is up")
        all.recoveryRequired = false
        check(refusal(.todayExercise, all) == .setupFirst, "…the setup before what is up")

        // Without a profile (exercise chosen first): the checks and the records land on their tab, which asks for one.
        var noProfile = free; noProfile.hasProfile = false
        check(landing(.test(.tug), noProfile) == VoiceLanding(tab: RootTabs.checks, step: nil)
              && landing(.guidedCheck(.sppb), noProfile) == VoiceLanding(tab: RootTabs.checks, step: nil)
              && landing(.doctorReport, noProfile) == VoiceLanding(tab: RootTabs.checks, step: nil)
              && landing(.trends, noProfile) == VoiceLanding(tab: RootTabs.records, step: nil),
              "no profile: a test, a guided check, the report and the trends show the tab, and nothing opens over it")
        check(landing(.todayExercise, noProfile)?.step == .todayExercise && landing(.exerciseLibrary, noProfile)?.step == .exerciseLibrary
              && landing(.getHelp, noProfile)?.step == .getHelp, "no profile: exercise and when to get help work as they are")

        // The inbox: one request, taken once, by its own screen.
        var box = VoiceInbox()
        check(box.pending == nil, "nothing waits at first")
        guard case .success(let first) = box.accept(.todayExercise, context: free, now: 100) else { check(false, "accepted"); return }
        check(box.pending == first && first.landing.step == .todayExercise && first.at == 100, "an accepted command waits for its screen")
        check(box.take(first.id, as: .root, now: 100) == nil && box.pending == first, "the root shows the tab and leaves the Exercise tab's step waiting")
        check(box.take(first.id, as: .checks, now: 100) == nil && box.pending == first, "the Checks home does not take what is not its own")
        check(box.take(first.id, as: .exercise, now: 101) == .todayExercise && box.pending == nil, "the Exercise tab takes it")
        check(box.take(first.id, as: .exercise, now: 101) == nil, "once: a redraw does not open it again")

        guard case .success(let help) = box.accept(.getHelp, context: free, now: 200) else { check(false, "accepted"); return }
        check(help.id != first.id, "every request has its own number, so the same command asked twice is seen twice")
        check(box.take(help.id, as: .root, now: 200) == .getHelp && box.pending == nil, "the root takes what it opens itself")

        guard case .success(let tabOnly) = box.accept(.test(.tug), context: noProfile, now: 300) else { check(false, "accepted"); return }
        check(box.take(tabOnly.id, as: .checks, now: 300) == nil && box.pending == tabOnly, "a request without a step is not the Checks home's to end")
        check(box.take(tabOnly.id, as: .root, now: 300) == nil && box.pending == nil, "…the root ends it once the tab is shown: nothing is left to fire later")

        // Not kept for later. Long enough for the app to launch and draw its first screen, short enough that a page
        // never opens when the person has gone on to something else.
        check(VoiceInbox.freshFor >= 10 && VoiceInbox.freshFor <= 30, "a request waits for its screen for seconds, not minutes")
        guard case .success(let late) = box.accept(.test(.balance), context: free, now: 400) else { check(false, "accepted"); return }
        check(box.take(late.id, as: .checks, now: 400 + VoiceInbox.freshFor) == .test(.balance), "taken within its time")
        guard case .success(let stale) = box.accept(.test(.balance), context: free, now: 500) else { check(false, "accepted"); return }
        check(box.take(stale.id, as: .checks, now: 500 + VoiceInbox.freshFor + 0.1) == nil && box.pending == nil,
              "a request nobody took in time is dropped, not opened a minute later")
        guard case .success(let odd) = box.accept(.trends, context: free, now: 600) else { check(false, "accepted"); return }
        check(box.take(odd.id, as: .root, now: 599) == nil && box.pending == nil, "a clock that ran backwards: dropped, never carried out")

        // The last thing asked for is what the person wants; a refused command changes nothing.
        guard case .success(let a) = box.accept(.exerciseLibrary, context: free, now: 700),
              case .success(let b) = box.accept(.trends, context: free, now: 701) else { check(false, "accepted"); return }
        check(box.pending == b && box.take(a.id, as: .exercise, now: 701) == nil && box.pending == b, "a second command replaces the one still waiting; the first is gone")
        check({ if case .failure(.busy) = box.accept(.getHelp, context: busy, now: 702) { return true }; return false }() && box.pending == b,
              "a refused command leaves what is waiting as it was")
        box.drop(a.id)
        check(box.pending == b, "dropping an old request does not touch the new one")
        box.drop(b.id)
        check(box.pending == nil, "something came up between Siri and the screen: the request is dropped")

        // Published for the screens, on a clock of its own.
        let center = VoiceCommands()
        var now: TimeInterval = 10
        center.clock = { now }
        check(center.pending == nil, "the published inbox starts empty")
        guard case .success(let r) = center.accept(.guidedCheck(.muscle), context: free) else { check(false, "accepted"); return }
        check(center.pending == r && center.take(r, as: .root) == nil && center.pending == r, "the root passes a guided check on")
        now = 12
        check(center.take(r, as: .checks) == .guidedCheck(.muscle) && center.pending == nil, "the Checks home opens it")
        guard case .success(let r2) = center.accept(.todayExercise, context: free) else { check(false, "accepted"); return }
        center.drop(r2)
        check(center.pending == nil, "the screen that cannot carry a request out drops it")
        check({ if case .failure(.setupFirst) = center.accept(.todayExercise, context: welcome) { return true }; return false }() && center.pending == nil,
              "a refusal reaches the caller (Siri says it) and nothing waits")
    }
}
