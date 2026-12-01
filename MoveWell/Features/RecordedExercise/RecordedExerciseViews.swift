// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The recorded exercise's screens (RecordedExerciseSession), drawn from its projection (session.screen; UX roadmap 3.2,
// 3.3) with the same parts as Follow Along's (ExerciseStageViews.swift). The TV (or the phone's own screen on a stand
// without a TV): the figure large, the words, a persistent recording line ("REC" only once the camera confirmed the
// file, "Camera on" otherwise; saving, saved, not saved from the files), and at most two choices, left and right,
// chosen with a hand or by touch. While an exercise plays there are no choices: the TV says how to stop. The phone
// with a TV: a small status screen — the camera, the recording, what is happening — with Pause, the same two choices
// by touch, and End.
//
// What changes with every camera frame has its own small views, so the rest of the screen redraws only when the
// projection changes: the setup picture and its one correction (RecordedSetupPicture), and the hand's state and dwell
// ring (ZoneChoicesView). Nothing personal on the TV: no names, no results; the camera's picture only while getting
// into place.

import SwiftUI

/// The phone: the session's screen while it runs, then Follow Along's own summary.
struct RecordedExerciseRunView: View {
    /// Not observed here: the screens observe the projection.
    let follow: FollowAlongSession
    let plan: FollowAlongPlan
    @ObservedObject var notes: ExerciseNotes
    /// The person stamped the day in the summary (a weekly plan's session then counts for its week).
    var onStamped: () -> Void = {}
    let onClose: () -> Void
    @State private var session: RecordedExerciseSession?
    @State private var tv = TVDisplay.shared
    @State private var confirmEnd = false

    var body: some View {
        Group {
            if let session {
                RecordedSessionScreens(session: session, notes: notes, onStamped: onStamped, onClose: onClose, confirmEnd: $confirmEnd)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard session == nil else { return }
            let s = RecordedExerciseSession(follow: follow, plan: plan, store: LocalStore.shared)
            session = s
            tv.show(.recorded(s))
            s.start()
        }
        .onDisappear {
            session?.tearDown()
            follow.close()
            if let session { tv.clear(session) }
        }
        // A TV coming or going: pause, and wait for the person (as in Follow Along). The session — camera, recorder,
        // files — is this view's and stays as it is; only the screen showing it moves.
        .onChange(of: tv.connected) { _, _ in follow.interrupt() }
        .confirmationDialog(tr("End the exercise session?"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(tr("End the exercise session"), role: .destructive) { session?.close() }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("The videos already recorded are kept."))
        }
        .persistentSystemOverlays(.hidden)
    }
}

/// Which screen the phone shows, from the projection: the summary once the camera is off, the status screen while a TV
/// shows the session, or the session itself on the phone on its stand.
private struct RecordedSessionScreens: View {
    let session: RecordedExerciseSession
    @ObservedObject private var screen: ExerciseStageModel
    @ObservedObject var notes: ExerciseNotes
    var onStamped: () -> Void = {}
    let onClose: () -> Void
    @Binding var confirmEnd: Bool
    @State private var tv = TVDisplay.shared

    init(session: RecordedExerciseSession, notes: ExerciseNotes, onStamped: @escaping () -> Void = {}, onClose: @escaping () -> Void,
         confirmEnd: Binding<Bool>) {
        self.session = session
        _screen = ObservedObject(wrappedValue: session.screen)
        _notes = ObservedObject(wrappedValue: notes)
        self.onStamped = onStamped
        self.onClose = onClose
        _confirmEnd = confirmEnd
    }

    var body: some View {
        let p = screen.presentation
        if p.closed {
            FollowAlongSummaryView(session: session.follow, notes: notes,
                                   recording: p.recording ?? ExerciseRecordingStatus(live: .cameraOff), onStamped: onStamped, onClose: onClose)
        } else if tv.connected && tv.content.holds(session) {
            RecordedPhoneStatusView(session: session, confirmEnd: $confirmEnd)
        } else {
            // No TV: the phone's own screen, read from where the person exercises.
            TVRecordedExerciseView(session: session, reading: .stand)
                .environment(\.colorScheme, .dark)
                .overlay(alignment: .topTrailing) {
                    Button { confirmEnd = true } label: {
                        Image(systemName: "xmark").font(.title3.weight(.bold)).frame(width: 52, height: 52)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .padding(12)
                    .accessibilityLabel(tr("End the exercise session"))
                }
        }
    }
}

/// After the session, in the summary: what was filmed and what happens next — only what the files confirmed.
struct RecordedSummaryBanner: View {
    let status: ExerciseRecordingStatus?

