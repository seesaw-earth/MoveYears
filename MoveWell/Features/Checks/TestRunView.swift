// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// One standard test, start to finish:
//   safety questions → who is helping → setup (equipment, where the phone goes) → camera, spoken instructions,
//   "Ready… Go" → the helper's big timer / the 30 s count / ten-second holds → the result, checked and saved.
//
// The value saved as the result is measured the standard way (STEADI, SPPB, WS/T 887): the helper's tap, the
// person's count, a confirmed hold. The video is recorded alongside (no sound) for the doctor and for the
// experimental video estimate, which is added after the analysis. Without a camera the test still runs.
// Alone, the person cannot tap a timer: TUG, five chair stands and the walk then have only the video estimate.
// Harder versions follow easier ones (MoveWell's conservative rules): the dual-task TUG only after an ordinary TUG
// today in 15 s or less without a walking aid; standing on one foot only after heel-to-toe was held, and not
// alone; the heel-to-toe walk only after the heel-to-toe stance was held, walking on the toes and heels only after
// the half-step stance was held (the latest standing balance test). The dual-task TUG, the turn on the spot and the
// neurological walking tests are done only with someone standing by.
// The neurological tests run as parts the app times while recording (arms out, then finger-to-nose with each arm;
// each hand movement with each hand; each foot movement with each foot; the walks on the toes and on the heels):
// each part's window goes into the record, so the analysis looks at the right seconds. A new one-sided weakness,
// numbness, trouble speaking or change in vision stops them before they start: that is a reason to get help, not to
// test.

import SwiftUI
import AVFoundation
import UIKit

struct TestRunView: View {
    let kind: CheckKind
    /// "Walk 1 of 2" in a flow; nil on its own.
    var trialNote: String?
    var trial = 1
    /// The sitting this trial belongs to (a guided check, a test and its "Do it again" trials).
    var sessionID: UUID? = nil
    /// The saved record, or nil when cancelled or stopped for safety.
    var onFinish: (CheckRecord?) -> Void

    @EnvironmentObject private var store: LocalStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = CameraController()
    @StateObject private var voice = VoiceGuide()

    enum Phase { case safety, setup, camera, running, entry, saving, stopped, notYet }
    @State private var phase: Phase = .safety
    @State private var tester: Tester = .family
    @State private var conditions = TestConditions()
    @State private var safetyAnswers: [Int: Bool] = [:]
    @State private var withoutCamera = false

    // Timing
    @State private var recordStart: Date?
    @State private var cue: Date?
    @State private var stop: Date?
    @State private var seconds: Double?
    @State private var count = 0
    @State private var unable = false
    /// The app left the screen during the test (CheckRecord.interrupted).
    @State private var interrupted = false
    @State private var observations: Set<GaitObservation> = []
    @State private var note = ""
    @State private var videoURL: URL?
    @State private var steadiness: CaptureSteadiness?
    @State private var finishing = false
    @State private var countdownTask: Task<Void, Never>?
    /// Cancelled while recording: the file is deleted when the camera hands it over, then the screen closes
    /// (a file left behind would be recovered into Recordings at the next launch).
    @State private var discardOnFinish = false

    // Balance
    @State private var stanceIndex = 0
    @State private var stanceStart: Date?
    @State private var holds: [StanceHold] = []
    @State private var windows: [BalanceWindow] = []
    @State private var waitingForPosition = false
    @State private var selfReports: [String: Double] = [:]

    // Sit-and-reach, back scratch: the two trials measured with the ruler (cm)
    @State private var reach: [Double] = [0, 0]
    @State private var oneTrialOnly = false

    // Turn on the spot: right, then back to the left; the helper taps when each turn is done and counts the steps.
    @State private var turnIndex = 0
    @State private var turnCue: Date?
    @State private var turnSeconds: [Double?] = [nil, nil]
    @State private var turnSteps: [Int] = [0, 0]

    // Dual-task TUG: different animals named, if the helper counted them
    @State private var animals = 0
    @State private var animalsCounted = false

    // Neurological tests: the part running, when it began, the windows recorded so far; the helper's counts.
    @State private var partIndex = 0
    @State private var partStart: Date?
    @State private var segments: [TaskWindow] = []
    /// What was said and when, by the video's time (the recording itself has no sound): the labels of its time.
    @State private var cues: [CheckCue] = []
    @State private var tandemSteps = 10
    @State private var toeSteps = 10
    @State private var heelSteps = 10
    @State private var toeDropped: String?
    @State private var heelDropped: String?
    @State private var heldOn = false
    @State private var help = false

    /// The 3D guide, opened from the setup step (on its movement or on where the phone goes).
    @State private var guide: GuideTab?

    private var info: CheckInfo { CheckCatalog.info(kind) }
    private var alone: Bool { tester == .selfAlone }
    /// Tests whose only result is the video (nothing to time or count).
    private var videoOnly: Bool { [.tremor, .armDrift, .handMoves, .footMoves].contains(kind) }
    private var parts: [NeuroPart] { NeuroPart.script(kind) }
    private var currentPart: NeuroPart? { partIndex < parts.count ? parts[partIndex] : nil }
    private var helperTimed: Bool { !alone && [.tug, .tugDual, .chair5, .walk4m].contains(kind) }
    /// Tests that run for a fixed time between the app's Go and Stop (seconds).
    private var fixedDuration: Double? {
        switch kind {
        case .chair30, .armCurl: return 30
        case .step2min: return 120
        default: return nil
        }
    }

