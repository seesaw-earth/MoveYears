// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Follow Along's screens, full screen over an exercise or a routine:
//
//   setup (what it is and how long; what to have ready and the safety lines; the choices — pace, spoken cues,
//   coaching, … — kept from last time and folded into one line; "I'm ready" always at the bottom)
//   → Get ready → the demonstrations → rest → … → the summary.
//
// - The figure, large, and one short instruction; the exercise's place in the session; seated or standing; the
//   demonstration under way (the animation's, never "repetition"); Pause / Resume, Skip, End always there, and Next
//   during a rest. Every spoken cue is also on the screen as text.
// - Phone upright: the figure above, the words and buttons below; on its side or on iPad: side by side. Text follows
//   the system size; buttons are at least 56 points high; nothing animates but the figure.
// - The summary says how long the animation played and what played of each exercise. Only the person marks what they
//   did ("Mark as done today"); an exercise that was skipped or stopped is not marked unless they turn it on.

import SwiftUI

/// Durations in the app's language ("45 s", "3 min 20 s") and the rest's countdown ("0:25").
enum ExerciseTime {
    static func text(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return tr("%lld s", s) }
        return s % 60 == 0 ? tr("%lld min", s / 60) : tr("%1$lld min %2$lld s", s / 60, s % 60)
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "About 3 min of movement · 1 min of rest".
    static func estimate(_ items: [FollowAlongItem], pace: FollowAlongPace) -> String {
        let e = FollowAlong.estimate(items, pace: pace)
        return e.rest > 0
            ? tr("About %1$@ of movement · %2$@ of rest", text(e.movement), text(e.rest))
            : tr("About %@ of movement", text(e.movement))
    }
}

/// The full-screen cover: the setup, then the session.
struct FollowAlongCover: View {
    @State var plan: FollowAlongPlan
    @ObservedObject var notes: ExerciseNotes
    /// The weekly plans: a plan's session is stamped there when the person stamps the day (nil: no plans to stamp).
    var plans: ExercisePlans? = nil
    let onClose: () -> Void
    @State private var session: FollowAlongSession?
    @AppStorage(FollowAlong.spokenKey) private var spoken = FollowAlong.spokenDefault

    var body: some View {
        Group {
            if let session, plan.recorded {
                // Filmed, with a TV as the screen and the hand as the remote: its own feature, apart from the library.
                RecordedExerciseRunView(follow: session, plan: plan, notes: notes, onStamped: stamped, onClose: onClose)
            } else if let session {
                FollowAlongRunView(session: session, notes: notes, onStamped: stamped, onClose: onClose)
            } else {
                FollowAlongSetupView(plan: $plan, spoken: $spoken, start: begin, cancel: onClose)
            }
        }
        .tint(Color.uxExercise)
        // One TV registration for the whole cover (setup, session, summary): the TV says what is coming during the
        // setup, then shows the figure (TVFollowAlongView) while the phone becomes the remote.
        .tvAccessory(.exercise)
    }

    /// The person stamped the day at the end: a plan's session counts for its week.
    private func stamped() {
        if let ref = plan.planSession { plans?.markDone(ref) }
    }

    private func begin() {
        if let id = plan.routineID { ExerciseLandingMarks.recordUsed(id) }
        let s = FollowAlongSession(title: plan.title, exercises: plan.exercises, items: plan.items, pace: plan.pace,
                                   continuous: plan.playsContinuously, coaching: ExerciseCoach.enabled)
        session = s
        s.begin()
    }
}

// MARK: - Setup

/// Which side of the phone will film, and so how to stand it (CaptureLens.swift): with no TV the front camera, the
/// screen towards the person; with a TV the back camera, the TV showing the words. Follows the TV until the session's
/// camera starts.
struct CameraSideNote: View {
    /// The recorded exercise: what has to be in the picture for these exercises (nil: the tests say it themselves).
    var framing: ExerciseFraming? = nil
    @State private var tv = TVDisplay.shared