    var body: some View {
        let saved = status?.saved ?? 0
        let failed = status?.failed ?? 0
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: failed > 0 ? "exclamationmark.triangle.fill" : "video.fill")
                .font(.title3.weight(.bold))
                .foregroundStyle(failed > 0 ? Color.uxCautionText : Color.uxOnExerciseSoft)
                .frame(width: 44, height: 44)
                .background(Circle().fill(failed > 0 ? Color.uxCautionSoft : Color.uxExerciseSoft))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(saved == 0
                     ? tr("No video was saved in this session.")
                     : AnalysisWords.sessionSummary(saved))
                    .font(.callout).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                if failed > 0 {
                    Text(tr("A video could not be saved. Its file is kept on this iPhone."))
                        .font(.callout).foregroundStyle(Color.uxCautionText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.uxRowFill))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.uxRowLine, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }
}

extension RecordedExerciseSession {
    /// A touch on a choice from a screen built from the projection: the choice, for the revision it was shown with.
    func dispatch(_ a: ExerciseActionDescriptor) {
        guard case .choice(let id, let revision) = a.token else { return }
        choose(id, shownRevision: revision)
    }
}

/// The phone with a TV: status, Pause, the choices by touch, End.
struct RecordedPhoneStatusView: View {
    let session: RecordedExerciseSession
    @ObservedObject private var screen: ExerciseStageModel
    @Binding var confirmEnd: Bool

    init(session: RecordedExerciseSession, confirmEnd: Binding<Bool>) {
        self.session = session
        _screen = ObservedObject(wrappedValue: session.screen)
        _confirmEnd = confirmEnd
    }

    var body: some View {
        let p = screen.presentation
        GeometryReader { geo in
            status(p, deck: ExerciseActionButtons.height(for: geo.size.height, reading: .stand))
        }
        .background(Color.mgPaper.ignoresSafeArea())
    }

    private func status(_ p: ExerciseStagePresentation, deck: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label(tr("On the TV"), systemImage: "tv").font(.title2.weight(.bold)).foregroundStyle(Color.uxExercise)
                if let r = p.recording { ExerciseRecordingLine(status: r, reading: .handheld, alignment: .leading) }
                ExerciseStageInfo(presentation: p, exercises: session.follow.exercises, reading: .handheld, surface: .remote) {
                    ExerciseRestClock(session: session.follow)
                }
                if let n = p.notice {
                    Text(n).font(.callout).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
                }
                if let problem = p.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(Color.uxCautionText).fixedSize(horizontal: false, vertical: true)
                }
                if p.phonePause {
                    Button { session.pauseFromPhone() } label: {
                        Label(tr("Pause"), systemImage: "pause.fill").font(.system(.title, design: .rounded).weight(.heavy))
                            .frame(maxWidth: .infinity, minHeight: deck)
                    }
                    .buttonStyle(ExerciseDeckButtonStyle(primary: true))
                }
                ExerciseActionButtons(actions: p.actions, reading: .stand, height: deck) { session.dispatch($0) }
                Button(role: .destructive) { confirmEnd = true } label: {
                    Label(tr("End the exercise session"), systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.bordered)
                Text(tr("Choosing on the TV: raise a hand a little, move it towards a choice and hold it there until the ring is full, then lower it."))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(Color.mgPaper.ignoresSafeArea())
    }
}

/// The TV (or the phone on its stand without a TV), read from two to four metres away (Bopstep's camera screens):
/// - getting into place: the camera fills the screen, the one thing to do across the top in big words (and said
///   aloud by the session), the two choices at the left and right edges with the body between them — where the hand
///   goes to choose them;
/// - the exercise: the phase as a coloured band, the figure, the exercise's name, one big number (the demonstration or
///   the rest), one short line, and the choices again at the edges when there are any.
/// The recording line is always in the top right corner.
struct TVRecordedExerciseView: View {
    let session: RecordedExerciseSession
    var reading: UXReading = .tv
    @ObservedObject private var screen: ExerciseStageModel

    init(session: RecordedExerciseSession, reading: UXReading = .tv) {
        self.session = session
        self.reading = reading
        _screen = ObservedObject(wrappedValue: session.screen)
    }

    private var tv: Bool { reading == .tv }

    var body: some View {
        let p = screen.presentation
        GeometryReader { geo in
            ZStack {
                Color(white: 0.08).ignoresSafeArea()
                if p.phase == .setup { setup(p, size: geo.size) } else { stage(p, size: geo.size) }
            }
        }
    }

