// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The unattended mode's screens. On the phone: getting ready (the TV, today's questions, the green or yellow
// tests, what to have ready, the microphone for the start beep), then a small panel while the session runs. On the
// TV (or on the phone when there is no TV): the stage — big instructions, the 3D demonstration, the setup check,
// the count, the result, and big buttons to point at. After a result the session waits for Continue, Repeat or
// Finish, and after an interruption for Resume: on the TV by pointing, on the phone by touch (always offered too).

import SwiftUI
import AVFoundation

// MARK: - Getting ready (phone)

struct UnattendedStartView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var tv = TVDisplay.shared

    @State private var safety: [Int: Bool] = [:]
    @State private var fell: Bool?
    @State private var unsteady: Bool?
    @State private var worried: Bool?
    @State private var walkingAid: Bool?
    @State private var chosen: Set<CheckKind> = []
    @State private var ready: Set<Int> = []
    @State private var curlSide = "right"
    @State private var curlWeight = 2.3
    @State private var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var touchQueue: [CheckKind] = []
    @State private var touchKind: CheckKind?
    @State private var session: UnattendedSession?
    /// The whole session, the touchscreen tests at the table included.
    @State private var sessionID = UUID()
    @State private var help = false

    private var person: Person? { store.album.person }
    private var neuroChosen: Bool { !chosen.intersection(CheckCatalog.neuroTests).isEmpty }
    private var questions: [String] {
        var q = CheckCatalog.safetyQuestions(.tug)
        if neuroChosen { q.append(CheckCatalog.strokeQuestion) }
        return q
    }
    private var answeredAll: Bool {
        (0..<questions.count).allSatisfy { safety[$0] != nil } && fell != nil && unsteady != nil && worried != nil && walkingAid != nil
    }
    private var anyYes: Bool { safety.values.contains(true) }
    private var strokeYes: Bool { neuroChosen && safety[questions.count - 1] == true }
    /// The latest FRAIL result and its date (UnattendedEligibility decides whether it is recent enough).
    private var frail: (points: Int, date: Date)? {
        CheckSummary(store: store).flatMap { s in s.latest(.frail).flatMap { r in s.frail(r).map { ($0.points, r.date) } } }
    }
    private var eligibility: UnattendedEligibility {
        UnattendedEligibility.evaluate(fell: fell, unsteady: unsteady, worried: worried, walkingAid: walkingAid, frail: frail)
    }
    private var tier: UnattendedTier { eligibility.tier }
    private var checklist: [String] { UnattendedPlan.checklist(chosen) }
    private var canStart: Bool { answeredAll && !anyYes && !chosen.isEmpty && ready.count == checklist.count }

    var body: some View {
        Form {
            Section {
                Text(tr("One iPhone on a stand films and times the tests; a TV shows the instructions and big buttons you point at with a raised hand. Nobody needs to stand beside you, so only tests that are safe on your own are offered."))
                    .font(.body)
            }
            Section(tr("The TV")) {
                if tv.connected {
                    Label(tr("A TV is connected."), systemImage: "checkmark.circle.fill").foregroundStyle(Color.uxChecks)
                } else {
                    Text(tr("Connect a TV: Control Center › Screen Mirroring (AirPlay), or a USB-C or Lightning to HDMI adapter (almost no delay). Without a TV, the phone's own screen shows the same, smaller."))
                        .font(.callout)
                }
                CameraSideNote()
            }
            Section(tr("Today")) {
                ForEach(Array(questions.enumerated()), id: \.offset) { i, q in
                    yesNo(q, Binding(get: { safety[i] }, set: { safety[i] = $0 }))
                }
                if anyYes {
                    Text(strokeYes ? tr("Weakness, numbness, a drooping face, trouble speaking or a change in vision that comes on suddenly is an emergency: call your emergency number.")
                                   : tr("Not today: please do the tests on another day, or with someone beside you. If you feel unwell, contact your doctor."))
                        .font(.callout.weight(.semibold)).foregroundStyle(Color.uxAlertText)
                    Button(tr("When to get help")) { help = true }
                }
            }
            Section(tr("Falls")) {
                yesNo(tr("Have you fallen in the past 12 months?"), $fell)
                yesNo(tr("Do you feel unsteady when you stand or walk?"), $unsteady)
                yesNo(tr("Do you worry about falling?"), $worried)
                yesNo(tr("Do you use a walking aid?"), $walkingAid)
                if answeredAll {
                    Text(tier == .green
                         ? tr("You can do the walks on your own too: the 4 m walk and the TUG.")
                         : tr("On your own, only the tests beside the chair and the counter. Please do the walks with someone beside you."))
                        .font(.callout)
                    if eligibility.unknown.contains(.frailBelowThree) {
                        // No FRAIL result from the past 90 days: not known, so not taken as low (no longer as 0 points).
                        Text(tr("The walks on your own also need the FRAIL questions answered in the past 3 months, with fewer than 3 points."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if answeredAll && !anyYes {
                Section(tr("Tests")) {
                    ForEach(UnattendedPlan.offered(person, tier: tier)) { kind in
                        Toggle(isOn: Binding(get: { chosen.contains(kind) }, set: { on in
                            if on { chosen.insert(kind) } else { chosen.remove(kind) }
                        })) {
                            Label(CheckCatalog.info(kind).title, systemImage: CheckCatalog.symbol(kind))
                        }
                    }
                    Text(tr("Not on your own: the dual-task TUG, the turn on the spot, the heel-to-toe walk, walking on the toes and heels (only standing on them, holding the counter) and standing on one foot."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if chosen.contains(.armCurl) {
                    Section(tr("Arm curl")) {
                        Picker(tr("The arm with the weight"), selection: $curlSide) {
                            Text(tr("Right")).tag("right")
                            Text(tr("Left")).tag("left")
                        }
                        Stepper(tr("Weight: %@ kg", L10n.number(curlWeight, digits: 1)), value: $curlWeight, in: 1...8, step: 0.1)
                    }
                }
                Section(tr("Have ready")) {
                    ForEach(Array(checklist.enumerated()), id: \.offset) { i, item in
                        Toggle(item, isOn: Binding(get: { ready.contains(i) }, set: { on in
                            if on { ready.insert(i) } else { ready.remove(i) }
                        }))
                    }
                }
                Section(tr("The start beep")) {
                    Text(tr("Timed tests start with a beep. The TV may play it a little late, so the microphone listens for the moment it is heard. Nothing is recorded: the sound is checked for the beep and dropped at once, and the videos have no sound."))
                        .font(.callout)
                    if micStatus == .notDetermined {
                        Button(tr("Allow the microphone")) {
                            AVCaptureDevice.requestAccess(for: .audio) { _ in
                                Task { @MainActor in micStatus = AVCaptureDevice.authorizationStatus(for: .audio) }
                            }
                        }
                    } else if micStatus != .authorized {
                        Text(tr("Without the microphone, the start is taken from when the beep was played plus the delay iOS reports."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button { begin() } label: {
                    Text(tr("Start the session")).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.uxFilled)
                .disabled(!canStart)
            }
        }
        .navigationTitle(tr("On your own, on the TV"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
        // The TV shows what is coming while the session is set up here (and "A TV is connected" above is true).
        .tvAccessory(.tests)
        .onAppear {
            // A walking aid in the profile answers that question; "none" there may only be the default, so it is asked.
            if let aid = person?.walkingAid, aid != .none { walkingAid = true }
            // Today's answers: only a falls questionnaire answered today fills them in (an older one may be out of date).
            if let q = CheckSummary(store: store)?.latest(.falls, scoredOnly: false), Calendar.current.isDateInToday(q.date),
               let a = q.answers?.falls {
                fell = a.fell; unsteady = a.unsteady; worried = a.worried
            }
        }
        .onChange(of: answeredAll) { _, done in
            if done { chosen = UnattendedPlan.suggested(person, tier: tier) }
        }
        .onChange(of: tier) { _, t in chosen = chosen.intersection(UnattendedPlan.offered(person, tier: t)) }
        .fullScreenCover(item: $touchKind) { kind in
            TouchTestView(kind: kind, sessionID: sessionID) { _ in
                touchKind = nil
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    nextTouchOrSession()
                }
            }
            .environmentObject(store)
        }
        .fullScreenCover(item: $session) { s in
            UnattendedRunView(session: s) { session = nil; dismiss() }
                .environmentObject(store)
        }
        .sheet(isPresented: $help) { GetHelpView() }
    }

    private func yesNo(_ q: String, _ value: Binding<Bool?>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(q).font(.body)
            Picker(q, selection: value) {
                Text(tr("No")).tag(Bool?.some(false))
                Text(tr("Yes")).tag(Bool?.some(true))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func begin() {
        // The touchscreen tests first, with the phone in hand at the table; then the phone goes on its stand.
        touchQueue = UnattendedPlan.order.filter { chosen.contains($0) && [.screenTap, .spiral].contains($0) }
        nextTouchOrSession()
    }

    private func nextTouchOrSession() {
        if !touchQueue.isEmpty {
            touchKind = touchQueue.removeFirst()
            return
        }
        let rest = chosen.subtracting([.screenTap, .spiral])
        guard !rest.isEmpty else { dismiss(); return }
        let s = UnattendedSession(person: person, tier: tier, kinds: rest, store: store, sessionID: sessionID)
        s.curlSide = curlSide
        s.curlWeightKg = curlWeight
        session = s
    }
}

extension UnattendedSession: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

// MARK: - While it runs (phone)

struct UnattendedRunView: View {
    let session: UnattendedSession
    var onClose: () -> Void
    @State private var tv = TVDisplay.shared
    @State private var help = false
    @State private var confirmEnd = false

    var body: some View {
        Group {
            if tv.connected {
                panel
            } else {
                UnattendedStage(session: session)
            }
        }
        .environment(session.remote)
        .tvAccessory(.tests)
        .onAppear { session.start() }
        .onDisappear { session.end() }
        .onChange(of: session.helpNeeded) { _, need in if need { help = true } }
        .onChange(of: session.closeRequested) { _, close in if close { self.close() } }
        .onChange(of: tv.connected) { _, connected in session.tvChanged(connected: connected) }
        .sheet(isPresented: $help) { GetHelpView() }
        .confirmationDialog(tr("End the session?"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(tr("End the session"), role: .destructive) { close() }
        } message: {
            Text(tr("The tests already done are kept."))
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    private func close() {
        session.end()
        onClose()
    }

    private var panel: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "tv").font(.system(size: 60)).foregroundStyle(Color.uxChecks)
            Text(tr("Look at the TV")).font(.largeTitle.weight(.bold))
            if let s = session.step {
                Text(CheckCatalog.info(s.kind).title).font(.title2.weight(.semibold))
            }
            Text(session.headline).font(.title3).multilineTextAlignment(.center)
            Spacer()
            if session.phase == .alert {
                Button { session.allRight() } label: {
                    Text(tr("I'm all right")).font(.title2.weight(.bold)).frame(maxWidth: .infinity, minHeight: 70)
                }
                .buttonStyle(.uxFilled)
            }
            if session.phase == .result {
                // The same choices as on the TV, by touch.
                Button { session.next() } label: {
                    Label(tr("Continue"), systemImage: "arrow.right").font(.title2.weight(.bold)).frame(maxWidth: .infinity, minHeight: 70)
                }
                .buttonStyle(.uxFilled)
                HStack(spacing: 12) {
                    Button { session.again() } label: {
                        Label(tr("Repeat"), systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, minHeight: 56)
                    }
                    Button { session.finishNow() } label: {
                        Label(tr("Finish"), systemImage: "flag.checkered").frame(maxWidth: .infinity, minHeight: 56)
                    }
                }
                .buttonStyle(.bordered)
            }
            if session.phase == .paused {
                Button { session.resume() } label: {
                    Label(tr("Resume"), systemImage: "play.fill").font(.title2.weight(.bold)).frame(maxWidth: .infinity, minHeight: 70)
                }
                .buttonStyle(.uxFilled)
                if session.pausedAtStep {
                    Button { session.skip() } label: {
                        Label(tr("Skip this test"), systemImage: "forward.end").frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if session.phase == .finished {
                Button { close() } label: {
                    Text(tr("Done")).font(.title2.weight(.bold)).frame(maxWidth: .infinity, minHeight: 70)
                }
                .buttonStyle(.uxFilled)
            }
            Button { help = true } label: {
                Label(tr("When to get help"), systemImage: "cross.case").frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.bordered)
            Button(role: .destructive) { confirmEnd = true } label: {
                Text(tr("End the session")).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
        .background(Color.mgPaper)
    }
}

// MARK: - The stage (TV, or the phone without a TV)

struct UnattendedStage: View {
    let session: UnattendedSession
    @Environment(\.displaySurface) private var surface

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                (session.phase == .alert ? Color.uxAlarmFill : Color(white: 0.08)).ignoresSafeArea()
                if wide {
                    HStack(spacing: 40) {
                        main.frame(maxWidth: .infinity, alignment: .leading)
                        side.frame(width: geo.size.width * 0.42)
                    }
                    .padding(48)
                } else {
                    VStack(spacing: 20) {
                        side.frame(height: geo.size.height * 0.36)
                        main
                    }
                    .padding(20)
                }
                PoseCursorLayer(remote: session.remote)
            }
        }
        .environment(session.remote)
        .foregroundStyle(.white)
    }

    // MARK: the words and the buttons

    @ViewBuilder private var main: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let s = session.step, session.phase != .finished {
                Text(CheckCatalog.info(s.kind).title + (s.trial > 1 ? " · " + tr("Trial %lld", s.trial) : ""))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Text(session.headline)
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            if !session.detail.isEmpty {
                Text(session.detail).font(.system(size: 28, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            phaseExtras
            Spacer(minLength: 0)
            buttons
        }
    }

    @ViewBuilder private var phaseExtras: some View {
        switch session.phase {
        case .placing, .waiting, .calibrating:
            // The correction is on the camera's picture, big (UnattendedAdviceBanner), and said aloud.
            EmptyView()
        case .running:
            HStack(spacing: 50) {
                if let left = session.secondsLeft {
                    VStack { Text(verbatim: "\(left)").font(.system(size: 120, weight: .black, design: .rounded)).monospacedDigit()
                             Text(tr("seconds")).font(.system(size: 26)) }
                }
                if let n = session.liveCount {
                    VStack { Text(verbatim: "\(n)").font(.system(size: 120, weight: .black, design: .rounded)).monospacedDigit()
                             Text(tr("counted")).font(.system(size: 26)) }
                }
            }
        case .confirming:
            if session.confirm == .count {
                Text(verbatim: "\(session.liveCount ?? 0)").font(.system(size: 140, weight: .black, design: .rounded)).monospacedDigit()
            }
        case .paused:
            Image(systemName: "pause.circle.fill").font(.system(size: 96)).foregroundStyle(.white.opacity(0.85))
                .accessibilityHidden(true)
        case .finished:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(session.summary.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "checkmark").font(.system(size: 26))
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var buttons: some View {
        switch session.phase {
        case .placing:
            HStack(spacing: 20) {
                PosePad(id: "ready", title: tr("I am ready"), systemImage: "checkmark", style: .primary) { session.stationReady() }
                PosePad(id: "end", title: tr("End"), systemImage: "xmark", style: .danger, hold: 1.5) { session.requestClose() }
            }
        case .demo, .waiting:
            HStack(spacing: 20) {
                PosePad(id: "skip", title: tr("Skip"), systemImage: "forward.end") { session.skip() }
                PosePad(id: "end", title: tr("End"), systemImage: "xmark", style: .danger, hold: 1.5) { session.requestClose() }
            }
        case .confirming:
            if session.confirm == .count {
                HStack(spacing: 20) {
                    PosePad(id: "minus", title: "−1", systemImage: "minus") { session.adjustCount(-1) }
                    PosePad(id: "plus", title: "+1", systemImage: "plus") { session.adjustCount(1) }
                    PosePad(id: "ok", title: tr("OK"), systemImage: "checkmark", style: .primary) { session.confirmCount() }
                }
            } else {
                HStack(spacing: 20) {
                    PosePad(id: "held10", title: tr("Held 10 seconds"), systemImage: "checkmark", style: .primary) { session.answerStance(10) }
                    PosePad(id: "held5", title: tr("Held 3 to 9 seconds"), systemImage: "minus") { session.answerStance(5) }
                    PosePad(id: "held1", title: tr("Less than 3 seconds"), systemImage: "xmark") { session.answerStance(1) }
                }
            }
        case .result:
            // The person moves on: nothing advances by itself.
            HStack(spacing: 20) {
                PosePad(id: "next", title: tr("Continue"), systemImage: "arrow.right", style: .primary) { session.next() }
                PosePad(id: "again", title: tr("Repeat"), systemImage: "arrow.counterclockwise") { session.again() }
                PosePad(id: "finish", title: tr("Finish"), systemImage: "flag.checkered", hold: 1.5) { session.finishNow() }
            }
        case .paused:
            HStack(spacing: 20) {
                PosePad(id: "resume", title: tr("Resume"), systemImage: "play.fill", style: .primary) { session.resume() }
                if session.pausedAtStep {
                    PosePad(id: "skip", title: tr("Skip"), systemImage: "forward.end") { session.skip() }
                }
                PosePad(id: "end", title: tr("End"), systemImage: "xmark", style: .danger, hold: 1.5) { session.requestClose() }
            }
        case .alert:
            PosePad(id: "ok", title: tr("I'm all right"), systemImage: "hand.raised", style: .primary, height: 140) { session.allRight() }
        case .finished:
            PosePad(id: "done", title: tr("Done"), systemImage: "checkmark", style: .primary) { session.requestClose() }
        default:
            EmptyView()
        }
    }

    // MARK: the picture, the demonstration or a point to look at

    @ViewBuilder private var side: some View {
        switch session.phase {
        case .demo:
            if let kind = session.step?.kind, let url = TestGuide.pageURL {
                GuideWebView(url: url, config: GuideConfig(test: kind.rawValue, tab: GuideTab.move.rawValue, lang: TestGuide.language,
                                                           theme: "dark", ts: surface == .tv ? 1.6 : 1.2))
                    .clipShape(RoundedRectangle(cornerRadius: 24))
            }
        case .running where session.step?.kind == .balance:
            // Eyes open, looking at a point (STEADI): a still dot, not a mirror.
            VStack(spacing: 24) {
                Circle().fill(.white).frame(width: 60, height: 60)
                Text(tr("Look at the dot")).font(.system(size: 28))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .running:
            Image(systemName: CheckCatalog.symbol(session.step?.kind ?? .tug))
                .font(.system(size: 180)).foregroundStyle(.white.opacity(0.25))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            if session.showsPicture {
                LivePictureView(camera: session.camera, pose: session.pose, aspect: session.aspect, mirrored: TVDisplay.shared.mirror)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay(alignment: .top) {
                        UnattendedAdviceBanner(report: session.setup.report, large: surface == .tv).padding(16)
                    }
            } else {
                Color.clear
            }
        }
    }
}

/// The camera's picture with the skeleton on it, shown like a mirror.

/// The setup's one correction over the camera's picture, as big as the screen allows: read from where the person
/// stands (and said aloud by the session). "Looks good" when the person is in place.
struct UnattendedAdviceBanner: View {
    let report: SetupReport
    var large = true

    var body: some View {
        if let issue = report.top {
            banner(Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(issue.advice).fixedSize(horizontal: false, vertical: true)
                    Text(issue.title).font(.system(size: large ? 26 : 18, weight: .semibold)).opacity(0.85)
                }
            } icon: {
                Image(systemName: issue.icon).accessibilityHidden(true)
            }, caution: true)
        } else if report.personFound {
            banner(Label(tr("Looks good"), systemImage: "checkmark.circle.fill"), caution: false)
        }
    }

    private func banner<L: View>(_ label: L, caution: Bool) -> some View {
        label
            .font(.system(size: large ? 44 : 28, weight: .heavy, design: .rounded))
            .foregroundStyle(caution ? Color.uxCautionText : Color.uxOnChecksSoft)
            .padding(.horizontal, large ? 24 : 14)
            .padding(.vertical, large ? 18 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(caution ? Color.uxCautionSoft : Color.uxChecksSoft))
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .combine)
    }
}