    var body: some View {
        let front = CameraLensChooser.facing(selfFilming: true, tvConnected: tv.connected) == .front
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(front ? tr("The front camera films you") : tr("The back camera films you"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxText)
                Text(front ? tr("No TV is connected: stand the phone with its screen facing you, so you can see the picture and the words.")
                           : tr("A TV is connected: stand the phone with its back towards you; the TV shows the words."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
                if let framing {
                    Text(framing == .upperBody
                         ? tr("Upper-body exercises: you can sit at a table, about a metre from the phone, with your head, shoulders and hands in the picture.")
                         : tr("Your whole body needs to be in the picture, about 2 metres from the phone."))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.uxText).fixedSize(horizontal: false, vertical: true)
                }
            }
        } icon: {
            Image(systemName: front ? "iphone.gen3" : "tv").foregroundStyle(Color.uxExercise)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct FollowAlongSetupView: View {
    @Binding var plan: FollowAlongPlan
    @Binding var spoken: Bool
    let start: () -> Void
    let cancel: () -> Void
    /// Settings › Recorded exercise (experimental): offers the filmed mode here.
    @AppStorage("exercise.recorded.experimental") private var recordedOffered = false
    /// The live picture beside the figure (ExerciseMirror): on by default, nothing recorded.
    /// The coach's words (ExerciseCoach): how each movement goes, and a reminder now and then. On by default.
    @AppStorage(ExerciseCoach.settingKey) private var coach = true
    @AppStorage(ExerciseMirror.showKey) private var showMe = ExerciseMirror.showDefault
    /// How to play is kept from last time and folded away: one line says what is chosen, a tap opens the choices.
    @State private var optionsOpen = false
    /// A routine's or a session's exercises, folded away the same way.
    @State private var listOpen = false

    private var standing: Bool { plan.exercises.contains { $0.position == .standing } }
    private var seated: Bool { plan.exercises.contains { $0.position != .standing } }

    /// The simpler setup (2026-11-28): what it is and how long, what to have ready and when to stop, one line of
    /// choices — and "I'm ready" always on the screen, at the bottom, without scrolling.
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(plan.title).font(.title2.weight(.semibold))
                    Text(ExerciseTime.estimate(plan.items, pace: plan.pace)).foregroundStyle(.secondary)
                }
                Section {
                    if seated { line("chair", FollowAlongSession.setupLine(.seated)) }
                    if standing { line("figure.stand", FollowAlongSession.setupLine(.standing)) }
                    line("hand.raised", tr("Stop if you feel chest pain, dizziness, unusual breathlessness or new pain."))
                } header: {
                    Text(tr("Before you start"))
                } footer: {
                    Text(tr("Teaching animations: not clinically validated, not a prescription."))
                }
                if plan.recorded {
                    // Filming is on: where the phone goes and what is kept are said here, in the open.
                    Section {
                        CameraSideNote(framing: ExerciseFraming.of(plan.exercises))
                    } header: {
                        Text(tr("Experimental"))
                    } footer: {
                        Text(tr("The iPhone on a stand films you during each exercise, starting a few seconds before it begins, and keeps the videos on this iPhone; the rests are not filmed. A 3D movement analysis of the videos estimates how far you moved in each exercise (for example, how far the head turned); the estimates are experimental, and nothing is scored or sent to your doctor. You choose with a hand: raise it a little, move it towards a choice and hold it there, then lower it."))
                    }
                }
                Section {
                    DisclosureGroup(isExpanded: $optionsOpen) {
                        options
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Options"))
                            Text(optionsSummary).font(.footnote).foregroundStyle(Color.uxSupportingText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    if optionsOpen {
                        Text(plan.recorded || showMe
                             ? tr("A demonstration is one play of the animation; it does not count your movements. Every spoken cue is also shown on the screen.")
                             : tr("A demonstration is one play of the animation; it does not count your movements. Every spoken cue is also shown on the screen. Nothing is filmed."))
                    }
                }
                if plan.isRoutine {
                    Section {
                        DisclosureGroup(isExpanded: $listOpen) {
                            ForEach(Array(plan.exercises.enumerated()), id: \.offset) { i, e in
                                HStack(spacing: 12) {
                                    Image(systemName: e.position?.symbol ?? "figure.stand").foregroundStyle(Color.uxExercise)
                                        .frame(width: 28).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.name.current)
                                        Text(tr("%1$@ · demonstrations: %2$lld", e.position?.title ?? "", plan.cycles[i]))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        } label: {
                            Text(tr("Exercises: %lld", plan.exercises.count)).frame(minHeight: 44)
                        }
                    } footer: {
                        if listOpen {
                            Text(plan.planSession != nil ? tr("The list, the demonstrations and the rest are changed in the plan.")
                                                         : tr("The list, the demonstrations and the rest are changed in the routine."))
                        }
                    }
                }
            }
            // The one action, always in reach: no scrolling past the choices to find it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: start) {
                    Text(tr("I'm ready")).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.uxFilled)
                .disabled(plan.exercises.isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle(tr("Follow along"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { Perf.event("UX destination visible") }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel"), action: cancel) }
            }
        }
    }

    /// What is chosen, in one line: "Pace: normal · Spoken cues · Coaching · Keep going by itself · Show me".
    private var optionsSummary: String {
        var parts = [tr("Pace: %@", plan.pace == .slower ? tr("Slower") : tr("Normal"))]
        if spoken { parts.append(tr("Spoken cues")) }
        if coach { parts.append(tr("Coaching")) }
        if plan.playsContinuously { parts.append(tr("Keeps going")) }
        if plan.recorded { parts.append(tr("Filming on")) } else if showMe { parts.append(tr("Show me")) }
        return parts.joined(separator: " · ")
    }

    /// How to play: the same choices as before, kept from last time.
    @ViewBuilder private var options: some View {
        Picker(tr("Pace"), selection: $plan.pace) {
            Text(tr("Slower")).tag(FollowAlongPace.slower)
            Text(tr("Normal")).tag(FollowAlongPace.normal)
        }
        .pickerStyle(.segmented)
        .frame(minHeight: 44)
        if !plan.isRoutine, !plan.cycles.isEmpty {
            Stepper(value: $plan.cycles[0], in: 1...FollowAlong.maxCycles) {
                Text(tr("Demonstrations: %lld", plan.cycles[0]))
            }
            .frame(minHeight: 44)
        }
        Toggle(tr("Spoken cues"), isOn: $spoken).frame(minHeight: 44)
        Toggle(isOn: $coach) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Coaching"))
                Text(coach
                     ? tr("How each movement goes, and a reminder now and then while you follow. The same for everyone: the app does not watch or correct your movement.")
                     : tr("Only the exercise's name, Begin and the rest are announced."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
            }
        }
        .frame(minHeight: 44)
        if plan.exercises.count > 1 {
            // Several exercises in a row: one after the other by themselves, or each waiting for Begin.
            Toggle(isOn: Binding(get: { plan.continuous }, set: { on in
                plan.continuous = on
                UserDefaults.standard.set(on, forKey: FollowAlong.continuousKey)
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Keep going by itself"))
                    Text(plan.continuous
                         ? tr("After each rest the next exercise starts by itself. You can pause at any time.")
                         : tr("Every exercise waits until you choose Begin."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
            }
            .frame(minHeight: 44)
        }
        if !plan.recorded {
            Toggle(isOn: $showMe) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Show me beside the figure"))
                    Text(tr("The front camera, on this phone's screen. Nothing is recorded or kept."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
            }
            .frame(minHeight: 44)
        }
        if recordedOffered {
            Toggle(isOn: $plan.recorded) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Film me while I follow"))
                    Text(tr("Experimental. Turning it on shows where the phone goes and what is kept."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
            }
            .frame(minHeight: 44)
        }
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.uxExercise)
        }
    }
}

// MARK: - The session

struct FollowAlongRunView: View {
    /// Not observed: the screen redraws from the stage projection (published only when it changes); the countdown and
    /// the figure have their own small views on the session's clock.
    let session: FollowAlongSession
    @ObservedObject private var screen: ExerciseStageModel
    @ObservedObject var notes: ExerciseNotes
    /// The person stamped the day in the summary (a weekly plan's session then counts for its week).
    var onStamped: () -> Void = {}
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmEnd = false
    @State private var tv = TVDisplay.shared
    /// The person beside the figure (ExerciseMirror): the front camera on this phone's screen, nothing recorded.
    @StateObject private var mirror = ExerciseMirror()
    @AppStorage(ExerciseMirror.showKey) private var showMe = ExerciseMirror.showDefault

    init(session: FollowAlongSession, notes: ExerciseNotes, onStamped: @escaping () -> Void = {}, onClose: @escaping () -> Void) {
        self.session = session
        _screen = ObservedObject(wrappedValue: session.screen)
        _notes = ObservedObject(wrappedValue: notes)
        self.onStamped = onStamped
        self.onClose = onClose
    }

    /// The TV shows the figure and the words: the phone is the remote.
    private var onTV: Bool { tv.connected && tv.content.holds(session) }

    /// The live picture runs while this phone's screen shows the session and "Show me" is on: not as the TV's remote
    /// (the phone is in the hand then), not at the summary.
    private var mirrorWanted: Bool { showMe && !onTV && !screen.presentation.isFinal }

    private func updateMirror() {
        if mirrorWanted { mirror.start() } else { mirror.stop() }
    }

    var body: some View {
        let p = screen.presentation
        Group {
            if p.isFinal {
                FollowAlongSummaryView(session: session, notes: notes, onStamped: onStamped, onClose: onClose)
            } else if onTV {
                FollowAlongRemoteView(session: session, confirmEnd: $confirmEnd)
            } else {
                stageView(p)
            }
        }
        .onAppear {
            tv.show(.followAlong(session))
            updateMirror()
        }
        .onDisappear {
            mirror.stop()
            session.close()
            tv.clear(session)
        }
        .onChange(of: mirrorWanted) { _, _ in updateMirror() }
        // A TV coming or going: pause, and wait for the person.
        .onChange(of: tv.connected) { _, _ in session.interrupt() }
        .confirmationDialog(tr("End the exercise session?"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(tr("End the exercise session"), role: .destructive) { session.end() }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("The summary shows what played."))
        }
    }

    /// One layout for every phase: the top bar, the figure, the words, and the actions always at the bottom.
    private func stageView(_ p: ExerciseStagePresentation) -> some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height && geo.size.width >= 560
            let deck = ExerciseActionButtons.height(for: geo.size.height, reading: .handheld)
            let showing = showMe && !mirror.denied
            VStack(spacing: 0) {
                topBar(p)
                ExerciseProgressPips(presentation: p).padding(.horizontal, 16).padding(.bottom, 8)
                if wide {
                    HStack(spacing: 0) {
                        figure(p).frame(width: geo.size.width * (showing ? 0.36 : 0.56))
                        if showing {
                            ExerciseMirrorView(mirror: mirror).padding(8).frame(width: geo.size.width * 0.28)
                        }
                        Divider()
                        panel(p, deck: deck)
                    }
                } else {
                    // Side by side: the figure to follow and the person, each a tall pane (a portrait picture fits).
                    HStack(spacing: 0) {
                        figure(p)
                        if showing {
                            ExerciseMirrorView(mirror: mirror).padding(6).frame(width: geo.size.width * 0.48)
                        }
                    }
                    .frame(height: max(200, geo.size.height * (typeSize.isAccessibilitySize ? 0.32 : (showing ? 0.42 : 0.40))))
                    Divider()
                    panel(p, deck: deck)
                }
            }
        }
        .background(Color.mgPaper.ignoresSafeArea())
    }

    // MARK: parts

    private func topBar(_ p: ExerciseStagePresentation) -> some View {
        HStack(spacing: 8) {
            Button { confirmEnd = true } label: {
                Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel(tr("End the exercise session"))
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                Text(session.title).font(.headline).lineLimit(1)
                if let progress = ExerciseStageWords.progress(p) {
                    Text(progress).font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if tv.onPhone {
                // The person chose this phone's screen; the TV can have its own again.
                Button { tv.useTV() } label: {
                    Image(systemName: "tv").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel(tr("Show on the TV"))
            }
            Button { showMe.toggle() } label: {
                Image(systemName: showMe ? "person.crop.square.fill" : "person.crop.square")
                    .font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel(tr("Show me beside the figure"))
            .accessibilityValue(showMe ? tr("On") : tr("Off"))
            Button { session.spokenCues.toggle() } label: {
                Image(systemName: p.spokenCues ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel(tr("Spoken cues"))
            .accessibilityValue(p.spokenCues ? tr("On") : tr("Off"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private func figure(_ p: ExerciseStagePresentation) -> some View {
        FollowAlongFigureView(session: session, theme: colorScheme == .dark ? "dark" : "light", textScale: TestGuide.textScale(typeSize))
            .background(Color.mgPaper)
            .overlay(alignment: .topLeading) {
                // During a rest the figure shows the next exercise, and says so.
                if p.nextExerciseID != nil { badge(tr("Next")) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(figureLabel(p))
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.uxExerciseSoft))
            .foregroundStyle(Color.uxOnExerciseSoft)
            .padding(12)
    }

    private func figureLabel(_ p: ExerciseStagePresentation) -> String {
        let name = ExerciseStageWords.name(p.shownExerciseID, session.exercises)
        return p.phase == .moving ? tr("Demonstration figure: %@, playing", name) : tr("Demonstration figure: %@, still", name)
    }

    private func panel(_ p: ExerciseStagePresentation, deck: CGFloat) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ExerciseStageInfo(presentation: p, exercises: session.exercises, reading: .handheld, surface: .phone) {
                        ExerciseRestClock(session: session)
                    }
                    Picker(tr("Pace"), selection: Binding(get: { p.pace }, set: { session.setPace($0) })) {
                        Text(tr("Slower")).tag(FollowAlongPace.slower)
                        Text(tr("Normal")).tag(FollowAlongPace.normal)
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The buttons of the moment, always in the same place and big (about a tenth of the screen's height for
            // the primary); End is always in the top bar.
            ExerciseActionButtons(actions: p.actions, reading: .handheld, height: deck) { session.dispatch($0) }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(Color.mgPaper.overlay(alignment: .top) { Rectangle().fill(Color.uxRowLine).frame(height: 1) })
        }
    }
}

// MARK: - The summary

/// After the session, laid out like a game's results screen (ExerciseRecordsViews.swift): the day's stamp waiting at the
/// top, what played as big tiles, every exercise as a big row to tick, and one button at the bottom — the person's own
/// stamp. Only the person says what they did: the rows start ticked for the exercises that played to their end, and
/// nothing is kept until they stamp. Then the stamp lands on the day and the week's stamps show below.
struct FollowAlongSummaryView: View {
    @ObservedObject var session: FollowAlongSession
    @ObservedObject var notes: ExerciseNotes
    /// The recorded exercise: what the files confirmed (nil for ordinary Follow Along: nothing is filmed).
    var recording: ExerciseRecordingStatus? = nil
    /// The person stamped the day (a weekly plan's session then counts for its week).
    var onStamped: () -> Void = {}
    let onClose: () -> Void
    /// The exercises the person says they did (at first: those that played to their end).
    @State private var did: Set<Int>
    @State private var marked = false
    /// The exercise-by-exercise list is folded away until the person asks to change what counts as done.
    @State private var editing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The list is open when asked for, and when nothing is turned on (there is then nothing to stamp without it).
    private var listOpen: Bool { !marked && (editing || did.isEmpty) }

    init(session: FollowAlongSession, notes: ExerciseNotes, recording: ExerciseRecordingStatus? = nil,
         onStamped: @escaping () -> Void = {}, onClose: @escaping () -> Void) {
        _session = ObservedObject(wrappedValue: session)
        _notes = ObservedObject(wrappedValue: notes)
        self.recording = recording
        self.onStamped = onStamped
        self.onClose = onClose
        _did = State(initialValue: Set(session.engine.outcomes.indices.filter { session.engine.outcomes[$0].finished }))
    }

    var body: some View {
        let results = ExerciseResults(session.engine)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UXSpace.l) {
                    hero(results)
                    VStack(alignment: .leading, spacing: UXSpace.s) {
                        ExerciseResultTiles(tiles: ExerciseResultTiles.summary(results, stampedThisWeek: notes.stampedDaysThisWeek()))
                        Text(tr("How long the demonstrations played on the screen, not a measure of your activity."))
                            .font(.footnote).foregroundStyle(Color.uxSupportingText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let recording { RecordedSummaryBanner(status: recording) }
                    VStack(alignment: .leading, spacing: UXSpace.xs) {
                        Text(tr("I did this")).font(.system(.title2, design: .rounded).weight(.heavy)).foregroundStyle(Color.uxText)
                        // Folded: how many count as done (at first, those that played to their end). Open: each one.
                        Text(listOpen
                             ? tr("Only you can say what you did: turn on the exercises you did. They are kept as done today on this iPhone, and nowhere else.")
                             : tr("Counted as done: %1$lld of %2$lld exercises. Only you can say what you did.", did.count, session.exercises.count))
                            .font(.footnote).foregroundStyle(Color.uxSupportingText)
                            .fixedSize(horizontal: false, vertical: true)
                        if !marked, !did.isEmpty {
                            Button { editing.toggle() } label: {
                                Label(editing ? tr("Hide the list") : tr("Change what I did"),
                                      systemImage: editing ? "chevron.up" : "chevron.down")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .padding(.top, UXSpace.s)
                    if listOpen {
                        VStack(spacing: 10) {
                            ForEach(session.exercises.indices, id: \.self) { i in
                                let on = did.contains(i)
                                Toggle(isOn: Binding(get: { did.contains(i) }, set: { on in if on { did.insert(i) } else { did.remove(i) } })) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(session.exercises[i].name.current)
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(on ? Color.uxOnExerciseSoft : Color.uxText)
                                        Text(status(i)).font(.subheadline)
                                            .foregroundStyle(on ? Color.uxOnExerciseSoft : Color.uxSupportingText)
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                }
                                .toggleStyle(ExerciseDoneToggleStyle())
                                .disabled(marked)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color.mgPaper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Close"), action: onClose) }
            }
            .sensoryFeedback(.success, trigger: marked)
        }
    }

    /// The day's stamp — dashed and waiting, then the person's own, landing — the headline, the routine and the date.
    private func hero(_ results: ExerciseResults) -> some View {
        let today = Date()
        let day = Calendar.current.component(.day, from: today)
        return VStack(spacing: UXSpace.s) {
            ZStack {
                if marked {
                    ExerciseStamp(day: day, stamped: true, size: 132, tilt: ExerciseStampMonth.tilt(ExerciseNotes.dayKey(today)), check: true)
                        .transition(.asymmetric(insertion: .scale(scale: 1.7).combined(with: .opacity), removal: .opacity))
                } else {
                    ExerciseStamp(day: day, stamped: false, size: 132)
                }
            }
            .frame(height: 140)
            Text(marked ? tr("Today's stamp is on") : results.title)
                .font(.system(.largeTitle, design: .rounded).weight(.black))
                .foregroundStyle(Color.uxText)
                .multilineTextAlignment(.center)
            Text(session.title).font(.title3.weight(.bold)).foregroundStyle(Color.uxText)
                .multilineTextAlignment(.center)
            Text(today.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.wide).day().month(.wide)))
                .font(.subheadline).foregroundStyle(Color.uxSupportingText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, UXSpace.s)
        .accessibilityElement(children: .combine)
    }

    /// One button: the person's own stamp. After it, the week's stamps and one button to leave.
    private var bottomBar: some View {
        VStack(spacing: 10) {
            if marked {
                ExerciseWeekStamps(days: notes.week())
                    .transition(.opacity)
                // Stamped: one large way out (the bar's Close stays for leaving without a stamp).
                Button(action: onClose) {
                    Text(tr("Done")).font(.title3.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.uxFilled)
            } else {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.55)) {
                        notes.markDone(did.sorted().map { session.exercises[$0].id })
                        marked = true
                        onStamped()
                    }
                } label: {
                    Label(tr("Stamp today"), systemImage: "seal.fill")
                        .font(.title3.weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
                .buttonStyle(.uxFilled)
                .disabled(did.isEmpty)
                if did.isEmpty {
                    Text(tr("Turn on at least one exercise you did to stamp the day."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color.mgPaper.overlay(alignment: .top) { Rectangle().fill(Color.uxRowLine).frame(height: 1) })
    }

    private func status(_ i: Int) -> String {
        let o = session.engine.outcomes[i]
        let n = session.engine.items[i].cycles
        if o.finished { return tr("Demonstrations played: %1$lld of %2$lld", n, n) }
        if o.skipped && !o.started { return tr("Skipped") }
        if o.skipped { return tr("Skipped · demonstrations played: %1$lld of %2$lld", o.demonstrationsPlayed, n) }
        if o.started { return tr("Stopped · demonstrations played: %1$lld of %2$lld", o.demonstrationsPlayed, n) }
        return tr("Not reached")
    }
}