    // MARK: getting into place

    private func setup(_ p: ExerciseStagePresentation, size: CGSize) -> some View {
        ZStack {
            RecordedCameraPicture(session: session)
                .ignoresSafeArea()
            // Darker at the top and the bottom, so the words and the choices read over any room.
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: tv ? 300 : 220)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .frame(height: tv ? 320 : 260)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            VStack(spacing: tv ? 18 : 12) {
                top(p)
                SetupAdviceBanner(presentation: p, reading: reading)
                Spacer(minLength: 0)
                ZoneChoicesView(session: session, actions: p.actions, stage: p.phase, reading: reading, screen: size)
            }
            .padding(tv ? 32 : 16)
        }
    }

    // MARK: the exercise

    @ViewBuilder private func stage(_ p: ExerciseStagePresentation, size: CGSize) -> some View {
        if p.isFinal {
            // The end: the results board, what the files confirmed, and where to stamp the day.
            ExerciseResultsBoard(results: ExerciseResults(session.follow.engine), reading: reading,
                                 recordingLine: ExerciseStageWords.farLine(p, surface: .tv))
        } else {
            moving(p, size: size)
        }
    }

    private func moving(_ p: ExerciseStagePresentation, size: CGSize) -> some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                top(p).padding(.horizontal, tv ? 32 : 16).padding(.top, tv ? 20 : 12)
                // The figure to follow and the person beside it, live, with their skeleton (the camera is filming
                // anyway): they see themselves move next to the figure.
                if wide {
                    HStack(spacing: tv ? 16 : 8) {
                        FollowAlongFigureView(session: session.follow, theme: "dark", textScale: 1.6)
                            .frame(width: geo.size.width * 0.36)
                        youPane.frame(width: geo.size.width * 0.27)
                        words(p).padding(.horizontal, tv ? 24 : 12).padding(.top, 16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else {
                    HStack(spacing: 6) {
                        FollowAlongFigureView(session: session.follow, theme: "dark", textScale: 1.6)
                        youPane.frame(width: geo.size.width * 0.48)
                    }
                    .frame(height: geo.size.height * 0.42)
                    words(p).padding(.horizontal, 16).padding(.top, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                ZoneChoicesView(session: session, actions: p.actions, stage: p.phase, reading: reading, screen: size)
                    .padding(.horizontal, tv ? 32 : 12)
                    .padding(.bottom, tv ? 24 : 12)
            }
        }
    }

    /// The person, live, as in a mirror, with "You" on it.
    private var youPane: some View {
        RecordedCameraPicture(session: session)
            .overlay(alignment: .topLeading) {
                Label(tr("You"), systemImage: "person.fill")
                    .font(.system(size: tv ? 26 : 16, weight: .bold))
                    .foregroundStyle(Color.uxOnExerciseSoft)
                    .padding(.horizontal, tv ? 14 : 10).padding(.vertical, tv ? 7 : 5)
                    .background(Capsule().fill(Color.uxExerciseSoft))
                    .padding(tv ? 14 : 8)
            }
            .clipShape(RoundedRectangle(cornerRadius: tv ? 28 : 18, style: .continuous))
    }

    private func top(_ p: ExerciseStagePresentation) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ExercisePhaseBand(presentation: p, reading: reading)
            if let progress = ExerciseStageWords.progress(p) {
                Text(progress)
                    .font(.system(size: tv ? 28 : 20, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Color.uxSupportingText)
                    .padding(.top, 8)
            }
            Spacer(minLength: 8)
            ExerciseRecordingLine(status: p.recording ?? ExerciseRecordingStatus(live: .cameraStarting), reading: reading)
                .foregroundStyle(Color.uxText)
                // Clear of the phone's own ✕ in its corner.
                .padding(.trailing, tv ? 0 : 56)
        }
    }

    private func words(_ p: ExerciseStagePresentation) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ExerciseFarWords(presentation: p, exercises: session.follow.exercises, reading: reading, surface: .tv) {
                ExerciseFarRestClock(session: session.follow, reading: reading)
            }
            if let n = p.notice {
                Label(n, systemImage: "video").font(.system(size: tv ? 26 : 20, weight: .medium))
                    .foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
            }
            if let problem = p.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: tv ? 30 : 22, weight: .bold))
                    .foregroundStyle(Color.uxCautionText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The camera's own picture while getting into place (LiveCameraView: every frame, at once), mirrored, with the
/// skeleton; the wrists glow while the hand control sees a raised hand. Its own view: it follows every analysed frame.
struct RecordedCameraPicture: View {
    @ObservedObject var session: RecordedExerciseSession

    var body: some View {
        let active: Bool = {
            switch session.interaction.phase {
            case .engaging, .engaged, .hovering: return true
            default: return false
            }
        }()
        LivePictureView(camera: session.camera, pose: session.pose, aspect: session.aspect, mirrored: true, handActive: active)
    }
}

/// The one thing to do while getting into place, across the top of the camera's picture: the setup's correction
/// (held still by the session, and said aloud), "waiting for the camera", "good", or the practice step.
struct SetupAdviceBanner: View {
    let presentation: ExerciseStagePresentation
    var reading: UXReading = .tv

    private enum Tone { case caution, good, plain }

    var body: some View {
        let p = presentation
        let (text, symbol, tone): (String, String, Tone) = {
            if case .practice = p.instruction {
                return (ExerciseStageWords.farLine(p, surface: .tv) ?? "", "hand.raised.fill", .plain)
            }
            switch p.setup {
            case .correction(let advice, let icon): return (advice, icon, .caution)
            case .good: return (ExerciseStageWords.goodFraming(upperBody: p.upperBody), "checkmark.circle.fill", .good)
            case .waiting: return (tr("Waiting for the camera…"), "video", .plain)
            case nil: return (ExerciseStageWords.farLine(p, surface: .tv) ?? "", "figure.stand", .plain)
            }
        }()
        let tv = reading == .tv
        VStack(alignment: .leading, spacing: 8) {
            if let title = ExerciseStageWords.farTitle(p, []) {
                Text(title).font(.system(size: tv ? 34 : 24, weight: .bold)).foregroundStyle(Color.uxText)
            }
            Label {
                Text(text).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            .font(.system(size: tv ? 52 : 34, weight: .heavy, design: .rounded))
            .foregroundStyle(tone == .caution ? Color.uxCautionText : (tone == .good ? Color.uxOnExerciseSoft : Color.uxText))
            if let n = p.notice {
                Text(n).font(.system(size: tv ? 30 : 22, weight: .semibold)).foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, tv ? 28 : 18)
        .padding(.vertical, tv ? 20 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(tone == .caution ? Color.uxCautionSoft : (tone == .good ? Color.uxExerciseSoft : Color.black.opacity(0.6))))
        .accessibilityElement(children: .combine)
    }
}

/// The two choices at the left and right edges of the screen — the side the hand moves to — with what the hand
/// control is doing between them, in words as well as the ring, never by colour alone. Its own view on the session:
/// the hand's state changes with every frame. The ring follows the dwell measured on the frames' own times
/// (PoseInteraction.progress); nothing is chosen because a drawing finished. Each card can also be tapped.
struct ZoneChoicesView: View {
    @ObservedObject var session: RecordedExerciseSession
    /// The projection's choices (with the revision they were shown for), and the screen's phase.
    let actions: [ExerciseActionDescriptor]
    let stage: ExerciseDisplayPhase
    var reading: UXReading = .tv

    /// The screen the pads sit on: they take a share of it (a quarter of the TV's width; on the phone on its stand,
    /// two fifths of the width and a fifth of the height each), never less than the old fixed sizes.
    var screen: CGSize? = nil

    private var tv: Bool { reading == .tv }
    private var padWidth: CGFloat {
        let w = screen?.width ?? 0
        return tv ? max(320, w * 0.24) : max(150, w * 0.42)
    }
    private var padHeight: CGFloat {
        let h = screen?.height ?? 0
        return tv ? max(210, h * 0.24) : max(150, h * 0.2)
    }

    var body: some View {
        let phase = session.interaction.phase
        let hovered: InteractionZone? = { if case .hovering(let z) = phase { return z } else { return nil } }()
        let hint = Self.hint(phase, choices: !actions.isEmpty, stage: stage)
        Group {
            if actions.isEmpty {
                if let hint { hintLabel(hint, phase).frame(maxWidth: .infinity) }
            } else if tv {
                HStack(alignment: .bottom, spacing: 24) {
                    card(.left, hovered: hovered).frame(width: padWidth)
                    if let hint { hintLabel(hint, phase).frame(maxWidth: .infinity) } else { Spacer() }
                    card(.right, hovered: hovered).frame(width: padWidth)
                }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        card(.left, hovered: hovered).frame(width: padWidth)
                        Spacer(minLength: 8)
                        card(.right, hovered: hovered).frame(width: padWidth)
                    }
                    if let hint { hintLabel(hint, phase) }
                }
            }
        }
    }

    private func hintLabel(_ text: String, _ phase: InteractionPhase) -> some View {
        Label {
            Text(text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: Self.symbol(phase)).accessibilityHidden(true)
        }
        .font(.system(size: tv ? 30 : 22, weight: .semibold))
        .foregroundStyle(Color.uxText)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func card(_ zone: InteractionZone, hovered: InteractionZone?) -> some View {
        if let a = actions.first(where: { $0.zone == zone }) {
            let on = hovered == zone
            let primary = a.emphasis == .primary
            Button { session.dispatch(a) } label: {
                VStack(spacing: tv ? 12 : 8) {
                    Image(systemName: a.symbol).font(.system(size: tv ? 54 : 38, weight: .bold)).accessibilityHidden(true)
                    Text(a.title)
                        .font(.system(size: tv ? 34 : 24, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(primary ? Color.uxOnAccent : Color.uxText)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: padHeight)
                .background(RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(primary ? Color.uxExercise : Color.white.opacity(0.16)))
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .stroke(Color.white.opacity(on ? 0.95 : 0.3), lineWidth: on ? 5 : 1.5)
                    if on {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .trim(from: 0, to: session.interaction.progress)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: tv ? 14 : 10, lineCap: .round))
                    }
                }
                .scaleEffect(on ? 1.06 : 1)
                .animation(.easeOut(duration: 0.15), value: on)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(a.title))
        } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: padHeight)
        }
    }

    /// What the hand control is doing, in words (the roadmap's table of interaction states). Nil while there is
    /// nothing to choose and nothing playing (the camera starting a file, the last video being saved).
    static func hint(_ phase: InteractionPhase, choices: Bool, stage: ExerciseDisplayPhase) -> String? {
        switch phase {
        case .disarmed:
            if choices { return tr("Raise a hand a little to choose.") }
            // How to stop is in the line above; here, that the hand does not navigate now.
            return stage == .moving ? tr("Choosing by hand is off while the exercise plays.") : nil
        case .frozen: return tr("Hand control paused: stay in the picture, on your own, or use the phone.")
        case .waitRelease: return tr("Lower your hand before choosing.")
        case .idle: return tr("Raise a hand a little to choose.")
        case .engaging, .engaged: return tr("Move the hand towards a choice and hold it there.")
        case .hovering: return tr("Hold it there…")
        }
    }

    static func symbol(_ phase: InteractionPhase) -> String {
        switch phase {
        case .disarmed: return "hand.raised.slash"
        case .frozen: return "person.2.slash"
        case .waitRelease: return "arrow.down"
        case .idle, .engaging, .engaged: return "hand.raised"
        case .hovering: return "hand.point.up.left"
        }
    }
}

