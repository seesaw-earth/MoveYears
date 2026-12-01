// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The two touchscreen tests, start to finish: safety questions → the hand the person writes with → how to place the
// phone → each hand in turn (right, then left) → the result, measured by the phone and saved.
//
//   Two-target tapping: two circles along the phone's long side, the phone flat on the table in portrait; the index
//   finger taps them in turn, as fast and as accurately as possible, for 30 s ("Ready… Go" and "Stop" spoken).
//   Spiral: an Archimedean spiral of three turns; the index finger traces it from the dot in the middle outwards.
//
// Touches are read with their own timestamps (UITouch), the spiral's trace with the coalesced touches between
// frames (up to 120 or 240 a second, depending on the screen), so the rhythm of a shake can be measured. No camera.
// A hand's tapping is one attempt (TapAttempt): its own ID guards the spoken Go and the timer against arriving for
// another attempt; the window is locked at Go on the touch clock. The circles (and the spiral) are frozen when the hand
// starts and drawn as frozen; the text above reflowing changes the height a little and is harmless, but a new width
// (the phone turned, split view) or an area they no longer fit in starts the hand again. The touches and the result
// are saved together (TouchEvidence).

import SwiftUI
import UIKit

/// A view that reports its touches (one finger) with their timestamps (seconds of system uptime).
struct TouchSurface: UIViewRepresentable {
    var began: (CGPoint, TimeInterval) -> Void
    var moved: ([(CGPoint, TimeInterval)]) -> Void
    var ended: (CGPoint, TimeInterval) -> Void

    final class Surface: UIView {
        var began: ((CGPoint, TimeInterval) -> Void)?
        var moved: (([(CGPoint, TimeInterval)]) -> Void)?
        var ended: ((CGPoint, TimeInterval) -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { began?(t.location(in: self), t.timestamp) }
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches {
                let all = event?.coalescedTouches(for: t) ?? [t]
                moved?(all.map { ($0.location(in: self), $0.timestamp) })
            }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { ended?(t.location(in: self), t.timestamp) }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches { ended?(t.location(in: self), t.timestamp) }
        }
    }

    func makeUIView(context: Context) -> Surface {
        let v = Surface()
        v.backgroundColor = .clear
        v.isMultipleTouchEnabled = false
        return v
    }

    func updateUIView(_ v: Surface, context: Context) {
        v.began = began
        v.moved = moved
        v.ended = ended
    }
}

struct TouchTestView: View {
    let kind: CheckKind
    var trial = 1
    /// The sitting this test belongs to (a test and its "Do it again" trials, or an unattended session).
    var sessionID: UUID? = nil
    var onFinish: (CheckRecord?) -> Void

    @EnvironmentObject private var store: LocalStore
    @StateObject private var voice = VoiceGuide()
    @Environment(\.scenePhase) private var scenePhase

    enum Phase { case safety, setup, hand, saving, saveFailed, stopped }
    @State private var phase: Phase = .safety
    @State private var safetyAnswers: [Int: Bool] = [:]
    @State private var writingHand = "right"
    @State private var handIndex = 0
    @State private var guide: GuideTab?
    @State private var help = false
    @State private var started: Date?

    // The hand being tested. Tapping: the attempts, finished hands and touch routing (TapSession). Spiral: its start,
    // the frozen spiral and the trace.
    @State private var taps = TapSession()
    @State private var goTime: TimeInterval?
    /// The spiral shown, frozen at the first touch, with the area it was drawn for.
    @State private var spiralFrozen: (template: SpiralTemplate, width: Double, height: Double)?
    @State private var points: [TracePoint] = []
    @State private var stroke = 0
    @State private var size: CGSize = .zero
    @State private var countdown: Task<Void, Never>?
    @State private var trace = TouchTrace()
    /// The result waiting to be saved with its touches, and why that failed (phase .saveFailed).
    @State private var pending: CheckRecord?
    @State private var saveError: String?

    private let sides = ["right", "left"]
    private let tapSeconds = 30.0
    private var info: CheckInfo { CheckCatalog.info(kind) }
    private var questions: [String] { CheckCatalog.safetyQuestions(kind) }
    private var side: String { sides[min(handIndex, sides.count - 1)] }