    var body: some View {
        Group {
            switch phase {
            case .safety: safetyView
            case .setup: setupView
            case .camera, .running: cameraView
            case .entry, .saving: entryView
            case .stopped: stoppedView
            case .notYet: notYetView
            }
        }
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Cancel")) { cancel() }
                    .disabled(phase == .saving)
            }
        }
        .interactiveDismissDisabled(phase == .running || phase == .saving)
        .sheet(item: $guide) { tab in
            NavigationStack { TestGuideView(kind: kind, tab: tab, showsDone: true) }
        }
        .sheet(isPresented: $help) { GetHelpView().environmentObject(store) }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            conditions.walkingAid = store.album.person?.walkingAid ?? .none
            conditions.trial = trial
            conditions.sessionID = sessionID
            conditions.chairHasArms = kind == .tug || kind == .tugDual
            if kind == .armCurl {
                conditions.side = "right"
                conditions.weightKg = store.album.person?.sex == .male ? 3.6 : 2.3
            }
            if kind == .sitReach || kind == .backScratch { conditions.side = "right" }
            if kind == .tugDual { conditions.walkingAid = .none }
            if kind == .chair5 || kind == .chair30 { conditions.bodyMassKg = store.album.person?.weightKg }
            if kind == .tandemWalk { conditions.armsCrossed = true }
            if kind.needsHelper { tester = .family }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            countdownTask?.cancel()
            voice.stop()
            camera.stopSession()
            store.setCaptureActive(false)
        }
        .onChange(of: camera.recording) { _, recording in
            if recording && phase == .running && recordStart == nil {
                recordStart = Date()
                beginCues()
            } else if !recording && phase == .running && finishing && !discardOnFinish {
                finishRun()                      // also when the camera ended with an error (no file)
            }
        }
        .onChange(of: camera.completedURL) { _, url in
            guard let url else { return }
            if discardOnFinish {
                discardOnFinish = false
                try? FileManager.default.removeItem(at: url)
                onFinish(nil)
                return
            }
            videoURL = url
            steadiness = camera.lastSteadiness
            if phase == .running { finishRun() }
        }
        .onChange(of: scenePhase) { _, p in
            // Leaving the app during the test interrupts it: kept, but not finished, not timed and not "not able".
            if p != .active && phase == .running { stopNow(reason: "interrupted") }
        }
        .sensoryFeedback(.start, trigger: cue)
        .sensoryFeedback(.stop, trigger: stop)
    }

    // MARK: safety

    private var safetyQuestions: [String] { CheckCatalog.safetyQuestions(kind) }
    /// A yes to the question about sudden one-sided symptoms (the neurological tests ask it).
    private var strokeAnswer: Bool {
        guard let i = safetyQuestions.firstIndex(of: CheckCatalog.strokeQuestion) else { return false }
        return safetyAnswers[i] == true
    }

    /// The ordinary TUG today that the dual-task TUG follows (nil: not yet, or it did not qualify).
    private var singleTaskTUG: CheckRecord? { CheckSummary(store: store)?.singleTaskTUG() }

    private var safetyView: some View {
        Form {
            Section {
                Text(info.shows).font(.body)
                if let trialNote { Text(trialNote).font(.headline).foregroundStyle(Color.uxChecks) }
            }
            Section(tr("Before you start")) {
                ForEach(Array(safetyQuestions.enumerated()), id: \.offset) { i, q in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(q).font(.body)
                        Picker(q, selection: Binding(get: { safetyAnswers[i] }, set: { safetyAnswers[i] = $0 })) {
                            Text(tr("No")).tag(Bool?.some(false))
                            Text(tr("Yes")).tag(Bool?.some(true))
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    .padding(.vertical, 4)
                }
            }
            if kind.isTest && !videoOnly {
                Section {
                    Picker(tr("Who is helping?"), selection: $tester) {
                        ForEach(Tester.allCases.filter { !kind.needsHelper || $0 != .selfAlone }) { Text(CheckCatalog.testerTitle($0)).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text(tr("Who is helping?"))
                } footer: {
                    Text(kind.needsHelper ? tr("This test is done only with someone standing by.")
                         : alone && info.helperRecommended
                         ? tr("Guidelines ask for someone to stand by during this test. On your own, keep a sturdy support within reach; the result will be the video’s experimental estimate only, which is not compared with the guidelines.")
                         : tr("The helper stands by for safety and does the timing."))
                }
            }
            Section {
                Button {
                    if safetyAnswers.values.contains(true) {
                        phase = .stopped
                    } else if kind == .tugDual, singleTaskTUG == nil {
                        phase = .notYet
                    } else if CheckCatalog.gate(kind) != nil, !CheckCatalog.gateOpen(kind, store.checks(of: .balance)) {
                        phase = .notYet
                    } else {
                        conditions.tester = tester
                        if kind == .tugDual, let prior = singleTaskTUG {
                            conditions.singleTaskSeconds = prior.timed?.seconds
                            conditions.singleTaskRecordID = prior.id          // the identified prerequisite
                        }
                        phase = .setup
                    }
                } label: {
                    Text(tr("Continue")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(safetyAnswers.count < safetyQuestions.count)
            }
        }
    }

    private var stoppedView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "hand.raised.fill").font(.system(size: 44)).foregroundStyle(Color.uxChecks)
                Text(tr("Please don’t do this test today")).font(.mgTitle).foregroundStyle(Color.mgInk)
                Text(tr("One of your answers means the test could be unsafe or would not give a fair result. You can still answer the questionnaires."))
                    .font(.body)
                if strokeAnswer {
                    Text(tr("Weakness or numbness on one side, a drooping face, trouble speaking or a change in vision that comes on suddenly can be signs of a stroke. If it started in the last hours or is getting worse, call your emergency number now. If it came on in the last few days, contact a doctor today."))
                        .font(.body.weight(.semibold))
                    Button { help = true } label: {
                        Label(tr("When to get help"), systemImage: "cross.case").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.uxChecks)
                }
                if safetyAnswers[0] == true {
                    Text(tr("Chest pain, sudden shortness of breath or new dizziness can be serious. If it is severe or does not go away, call your emergency number now."))
                        .font(.body.weight(.semibold))
                }
                Text(tr("Talk to your doctor or physiotherapist about when to try again, or do the test with them."))
                    .font(.body).foregroundStyle(.secondary)
                Button { onFinish(nil) } label: {
                    Text(tr("Close")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.uxFilled)
            }
            .padding()
        }
        .background(Color.mgPaper)
    }

    private var notYetView: some View {
        let gate = CheckCatalog.gate(kind)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: CheckCatalog.symbol(gate == nil ? .tug : .balance)).font(.system(size: 44)).foregroundStyle(Color.uxChecks)
                if let gate {
                    Text(gate.title).font(.mgTitle).foregroundStyle(Color.mgInk)
                    Text(gate.body).font(.body)
                } else {
                    Text(tr("First, the ordinary TUG")).font(.mgTitle).foregroundStyle(Color.mgInk)
                    Text(tr("The version with naming animals is harder: walking and thinking at once. It comes only after an ordinary Timed Up and Go done today, timed by your helper, that took 15 seconds or less without a walking aid."))
                        .font(.body)
                    Text(tr("If today’s TUG took longer or needed a walking aid, leave this one out: the ordinary TUG is the result that counts."))
                        .font(.body).foregroundStyle(.secondary)
                }
                Button { onFinish(nil) } label: {
                    Text(tr("Close")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.uxFilled)
            }
            .padding()
        }
        .background(Color.mgPaper)
    }

    // MARK: setup

    private var setupView: some View {
        Form {
            if TestGuide.has(kind) {
                Section {
                    Button { guide = .move } label: {
                        Label(tr("See how it is done"), systemImage: "play.rectangle.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .tint(Color.uxChecks)
                }
            }
            if !info.equipment.isEmpty {
                Section(tr("You need")) {
                    ForEach(info.equipment, id: \.self) { Label($0, systemImage: "checkmark.circle").font(.body) }
                }
            }
            Section(tr("Where the phone goes")) {
                Text(info.camera).font(.body)
                Text(kind.filmedInLandscape
                     ? tr("Turn the phone on its side (landscape) and lean it on a shelf, a pile of books or a stand. Do not hold it.")
                     : tr("Lean the phone in portrait on a shelf, a pile of books or a stand. Do not hold it."))
                    .font(.subheadline).foregroundStyle(.secondary)
                if TestGuide.has(kind) {
                    Button { guide = .setup } label: {
                        Label(tr("Show where the phone goes"), systemImage: "camera.viewfinder")
                    }
                    .tint(Color.uxChecks)
                }
            }
            if !alone {
                Section(tr("The helper")) { Text(info.helper).font(.body) }
            }
            Section(tr("How it is timed")) { Text(info.timing).font(.body) }
            if [.tug, .walk4m].contains(kind) {
                Section {
                    Picker(tr("Walking aid used"), selection: $conditions.walkingAid) {
                        ForEach(WalkingAid.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            if kind == .armCurl {
                Section {
                    Picker(tr("Arm with the weight"), selection: Binding(get: { conditions.side ?? "right" }, set: { conditions.side = $0 })) {
                        Text(tr("Right arm")).tag("right")
                        Text(tr("Left arm")).tag("left")
                    }
                    Picker(tr("Weight"), selection: Binding(get: { conditions.weightKg ?? 2.3 }, set: { conditions.weightKg = $0 })) {
                        Text(tr("2.3 kg (5 lb)")).tag(2.3)
                        Text(tr("3.6 kg (8 lb)")).tag(3.6)
                    }
                } footer: {
                    Text(tr("Usually the stronger arm. The Senior Fitness Test uses 2.3 kg for women and 3.6 kg for men; its averages assume these weights."))
                }
            }
            if [.chair5, .chair30, .tug, .tugDual].contains(kind) {
                Section {
                    Toggle(tr("The chair has armrests"), isOn: Binding(get: { conditions.chairHasArms ?? false },
                                                                      set: { conditions.chairHasArms = $0 }))
                } footer: {
                    Text(kind == .tug || kind == .tugDual ? tr("The TUG uses a chair with armrests.") : tr("Chair-stand tests use a chair without armrests, against a wall."))
                }
            }
            if [.chair5, .chair30].contains(kind) {
                Section {
                    Toggle(tr("The seat height was measured"), isOn: Binding(get: { conditions.chairHeightCm != nil },
                                                                            set: { conditions.chairHeightCm = $0 ? (conditions.chairHeightCm ?? 43) : nil }))
                    if conditions.chairHeightCm != nil {
                        Stepper(value: Binding(get: { conditions.chairHeightCm ?? 43 }, set: { conditions.chairHeightCm = $0 }), in: 35...60, step: 1) {
                            LabeledContent(tr("Seat height"), value: tr("%@ cm", L10n.number(conditions.chairHeightCm ?? 43, digits: 0)))
                        }
                    }
                    if conditions.bodyMassKg != nil {
                        Stepper(value: Binding(get: { conditions.bodyMassKg ?? 70 }, set: { conditions.bodyMassKg = $0 }), in: 25...250, step: 0.5) {
                            LabeledContent(tr("Body weight today"), value: tr("%@ kg", L10n.number(conditions.bodyMassKg ?? 70, digits: 1)))
                        }
                    }
                } header: {
                    Text(tr("For muscle power (optional)"))
                } footer: {
                    Text(conditions.bodyMassKg == nil
                         ? tr("Measure from the floor to the top of the seat, in the middle. With the height and weight in the profile, the result also gives the legs’ muscle power.")
                         : tr("Measure from the floor to the top of the seat, in the middle. With it, the result also gives the legs’ muscle power."))
                }
            }
            if kind == .backScratch {
                Section {
                    Picker(tr("Hand over the shoulder"), selection: Binding(get: { conditions.side ?? "right" }, set: { conditions.side = $0 })) {
                        Text(tr("Right hand")).tag("right")
                        Text(tr("Left hand")).tag("left")
                    }
                } footer: {
                    Text(tr("The Senior Fitness Test uses the side that reaches further in the practice tries; it can be changed when the result is entered."))
                }
            }
            if kind == .tandemWalk {
                Section {
                    Toggle(tr("Arms crossed over the chest"), isOn: Binding(get: { conditions.armsCrossed ?? true }, set: { conditions.armsCrossed = $0 }))
                } footer: {
                    Text(tr("The standard tests cross the arms. If that does not feel safe, keep them by the sides; the report says which."))
                }
            }
            if kind.isNeuro {
                Section {
                    Text(tr("Recorded for the doctor and never scored. MoveYears measures the movement; it does not say what causes a difference."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if kind == .balance && alone {
                Section {
                    Text(tr("On your own, the test ends after the heel-to-toe position: standing on one foot needs someone standing by.")).font(.body)
                }
            }
            Section {
                Button {
                    phase = .camera
                    store.setCaptureActive(true)
                    camera.landscape = kind.filmedInLandscape
                    camera.frameRate = kind == .handMoves ? 60 : 30
                    camera.start()
                } label: {
                    Text(tr("Open the camera")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                if ![.armDrift, .handMoves, .footMoves].contains(kind) {
                    Button(tr("Do the test without video")) {
                        withoutCamera = true
                        phase = .running
                        beginCues()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            } footer: {
                Text(tr("The video stays on this iPhone. It lets your doctor see the test and gives MoveYears’s experimental estimate."))
            }
        }
    }

    // MARK: camera and running

    private var cameraView: some View {
        VStack(spacing: 12) {
            if !withoutCamera {
                ZStack {
                    CameraPreview(session: camera.session)
                    if phase == .running, cue != nil { bigClock }
                }
                .overlay(alignment: .bottom) {
                    if camera.running && !camera.denied && phase == .camera {
                        FramingChecklist(checks: camera.checks).padding(8)
                    }
                }
                .aspectRatio(9 / 16, contentMode: .fit)
                .frame(maxHeight: phase == .running ? 300 : 420)
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityLabel(tr("Camera preview"))
                if phase == .camera {
                    Text(camera.guidance).font(.body.weight(camera.ready ? .semibold : .regular))
                        .foregroundStyle(camera.ready ? Color.uxChecks : Color.primary)
                        .multilineTextAlignment(.center)
                }
                if camera.denied {
                    Button(tr("Open Camera Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } else if phase == .running {
                bigClock.frame(maxWidth: .infinity, minHeight: 160).background(RoundedRectangle(cornerRadius: 20).fill(Color.mgCard))
            }
            Spacer(minLength: 0)
            controls
        }
        .padding()
        .background(Color.mgPaper)
    }

    private var bigClock: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let t = kind == .turn180
                ? (turnCue.map { ctx.date.timeIntervalSince($0) } ?? (turnIndex > 0 ? turnSeconds[turnIndex - 1] ?? 0 : 0))
                : !parts.isEmpty ? (partStart.map { ctx.date.timeIntervalSince($0) } ?? 0)
                : (cue.map { (stop ?? ctx.date).timeIntervalSince($0) } ?? 0)
            let limit = !parts.isEmpty ? (partStart == nil ? nil : currentPart?.seconds) : fixedDuration
            VStack(spacing: 4) {
                Text(limit.map { L10n.number(max(0, $0 - t), digits: 0) } ?? L10n.number(t, digits: 1))
                    .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
                if kind == .balance, let s = currentStance {
                    Text(s.title).font(.headline).foregroundStyle(.white).shadow(radius: 3).multilineTextAlignment(.center)
                }
                if kind == .turn180 {
                    Text(turnIndex == 0 ? tr("Turn 1 of 2: to the right") : tr("Turn 2 of 2: to the left"))
                        .font(.headline).foregroundStyle(.white).shadow(radius: 3)
                }
                if let part = currentPart, parts.count > 1 {
                    Text(tr("%1$lld of %2$lld: %3$@", partIndex + 1, parts.count, part.title))
                        .font(.headline).foregroundStyle(.white).shadow(radius: 3).multilineTextAlignment(.center)
                }
            }
            .padding()
        }
        .accessibilityHidden(true)
    }

    private var stances: [Stance] { Stance.sequence(alone: alone) }
    private var currentStance: Stance? { stanceIndex < stances.count ? stances[stanceIndex] : nil }

    @ViewBuilder private var controls: some View {
        if phase == .camera {
            Button {
                phase = .running
                if camera.running && !camera.denied { camera.beginRecording() } else { withoutCamera = true; beginCues() }
            } label: {
                Text(tr("Start the test")).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 60)
            }
            .buttonStyle(.uxFilled)
            .disabled(camera.preparing || (!camera.running && !camera.denied))
            if ![.armDrift, .handMoves, .footMoves].contains(kind) {
                Button(tr("Do the test without video")) {
                    camera.stopSession()
                    withoutCamera = true
                    phase = .running
                    beginCues()
                }
                .frame(minHeight: 44)
            }
        } else if phase == .running {
            if kind == .balance {
                balanceControls
            } else if !parts.isEmpty {
                if let part = currentPart, part.seconds == nil, partStart != nil {
                    Button { endPart(partIndex) } label: {
                        Text(part.task == "turn" ? tr("Facing the phone: next") : kind == .tandemWalk ? tr("Finished") : tr("Done"))
                            .font(.system(size: 30, weight: .bold)).frame(maxWidth: .infinity, minHeight: 96)
                    }
                    .buttonStyle(.uxFilled(.ink))
                    .accessibilityHint(tr("Tap when this part is over"))
                } else {
                    Text(partStart == nil ? tr("Listen for Go.") : tr("Keep going until you hear Stop."))
                        .font(.title3).multilineTextAlignment(.center)
                }
            } else if kind == .turn180 {
                Button { turnDone() } label: {
                    Text(tr("Turned")).font(.system(size: 34, weight: .bold)).frame(maxWidth: .infinity, minHeight: 96)
                }
                .buttonStyle(.uxFilled(.ink))
                .disabled(turnCue == nil)
                .accessibilityHint(tr("Tap when the person stands still facing the other way"))
            } else if helperTimed {
                Button { stopNow(reason: nil) } label: {
                    Text(tr("Stop")).font(.system(size: 34, weight: .bold)).frame(maxWidth: .infinity, minHeight: 96)
                }
                .buttonStyle(.uxFilled(.ink))
                .disabled(cue == nil || stop != nil)
                .accessibilityHint(tr("Tap when the test is finished"))
            } else if fixedDuration != nil || kind == .tremor {
                Text(cue == nil ? tr("Listen for Go.") : tr("Keep going until you hear Stop."))
                    .font(.title3).multilineTextAlignment(.center)
            } else {
                Button { stopNow(reason: nil) } label: {
                    Text(tr("Finished")).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 72)
                }
                .buttonStyle(.uxFilled)
                .disabled(cue == nil)
            }
            Button(role: .destructive) { stopNow(reason: "stopped") } label: {
                Text(tr("Stop the test (not finished)")).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder private var balanceControls: some View {
        if let s = currentStance {
            if alone {
                Text(waitingForPosition ? tr("Get into position. Starting soon.") : tr("Hold still until you hear Stop."))
                    .font(.title3).multilineTextAlignment(.center)
            } else if stanceStart == nil {
                Button { startStance(s) } label: {
                    Text(tr("In position: start")).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 80)
                }
                .buttonStyle(.uxFilled)
                .disabled(voice.speaking && cue == nil)
            } else {
                Button { endStance(completed: false) } label: {
                    Text(tr("Lost balance or moved feet")).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 80)
                }
                .buttonStyle(.uxFilled(.ink))
            }
        }
    }

    // MARK: cues

    private func goCue(_ then: @escaping () -> Void = {}) {
        voice.say(tr("Ready…"), onFinish: {
            voice.say(tr("Go!"), slow: false, onStart: {
                cue = Date()
                if let recordStart { conditions.cueOffset = Date().timeIntervalSince(recordStart) }
                then()
            })
        })
    }

    /// The spoken part of the test, once recording has started (or at once without video).
    private func beginCues() {
        switch kind {
        case .chair30, .armCurl:
            voice.say(info.spoken, onFinish: {
                goCue {
                    countdownTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 30_000_000_000)
                        guard !Task.isCancelled, phase == .running else { return }
                        voice.say(tr("Stop."), slow: false, onStart: { stop = cue.map { $0.addingTimeInterval(30) } ?? Date() })
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        endRecording()
                    }
                }
            })
        case .step2min:
            // Senior Fitness Test: the person is told when one minute has passed and when 30 seconds are left.
            voice.say(info.spoken, onFinish: {
                goCue {
                    countdownTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 60_000_000_000)
                        guard !Task.isCancelled, phase == .running else { return }
                        voice.say(tr("One minute has passed."), slow: false)
                        try? await Task.sleep(nanoseconds: 30_000_000_000)
                        guard !Task.isCancelled, phase == .running else { return }
                        voice.say(tr("Thirty seconds left."), slow: false)
                        try? await Task.sleep(nanoseconds: 30_000_000_000)
                        guard !Task.isCancelled, phase == .running else { return }
                        voice.say(tr("Stop."), slow: false, onStart: { stop = cue.map { $0.addingTimeInterval(120) } ?? Date() })
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        endRecording()
                    }
                }
            })
        case .sitReach, .backScratch:
            // Not timed: the practice and two trials follow at their own pace; the helper taps Finished.
            voice.say(info.spoken, onFinish: {
                cue = Date()
                if let recordStart { conditions.cueOffset = Date().timeIntervalSince(recordStart) }
                voice.say(tr("Begin when you are ready."), slow: false)
            })
        case .tremor:
            voice.say(info.spoken, onFinish: {
                cue = Date()
                if let recordStart { conditions.cueOffset = Date().timeIntervalSince(recordStart) }
                countdownTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                    guard !Task.isCancelled, phase == .running else { return }
                    voice.say(tr("Now hold both arms straight out in front of you, palms down, and keep them there."))
                    try? await Task.sleep(nanoseconds: 24_000_000_000)
                    guard !Task.isCancelled, phase == .running else { return }
                    voice.say(tr("Thank you. You can relax."), onStart: { stop = Date() })
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    endRecording()
                }
            })
        case .balance:
            voice.say(info.spoken, onFinish: { announceStance() })
        case .armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk:
            voice.say(info.spoken, onFinish: { runPart(0) })
        case .turn180:
            voice.say(info.spoken, onFinish: {
                goCue {
                    turnCue = cue
                    conditions.cueOffsets = conditions.cueOffset.map { [$0] }
                }
            })
        default:
            voice.say(info.spoken, onFinish: { goCue() })
            if alone {
                // No one to tap Stop: the recording ends by itself after a generous time.
                countdownTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64((kind == .chair5 ? 75 : 90) * 1_000_000_000))
                    guard !Task.isCancelled, phase == .running else { return }
                    stopNow(reason: nil)
                }
            }
        }
    }

    // MARK: neurological tests: parts

    /// "Ready… Go!" without touching the test's own cue (the first part's start is the cue).
    private func sayGo(_ then: @escaping () -> Void) {
        voice.say(tr("Ready…"), onFinish: { voice.say(tr("Go!"), slow: false, onStart: then) })
    }

    /// Part i: its instruction, then (after Go when it has one) its window: a fixed time, or until the helper taps.
    private func runPart(_ i: Int) {
        guard phase == .running else { return }
        guard i < parts.count else { finishParts(); return }
        partIndex = i
        let part = parts[i]
        let begin = {
            let now = Date()
            partStart = now
            markCue("go", part: i, at: now)
            if cue == nil {
                cue = now
                if let recordStart { conditions.cueOffset = now.timeIntervalSince(recordStart) }
            }
            if let secs = part.seconds {
                countdownTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
                    guard !Task.isCancelled, phase == .running, partIndex == i else { return }
                    endPart(i)
                }
            }
        }
        let start = { if part.go { sayGo(begin) } else { begin() } }
        if part.say.isEmpty { start() } else { markCue("say", part: i, at: Date()); voice.say(part.say, onFinish: start) }
    }

    /// Keeps the moment something was said, as seconds into the video.
    private func markCue(_ kind: String, part: Int, at date: Date) {
        guard let recordStart else { return }
        cues.append(CheckCue(t: (date.timeIntervalSince(recordStart) * 100).rounded() / 100, kind: kind, part: part))
    }

    /// The end of part i: its window is kept (the turn between the two walks is not a part of the test).
    private func endPart(_ i: Int) {
        guard phase == .running, i == partIndex, let started = partStart else { return }
        countdownTask?.cancel()
        let now = Date()
        let part = parts[i]
        let length = part.seconds ?? now.timeIntervalSince(started)
        if part.task != "turn", let recordStart {
            segments.append(TaskWindow(task: part.task, side: part.side, start: (started.timeIntervalSince(recordStart) * 100).rounded() / 100,
                                       planned: (length * 100).rounded() / 100))
        }
        if kind == .tandemWalk { seconds = (now.timeIntervalSince(started) * 100).rounded() / 100 }
        markCue("stop", part: i, at: now)
        partStart = nil
        let next = {
            countdownTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled, phase == .running else { return }
                runPart(i + 1)
            }
        }
        if let after = part.after { voice.say(after, slow: false, onFinish: next) } else { next() }
    }

    private func finishParts() {
        stop = Date()
        voice.say(tr("Thank you. You can relax."), slow: false)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            endRecording()
        }
    }

    /// The helper's tap: this turn is done. After the first, the app asks for the turn back to the left.
    private func turnDone() {
        guard phase == .running, let started = turnCue, turnIndex < 2 else { return }
        turnSeconds[turnIndex] = (Date().timeIntervalSince(started) * 100).rounded() / 100
        turnCue = nil
        turnIndex += 1
        if turnIndex == 1 {
            countdownTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, phase == .running else { return }
                voice.say(tr("Next, turn back to your left the same way, and stand still."), onFinish: {
                    voice.say(tr("Ready…"), onFinish: {
                        voice.say(tr("Go!"), slow: false, onStart: {
                            let now = Date()
                            turnCue = now
                            if let recordStart { conditions.cueOffsets = (conditions.cueOffsets ?? []) + [now.timeIntervalSince(recordStart)] }
                        })
                    })
                })
            }
        } else {
            stop = Date()
            voice.say(tr("Thank you. You can relax."), slow: false)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                endRecording()
            }
        }
    }

    private func announceStance() {
        guard let s = currentStance else { endRecording(); return }
        voice.say(s.spoken, onFinish: {
            guard alone else { return }
            // On one's own: time to get into position, then ten seconds counted aloud.
            waitingForPosition = true
            countdownTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled, phase == .running else { return }
                waitingForPosition = false
                startStance(s)
            }
        })
    }

    private func startStance(_ s: Stance) {
        voice.say(tr("Begin."), slow: false, onStart: {
            let now = Date()
            stanceStart = now
            if cue == nil { cue = now }
            if let recordStart { windows.append(BalanceWindow(stance: s.rawValue, start: now.timeIntervalSince(recordStart), planned: 10)) }
            countdownTask?.cancel()
            countdownTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled, phase == .running, stanceStart == now else { return }
                endStance(completed: true)
            }
        })
    }

    private func endStance(completed: Bool) {
        guard let s = currentStance, let start = stanceStart else { return }
        countdownTask?.cancel()
        let held = completed ? 10.0 : min(10, Date().timeIntervalSince(start))
        holds.append(StanceHold(stance: s.rawValue, seconds: (held * 100).rounded() / 100, completed: completed))
        stanceStart = nil
        voice.say(tr("Stop. Relax."), slow: false, onFinish: {
            // STEADI and the SPPB stop at the first position not held, except that standing on one foot is tried on
            // both feet; on one's own the holds are confirmed afterwards.
            if !completed && !alone && !s.onOneFoot {
                endRecording()
                return
            }
            stanceIndex += 1
            if currentStance == nil { endRecording() } else { announceStance() }
        })
    }

    private func stopNow(reason: String?) {
        guard phase == .running else { return }
        if stop == nil { stop = Date() }
        if let c = cue, let s = stop, helperTimed, reason == nil { seconds = (s.timeIntervalSince(c) * 100).rounded() / 100 }
        if reason == "stopped" { unable = true; note = tr("Stopped before the end.") }
        if reason == "interrupted" { interrupted = true; note = tr("Interrupted: MoveYears left the screen during the test.") }
        countdownTask?.cancel()
        voice.stop()
        // A moment more of video, so the end of the movement is in it.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            endRecording()
        }
    }

    private func endRecording() {
        guard phase == .running, !finishing else { return }
        finishing = true
        if withoutCamera || !camera.recording { finishRun() } else { camera.stopRecording() }
    }

    private func finishRun() {
        guard phase == .running else { return }
        camera.stopSession()
        store.setCaptureActive(false)
        if kind == .balance && alone {
            for h in holds { selfReports[h.stance] = 10 }
        }
        phase = .entry
    }

    // MARK: entry

    private var entryView: some View {
        Form {
            if interrupted {
                Section {
                    Text(tr("The test was interrupted when MoveYears left the screen. It is kept as not finished and is not scored; do it again for a result."))
                        .font(.body.weight(.semibold))
                }
            }
            Section {
                switch kind {
                case .tug, .chair5, .walk4m:
                    if let seconds {
                        LabeledContent(tr("Time"), value: CheckCatalog.seconds(seconds))
                        if kind == .walk4m { LabeledContent(tr("Walking speed"), value: CheckCatalog.speed(4 / seconds)) }
                    } else if alone {
                        Text(tr("No one timed this test. The video will give an experimental estimate once it has been analysed."))
                            .font(.body)
                    }
                    if kind == .chair5 {
                        Toggle(tr("Needed the arms to stand up"), isOn: Binding(get: { conditions.usedArms ?? false }, set: { conditions.usedArms = $0 }))
                    }
                    Toggle(tr("Could not finish the test"), isOn: $unable)
                case .chair30:
                    Stepper(value: $count, in: 0...40) {
                        LabeledContent(tr("Full stands in 30 seconds"), value: "\(count)")
                    }
                    Toggle(tr("Needed the arms to stand up"), isOn: Binding(get: { conditions.usedArms ?? false }, set: { conditions.usedArms = $0 }))
                case .armCurl:
                    Stepper(value: $count, in: 0...40) {
                        LabeledContent(tr("Full curls in 30 seconds"), value: "\(count)")
                    }
                    Toggle(tr("Could not finish the test"), isOn: $unable)
                case .step2min:
                    Stepper(value: $count, in: 0...250) {
                        LabeledContent(tr("Right-knee lifts to the tape"), value: "\(count)")
                    }
                    Toggle(tr("Could not finish the test"), isOn: $unable)
                case .sitReach:
                    rulerEntry(tr("Straight leg"), right: tr("Right leg"), left: tr("Left leg"), range: -40...40)
                case .backScratch:
                    rulerEntry(tr("Hand over the shoulder"), right: tr("Right hand"), left: tr("Left hand"), range: -45...25)
                case .tugDual:
                    if let seconds {
                        LabeledContent(tr("Time"), value: CheckCatalog.seconds(seconds))
                        if let single = conditions.singleTaskSeconds, single > 0 {
                            LabeledContent(tr("Ordinary TUG today"), value: CheckCatalog.seconds(single))
                            LabeledContent(tr("Difference"), value: CheckCatalog.dualTaskCost((seconds - single) / single * 100))
                        }
                    }
                    Toggle(tr("The animals were counted"), isOn: $animalsCounted)
                    if animalsCounted {
                        Stepper(value: $animals, in: 0...60) {
                            LabeledContent(tr("Different animals named"), value: "\(animals)")
                        }
                    }
                    Toggle(tr("Could not finish the test"), isOn: $unable)
                case .turn180:
                    ForEach(0..<2, id: \.self) { i in
                        Stepper(value: $turnSteps[i], in: 0...30) {
                            LabeledContent(i == 0 ? tr("Steps turning right") : tr("Steps turning left"), value: "\(turnSteps[i])")
                        }
                        if let s = turnSeconds[i] {
                            LabeledContent(i == 0 ? tr("Time turning right") : tr("Time turning left"), value: CheckCatalog.seconds(s))
                        }
                    }
                    Toggle(tr("Could not finish the test"), isOn: $unable)
                case .balance:
                    balanceEntry
                case .tremor:
                    Text(AnalysisWords.recordedRhythm)
                case .armDrift, .handMoves, .footMoves:
                    Text(AnalysisWords.recordedMeasures)
                    Toggle(tr("Could not do every part"), isOn: $unable)
                case .tandemWalk:
                    Stepper(value: $tandemSteps, in: 0...10) {
                        LabeledContent(tr("Correct heel-to-toe steps"), value: tr("%lld of 10", tandemSteps))
                    }
                    if let seconds { LabeledContent(tr("Time"), value: CheckCatalog.seconds(seconds)) }
                    Toggle(tr("Arms crossed over the chest"), isOn: Binding(get: { conditions.armsCrossed ?? true }, set: { conditions.armsCrossed = $0 }))
                    Toggle(tr("Held on or needed steadying"), isOn: $heldOn)
                    Toggle(tr("Could not do the test"), isOn: $unable)
                case .heelToeWalk:
                    Stepper(value: $toeSteps, in: 0...10) {
                        LabeledContent(tr("Steps on the toes"), value: tr("%lld of 10", toeSteps))
                    }
                    if toeSteps < 10 { droppedPicker(tr("First heel to come down"), $toeDropped) }
                    Stepper(value: $heelSteps, in: 0...10) {
                        LabeledContent(tr("Steps on the heels"), value: tr("%lld of 10", heelSteps))
                    }
                    if heelSteps < 10 { droppedPicker(tr("First forefoot to come down"), $heelDropped) }
                    Toggle(tr("Held the counter or the helper"), isOn: $heldOn)
                    Toggle(tr("Could not do the test"), isOn: $unable)
                default:
                    EmptyView()
                }
            } header: {
                Text(tr("Result"))
            } footer: {
                switch kind {
                case .chair30: Text(tr("Count a stand that was more than halfway up when Stop was said. If the arms were needed, the result is kept but not compared with the standard table."))
                case .armCurl: Text(tr("Count a curl that was more than halfway up when Stop was said. A curl counts only all the way up and all the way down."))
                case .step2min: Text(tr("Count only the right knee reaching the tape. Resting is allowed; the time keeps running."))
                case .sitReach: Text(tr("Read during the 2-second hold with the straight knee straight. The better trial is the result."))
                case .backScratch: Text(tr("Fingertips overlapping is plus, apart is minus, just touching is 0. The better trial is the result."))
                case .tugDual: Text(tr("Different animals only: one named twice counts once. The difference from the ordinary TUG is recorded for the doctor, not scored."))
                case .turn180: Text(tr("Count every step until the feet are together facing the other way. Recorded for the doctor, not scored."))
                case .tandemWalk: Text(tr("A step is correct when the heel lands against the other foot’s toes (a gap of at most about 2 cm), on the line, without holding on. Recorded for the doctor, not scored."))
                case .heelToeWalk: Text(tr("Count the steps until a heel (on the toes) or the front of a foot (on the heels) touched the floor; 10 if it never did. Recorded for the doctor, not scored."))
                default: EmptyView()
                }
            }
            if (kind == .tug || kind == .tugDual) && !alone {
                Section {
                    ForEach(GaitObservation.allCases) { o in
                        Toggle(CheckCatalog.observationTitle(o), isOn: Binding(get: { observations.contains(o) },
                                                                             set: { if $0 { observations.insert(o) } else { observations.remove(o) } }))
                    }
                } header: {
                    Text(tr("What the helper noticed (optional)"))
                } footer: {
                    Text(tr("From the CDC STEADI checklist. These notes go into the report for the doctor."))
                }
            }
            Section(tr("Note")) {
                TextField(tr("Anything worth telling the doctor (optional)"), text: $note, axis: .vertical)
            }
            Section {
                Button { save() } label: {
                    if phase == .saving { ProgressView() } else {
                        Text(tr("Save the result")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }
                }
                .disabled(phase == .saving)
                Button(tr("Discard and do it again"), role: .destructive) { redo() }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder private var balanceEntry: some View {
        if alone {
            Text(tr("For each position you tried: did you hold it for the full ten seconds without moving your feet or holding on?"))
                .font(.body)
            ForEach(holds, id: \.stance) { h in
                let s = Stance(rawValue: h.stance)
                Picker(s?.title ?? h.stance, selection: Binding(get: { selfReports[h.stance] ?? 10 }, set: { selfReports[h.stance] = $0 })) {
                    Text(tr("Held 10 seconds")).tag(10.0)
                    Text(tr("Held 3 to 9 seconds")).tag(5.0)
                    Text(tr("Less than 3 seconds")).tag(1.0)
                }
            }
        } else if holds.isEmpty {
            Text(tr("No position was timed.")).font(.body)
        } else {
            ForEach(holds, id: \.stance) { h in
                LabeledContent(Stance(rawValue: h.stance)?.title ?? h.stance,
                               value: h.completed ? tr("Held 10 s") : CheckCatalog.seconds(h.seconds))
            }
        }
    }

    /// Which foot came down first (toe and heel walking).
    private func droppedPicker(_ title: String, _ value: Binding<String?>) -> some View {
        Picker(title, selection: value) {
            Text(tr("Not noted")).tag(String?.none)
            Text(tr("Left foot")).tag(String?.some("left"))
            Text(tr("Right foot")).tag(String?.some("right"))
            Text(tr("Both feet")).tag(String?.some("both"))
        }
    }

    /// Two trials measured with the ruler, and the side they were done on (sit-and-reach, back scratch).
    @ViewBuilder private func rulerEntry(_ sideTitle: String, right: String, left: String, range: ClosedRange<Double>) -> some View {
        Picker(sideTitle, selection: Binding(get: { conditions.side ?? "right" }, set: { conditions.side = $0 })) {
            Text(right).tag("right")
            Text(left).tag("left")
        }
        ForEach(0..<(oneTrialOnly ? 1 : 2), id: \.self) { i in
            Stepper(value: $reach[i], in: range, step: 0.5) {
                LabeledContent(tr("Trial %lld", i + 1), value: CheckCatalog.signedCm(reach[i]))
            }
        }
        Toggle(tr("Only one trial was done"), isOn: $oneTrialOnly)
        if !unable {
            LabeledContent(tr("Better trial"), value: CheckCatalog.signedCm(oneTrialOnly ? reach[0] : max(reach[0], reach[1])))
        }
        Toggle(tr("Could not do the test"), isOn: $unable)
    }

    private func balanceHolds() -> [StanceHold] {
        guard alone else { return holds }
        // Self-reported holds: categories map to the SPPB/STEADI bands (10 s; 3–9.99 s; < 3 s). After the first
        // position not held, the later ones do not count (as when a helper stops the test).
        var out: [StanceHold] = []
        for h in holds {
            let v = selfReports[h.stance] ?? 10
            out.append(StanceHold(stance: h.stance, seconds: v, completed: v >= 10))
            if v < 10 { break }
        }
        return out
    }

    private func save() {
        phase = .saving
        conditions.tester = tester
        if kind == .balance { conditions.windows = windows }
        var timed = TimedResult()
        switch kind {
        case .tug, .chair5, .walk4m, .tugDual:
            timed.seconds = unable ? nil : seconds
            if kind == .tugDual && animalsCounted && !unable { timed.animals = animals }
        case .chair30, .armCurl, .step2min:
            timed.count = unable ? nil : count
        case .turn180:
            if !unable {
                timed.turns = [TurnTrial(direction: "right", steps: turnSteps[0] > 0 ? turnSteps[0] : nil, seconds: turnSeconds[0]),
                               TurnTrial(direction: "left", steps: turnSteps[1] > 0 ? turnSteps[1] : nil, seconds: turnSeconds[1])]
            }
        case .sitReach, .backScratch:
            if !unable {
                let done = Array(reach.prefix(oneTrialOnly ? 1 : 2))
                timed.trials = done
                timed.value = done.max()
            }
        case .balance:
            timed.stances = balanceHolds()
        case .tandemWalk:
            if !unable {
                timed.tandemSteps = tandemSteps
                timed.seconds = seconds
                timed.heldOn = heldOn ? true : nil
            }
        case .heelToeWalk:
            if !unable {
                timed.toeSteps = toeSteps
                timed.heelSteps = heelSteps
                timed.toeDropped = toeSteps < 10 ? toeDropped : nil
                timed.heelDropped = heelSteps < 10 ? heelDropped : nil
                timed.heldOn = heldOn ? true : nil
            }
        default: break
        }
        if !segments.isEmpty { conditions.segments = segments }
        if !cues.isEmpty { conditions.cues = cues }
        if unable { timed.unable = true }
        if kind == .chair5 && conditions.usedArms == true { timed.unable = true }
        let record = CheckRecord(date: cue ?? Date(), kind: kind, conditions: conditions,
                                 timed: videoOnly && !unable ? nil : timed,
                                 observations: observations.isEmpty ? nil : GaitObservation.allCases.filter { observations.contains($0) },
                                 note: note, stopped: unable || interrupted ? true : nil, interrupted: interrupted ? true : nil)
        Task { @MainActor in
            var saved = record
            if let videoURL {
                do {
                    let id = try await store.saveTestRecording(url: videoURL, record: record, steadiness: steadiness, lens: camera.lens)
                    saved.memoryID = id
                } catch {
                    store.error = tr("The result was saved, but the video could not be added. %@", error.localizedDescription)
                    store.saveCheck(record)
                }
            } else {
                store.saveCheck(record)
            }
            onFinish(store.check(saved.id) ?? saved)
        }
    }

    private func redo() {
        if let videoURL { try? FileManager.default.removeItem(at: videoURL) }
        videoURL = nil
        recordStart = nil; cue = nil; stop = nil; seconds = nil; count = 0; unable = false
        observations = []; note = ""; finishing = false
        stanceIndex = 0; stanceStart = nil; holds = []; windows = []; selfReports = [:]
        reach = [0, 0]; oneTrialOnly = false
        turnIndex = 0; turnCue = nil; turnSeconds = [nil, nil]; turnSteps = [0, 0]
        animals = 0; animalsCounted = false
        partIndex = 0; partStart = nil; segments = []; cues = []
        tandemSteps = 10; toeSteps = 10; heelSteps = 10; toeDropped = nil; heelDropped = nil; heldOn = false
        conditions.segments = nil; conditions.cues = nil
        conditions.cueOffsets = nil
        conditions.cueOffset = nil; conditions.windows = nil
        withoutCamera = false
        phase = .setup
    }

    private func cancel() {
        countdownTask?.cancel()
        voice.stop()
        if let videoURL { try? FileManager.default.removeItem(at: videoURL) }
        if camera.recording || camera.preparing {
            discardOnFinish = true
            camera.stopRecording()
            // If the camera never hands a file over, close anyway.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if discardOnFinish {
                    discardOnFinish = false
                    onFinish(nil)
                }
            }
            return
        }
        onFinish(nil)
    }
}