/// The recording's state, always in the same place: "REC 0:16" only once the camera confirmed the file, otherwise
/// "Camera on · not recording"; below it, what the files confirmed (saving, saved and waiting for the analysis, not
/// saved).
struct ExerciseRecordingLine: View {
    let status: ExerciseRecordingStatus
    var reading: UXReading = .tv
    var alignment: HorizontalAlignment = .trailing

    var body: some View {
        VStack(alignment: alignment, spacing: 4) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack(spacing: 10) {
                    switch status.live {
                    case .recording(let since):
                        Circle().fill(Color.uxRecDot).frame(width: reading == .handheld ? 12 : 22, height: reading == .handheld ? 12 : 22)
                            .accessibilityHidden(true)
                        Text(verbatim: "REC " + ExerciseTime.clock(max(0, LivePipeline.hostNow - since))).monospacedDigit()
                    case .cameraOn:
                        Image(systemName: "video.fill").accessibilityHidden(true)
                        Text(tr("Camera on · not recording"))
                    case .cameraStarting:
                        Image(systemName: "video").accessibilityHidden(true)
                        Text(tr("Starting the camera…"))
                    case .cameraOff:
                        Image(systemName: "video.slash").accessibilityHidden(true)
                        Text(tr("Camera off"))
                    }
                }
                .font(reading == .handheld ? .subheadline.weight(.semibold) : .system(size: reading == .tv ? 28 : 22, weight: .bold))
                .accessibilityElement(children: .combine)
            }
            if let files = ExerciseStageWords.files(status) {
                Text(files)
                    .font(reading == .handheld ? .footnote : .system(size: reading == .tv ? 22 : 18, weight: .medium))
                    .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