    var body: some View {
        Group {
            switch phase {
            case .safety: safetyView
            case .setup: setupView
            case .hand: handView
            case .saving: ProgressView()
            case .saveFailed: saveFailedView
            case .stopped: stoppedView
            }
        }
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Cancel")) { cancel() }.disabled(phase == .saving)
            }
        }
        .interactiveDismissDisabled(handRunning || phase == .saving || phase == .saveFailed)
        .sheet(item: $guide) { tab in NavigationStack { TestGuideView(kind: kind, tab: tab, showsDone: true) } }
        .sheet(isPresented: $help) { GetHelpView().environmentObject(store) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            countdown?.cancel()
            voice.stop()
        }
        .onChange(of: scenePhase) { _, p in
            // Leaving the app in the middle of a hand: that hand's attempt is cancelled and it starts again.
            if p != .active && handRunning { resetHand(interruption: "left the app") }
        }
    }

    // MARK: safety and setup

    private var safetyView: some View {
        Form {
            Section { Text(info.shows).font(.body) }
            Section(tr("Before you start")) {
                ForEach(Array(questions.enumerated()), id: \.offset) { i, q in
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
            Section {
                Picker(tr("Which hand do you write with?"), selection: $writingHand) {
                    Text(tr("Right hand")).tag("right")
                    Text(tr("Left hand")).tag("left")
                }
            } footer: {
                Text(tr("Both hands are tested, the right first; the report says which one you write with."))
            }
            Section {
                Button {
                    phase = safetyAnswers.values.contains(true) ? .stopped : .setup
                    // Gate C: the screenTap protocol in shadow (developer flag only; it issues nothing, changes nothing).
                    if kind == .screenTap, phase == .setup, ScreenTapShadow.isEnabled, let compiled = ScreenTapShadow.bundled() {
                        taps.shadow = ScreenTapShadow(compiled: compiled, sessionID: sessionID)
                        taps.shadow?.eligibility(questions.indices.map { safetyAnswers[$0] })
                    }
                } label: {
                    Text(tr("Continue")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(safetyAnswers.count < questions.count)
            }
        }
    }

    private var strokeAnswer: Bool {
        guard let i = questions.firstIndex(of: CheckCatalog.strokeQuestion) else { return false }
        return safetyAnswers[i] == true
    }

    private var stoppedView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "hand.raised.fill").font(.system(size: 44)).foregroundStyle(Color.uxChecks)
                Text(tr("Please don’t do this test today")).font(.mgTitle).foregroundStyle(Color.mgInk)
                if strokeAnswer {
                    Text(tr("Weakness or numbness on one side, a drooping face, trouble speaking or a change in vision that comes on suddenly can be signs of a stroke. If it started in the last hours or is getting worse, call your emergency number now. If it came on in the last few days, contact a doctor today."))
                        .font(.body.weight(.semibold))
                    Button { help = true } label: {
                        Label(tr("When to get help"), systemImage: "cross.case").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.uxChecks)
                } else {
                    Text(tr("One of your answers means the test could be unsafe or would not give a fair result. You can still answer the questionnaires."))
                        .font(.body)
                }
                if safetyAnswers[0] == true {
                    Text(tr("Chest pain, sudden shortness of breath or new dizziness can be serious. If it is severe or does not go away, call your emergency number now."))
                        .font(.body.weight(.semibold))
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

    private var setupView: some View {
        Form {
            Section {
                Button { guide = .move } label: {
                    Label(tr("See how it is done"), systemImage: "play.rectangle.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .tint(Color.uxChecks)
            }
            Section(tr("You need")) {
                ForEach(info.equipment, id: \.self) { Label($0, systemImage: "checkmark.circle").font(.body) }
            }
            Section(tr("Where the phone goes")) {
                Text(kind == .screenTap
                     ? tr("Sit at a table. Lay the phone flat in front of you, upright as you read it, with the circles one above the other. Rest the other hand on the table.")
                     : tr("Sit at a table. Lay the phone flat in front of you, upright as you read it. Rest your forearm on the table if you like, but keep the rest of the hand off the screen."))
                    .font(.body)
            }
            Section(tr("How it is timed")) { Text(info.timing).font(.body) }
            Section {
                Text(tr("Recorded for the doctor and never scored. MoveYears measures the movement; it does not say what causes a difference."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                Button {
                    started = Date()
                    handIndex = 0
                    resetHand()
                    taps.shadow?.setUp()
                    phase = .hand
                } label: {
                    Text(tr("Start with the right hand")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
            }
        }
    }

    // MARK: one hand

    private var handTitle: String { side == "left" ? tr("Left index finger") : tr("Right index finger") }

    @ViewBuilder private var handView: some View {
        VStack(spacing: 10) {
            Text(handTitle).font(.title2.weight(.semibold)).foregroundStyle(Color.mgInk)
            Text(kind == .screenTap ? tapInstruction : spiralInstruction)
                .font(.body).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(Color.mgCard)
                    if kind == .screenTap { tapTargets(geo.size) } else { spiralCanvas(geo.size) }
                    TouchSurface(began: { began($0, $1, geo.size) }, moved: { moved($0, geo.size) }, ended: { ended($0, $1, geo.size) })
                }
                .onAppear { size = geo.size }
                .onChange(of: geo.size) { _, s in
                    if handRunning && !frozenGeometryFits(s) { resetHand(interruption: "the drawing area changed") }
                    size = s
                }
            }
            controls
        }
        .padding()
        .background(Color.mgPaper)
    }

    /// A tapping attempt waiting for Go or under way, or a spiral being traced.
    private var tapRunning: Bool { taps.running }
    private var handRunning: Bool { kind == .screenTap ? tapRunning : !points.isEmpty }

    /// The frozen circles or spiral still match the area: the same width, and still inside it.
    private func frozenGeometryFits(_ s: CGSize) -> Bool {
        let w = Double(s.width), h = Double(s.height)
        if kind == .screenTap, let a = taps.attempt {
            return abs(a.width - w) < 0.5
                && a.targets.allSatisfy { $0.x - $0.r >= 0 && $0.x + $0.r <= w && $0.y - $0.r >= 0 && $0.y + $0.r <= h }
        }
        if let f = spiralFrozen {
            let r = f.template.a * f.template.turns * 2 * Double.pi
            return abs(f.width - w) < 0.5 && f.template.cy + r <= h && f.template.cy - r >= 0
        }
        return true
    }

    private var tapInstruction: String {
        if tapRunning { return tr("Tap the two circles in turn, as fast and as accurately as you can, until you hear Stop.") }
        return tr("Rest the other hand on the table. When you are ready, tap Start the test and wait for Go.")
    }

    private var spiralInstruction: String {
        tr("Put the finger on the dot in the middle and trace the line outwards, round and round, to the end, at your usual speed.")
    }

    @ViewBuilder private var controls: some View {
        if kind == .screenTap {
            if tapRunning {
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    let go = taps.attempt?.goTime
                    let left = go.map { max(0, tapSeconds - (ProcessInfo.processInfo.systemUptime - $0)) } ?? tapSeconds
                    Text(go == nil ? tr("Listen for Go.") : L10n.number(left.rounded(.up), digits: 0))
                        .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                }
            } else {
                Button { startTapping() } label: {
                    Text(tr("Start the test")).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.uxFilled)
                .disabled(size.width <= 0 || size.height <= 0 || taps.finished[side] != nil)
            }
        } else {
            HStack(spacing: 10) {
                Button(tr("Start again")) { resetHand() }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled(points.isEmpty)
                Button { finishHand() } label: {
                    Text(tr("Done")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.uxFilled)
                .disabled(points.count < 10)
            }
        }
    }

    // MARK: tapping

    private func targets(_ s: CGSize) -> [TouchTarget] {
        let r = min(60.0, Double(min(s.width, s.height)) * 0.18)
        return [TouchTarget(x: Double(s.width) / 2, y: Double(s.height) * 0.2, r: r),
                TouchTarget(x: Double(s.width) / 2, y: Double(s.height) * 0.8, r: r)]
    }

    private func tapTargets(_ s: CGSize) -> some View {
        // While a hand runs, the circles it was started with (frozen); otherwise those of this area.
        ForEach(Array((taps.attempt?.targets ?? targets(s)).enumerated()), id: \.offset) { _, t in
            Circle()
                .fill(Color.uxChecks.opacity(tapRunning ? 0.85 : 0.35))
                .frame(width: t.r * 2, height: t.r * 2)
                .position(x: t.x, y: t.y)
                .accessibilityHidden(true)
        }
    }

    private func startTapping() {
        // A new attempt, with the circles and area frozen now. Every late callback below checks it is still this one.
        let id = taps.start(hand: side, targets: targets(size), width: Double(size.width), height: Double(size.height), duration: tapSeconds)
        voice.say(tr("Ready…"), onFinish: {
            guard taps.attempt?.id == id, taps.attempt?.status == .waitingForGo else { return }
            voice.say(tr("Go!"), slow: false, onStart: {
                // Go: speech of "Go!" started (TapAttempt.goSource), on the touch clock.
                guard taps.go(id, at: ProcessInfo.processInfo.systemUptime) else { return }
                countdown = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(tapSeconds * 1_000_000_000))
                    // A late timer ends the hand; the window stays where Go put it.
                    guard !Task.isCancelled, taps.deadline(id) else { return }
                    voice.say(tr("Stop."), slow: false)
                    finishHand()
                }
            })
        })
    }

    // MARK: spiral

    private func template(_ s: CGSize) -> SpiralTemplate {
        let turns = 3.0
        let radius = Double(min(s.width, s.height)) * 0.44
        return SpiralTemplate(cx: Double(s.width) / 2, cy: Double(s.height) / 2, a: radius / (turns * 2 * Double.pi), turns: turns, clockwise: true)
    }

    private func spiralCanvas(_ s: CGSize) -> some View {
        let t = spiralFrozen?.template ?? template(s)
        return Canvas { ctx, _ in
            var line = Path()
            for (i, p) in SpiralDrawing.template(t).enumerated() {
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            ctx.stroke(line, with: .color(.gray.opacity(0.45)), lineWidth: 3)
            ctx.fill(Path(ellipseIn: CGRect(x: t.cx - 7, y: t.cy - 7, width: 14, height: 14)), with: .color(Color.uxChecks))
            var trace = Path()
            var last: Int?
            for p in points {
                let q = CGPoint(x: p.x, y: p.y)
                if last != p.stroke { trace.move(to: q) } else { trace.addLine(to: q) }
                last = p.stroke
            }
            ctx.stroke(trace, with: .color(Color.mgInk), lineWidth: 2)
        }
        .accessibilityLabel(tr("Spiral to trace"))
    }

    // MARK: touches

    private func began(_ p: CGPoint, _ t: TimeInterval, _ s: CGSize) {
        if kind == .screenTap {
            taps.touchDown(x: Double(p.x), y: Double(p.y), at: t)
        } else {
            if goTime == nil {
                goTime = t
                spiralFrozen = (template: template(s), width: Double(s.width), height: Double(s.height))
            }
            if !points.isEmpty { stroke += 1 }
            points.append(TracePoint(t: t - (goTime ?? t), x: Double(p.x), y: Double(p.y), stroke: stroke))
        }
    }

    private func moved(_ all: [(CGPoint, TimeInterval)], _ s: CGSize) {
        guard kind == .spiral, let go = goTime else { return }
        for (p, t) in all { points.append(TracePoint(t: t - go, x: Double(p.x), y: Double(p.y), stroke: stroke)) }
    }

    private func ended(_ p: CGPoint, _ t: TimeInterval, _ s: CGSize) {
        if kind == .screenTap {
            // The lift goes to the attempt the finger came down in: the current one, or a hand that ended meanwhile.
            taps.touchUp(at: t)
        } else if let go = goTime {
            points.append(TracePoint(t: t - go, x: Double(p.x), y: Double(p.y), stroke: stroke))
            // Reaching the end of the line finishes the hand.
            let tp = spiralFrozen?.template ?? template(s)
            let r = ((Double(p.x) - tp.cx) * (Double(p.x) - tp.cx) + (Double(p.y) - tp.cy) * (Double(p.y) - tp.cy)).squareRoot()
            if r >= tp.a * tp.turns * 2 * Double.pi * 0.93 { finishHand() }
        }
    }

    // MARK: flow

    /// `interruption`: why a hand under way was cut short by something other than the person (else: a stop).
    private func resetHand(interruption: String? = nil) {
        countdown?.cancel()
        if tapRunning { voice.stop() }
        taps.cancel(interruption: interruption)      // its pending Go and Stop now do nothing
        goTime = nil
        spiralFrozen = nil
        points = []
        stroke = 0
    }

    private func finishHand() {
        countdown?.cancel()
        let w = Double(size.width), h = Double(size.height)
        if kind == .screenTap {
            guard taps.finished[side] != nil else { return }
        } else {
            var sp = trace.spirals ?? [:]
            let f = spiralFrozen ?? (template: template(size), width: w, height: h)
            sp[side] = SpiralTrial(template: f.template, points: points, width: f.width, height: f.height)
            trace.spirals = sp
        }
        if handIndex + 1 < sides.count {
            handIndex += 1
            resetHand()
            voice.say(side == "left" ? tr("Now the left hand.") : tr("Now the right hand."), slow: false)
        } else if kind == .screenTap, taps.finished[side]?.touchHeld == true {
            // A finger still down at Stop: a moment for it to lift, so that tap keeps its real lift time.
            Task { @MainActor in
                for _ in 0..<10 where taps.finished[side]?.touchHeld == true { try? await Task.sleep(nanoseconds: 50_000_000) }
                save()
            }
        } else {
            save()
        }
    }

    private func save() {
        guard phase == .hand else { return }
        phase = .saving
        if kind == .screenTap {
            trace.taps = taps.trials
            if taps.shadow != nil {
                let divergences = taps.saved(trace: (try? JSONEncoder().encode(trace)) ?? Data())
                #if DEBUG
                print("MoveWell screenTap shadow: \(divergences.isEmpty ? "no divergence" : divergences.joined(separator: "; "))")
                #else
                _ = divergences
                #endif
            }
        }
        var results = TouchResults()
        if let taps = trace.taps {
            results.taps = taps.mapValues { TouchMeasures.taps($0.events, targets: $0.targets, duration: $0.duration) }
        }
        if let sp = trace.spirals {
            results.spirals = sp.mapValues { TouchMeasures.spiral($0.points, template: $0.template) }
        }
        var c = TestConditions()
        c.tester = .selfAlone
        c.trial = trial
        c.writingHand = writingHand
        c.screen = "\(Int(size.width))×\(Int(size.height)) pt · \(Self.model)"
        c.sessionID = sessionID
        pending = CheckRecord(date: started ?? Date(), kind: kind, conditions: c, touch: results)
        commitPending(withoutTrace: false)
    }

    /// The touches first, then the result (TouchEvidence); if the touches cannot be saved, nothing is, and the person
    /// chooses: try again, or keep the result marked as missing its touches.
    private func commitPending(withoutTrace: Bool) {
        guard let record = pending else { return }
        phase = .saving
        if let failure = TouchEvidence.commit(record, trace: trace, withoutTrace: withoutTrace,
                                              saveTrace: { try TouchTraceStore.save($0, for: $1) },
                                              saveRecord: { store.saveCheck($0) }) {
            saveError = failure.localizedDescription
            phase = .saveFailed
            return
        }
        pending = nil
        onFinish(store.check(record.id) ?? record)
    }

    private var saveFailedView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 40)).foregroundStyle(Color.uxCautionMark)
                Text(tr("The touches could not be saved")).font(.mgTitle).foregroundStyle(Color.mgInk)
                Text(tr("Without them the result cannot be drawn or checked. Try again, or keep the result marked as missing its touches."))
                    .font(.body)
                if let saveError { Text(saveError).font(.footnote).foregroundStyle(.secondary) }
                Button { commitPending(withoutTrace: false) } label: {
                    Text(tr("Try again")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.uxFilled)
                Button { commitPending(withoutTrace: true) } label: {
                    Text(tr("Keep the result without the touches")).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .background(Color.mgPaper)
    }

    private func cancel() {
        countdown?.cancel()
        if tapRunning { taps.cancel(interruption: nil) }
        voice.stop()
        onFinish(nil)
    }

    /// The phone's model identifier (e.g. iPhone15,2): the same phone is used to compare results.
    static var model: String {
        var u = utsname()
        uname(&u)
        return withUnsafeBytes(of: &u.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
