// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise screen's parts, drawn from its projection (ExerciseStagePresentation) for the distance it is read from
// (UXReading: in the hand, on a stand, on a TV). Every screen of Follow Along and of the recorded exercise uses them,
// so the words, their order and the place of the actions are the same everywhere (UX roadmap 3.3):
//   ExerciseStageWords    — the projection in words (the app's localization, resolved when drawn)
//   ExerciseStageInfo     — position · phase · title · demonstration or rest countdown · next · instruction · last cue
//   ExerciseRestClock     — the countdown, its own small view on the session's clock (the rest of the screen does not
//                           redraw four times a second)
//   ExerciseActionButtons — the actions of the moment; a press goes to the session with the token it was shown with
//   FollowAlongFigureView — the one shared figure (ExerciseViewer), its own small view on the session
// (ExerciseRecordingLine, in RecordedExerciseViews.swift: REC only from the camera's confirmed start; saving, saved,
// failed from the files.)
// Instructions, buttons and numbers use SF; the essential words wrap rather than shrink.

import SwiftUI

/// Who reads the words: the phone's own screen, the TV (the phone is the remote), or the phone as the remote.
enum ExerciseStageSurface: Sendable { case phone, tv, remote }

@MainActor enum ExerciseStageWords {
    static func name(_ id: String?, _ exercises: [Exercise]) -> String {
        guard let id else { return "" }
        return exercises.first { $0.id == id }?.name.current ?? ""
    }

    static func position(_ p: ExerciseStagePresentation, _ exercises: [Exercise]) -> ExercisePosition? {
        guard let id = p.shownExerciseID else { return nil }
        return exercises.first { $0.id == id }?.position
    }

    /// "Exercise 2 of 5" (nil for a single exercise, or before the first).
    static func progress(_ p: ExerciseStagePresentation) -> String? {
        guard let i = p.shownIndex, p.total > 1, !p.isFinal, p.phase != .setup else { return nil }
        return tr("Exercise %1$lld of %2$lld", i + 1, p.total)
    }

    /// The small line above the title: what is happening.
    static func phaseLabel(_ p: ExerciseStagePresentation) -> String? {
        switch p.phase {
        case .ready: return tr("Get ready")
        case .paused: return tr("Paused")
        case .arming: return tr("Starting")
        default: return nil
        }
    }

    /// The title: the exercise, or the stage's own words.
    static func title(_ p: ExerciseStagePresentation, _ exercises: [Exercise]) -> String {
        switch p.phase {
        case .setup:
            switch p.instruction {
            case .framing: return tr("Get into the picture: the whole body, in front of the phone.")
            case .practice: return tr("Practise choosing with a hand")
            default: return ""
            }
        case .ready, .moving: return name(p.shownExerciseID, exercises)
        case .resting: return tr("Rest")
        case .paused:
            if case .paused(resting: true, _) = p.instruction { return tr("Rest") }
            return name(p.shownExerciseID, exercises)
        case .arming: return name(p.shownExerciseID, exercises)
        case .recordingProblem: return tr("The camera did not start recording.")
        case .saving: return tr("Saving the last video…")
        case .finished, .ended: return tr("That is the end of the session.")
        }
    }

    static func demonstration(_ p: ExerciseStagePresentation) -> String? {
        guard let d = p.demonstration, let n = p.demonstrations else { return nil }
        return tr("Demonstration %1$lld of %2$lld", d, n)
    }

    static func next(_ p: ExerciseStagePresentation, _ exercises: [Exercise]) -> String? {
        p.nextExerciseID.map { tr("Next: %@", name($0, exercises)) }
    }

    /// The one instruction, for where it is read.
    static func instruction(_ p: ExerciseStagePresentation, _ exercises: [Exercise], surface: ExerciseStageSurface) -> String? {
        switch p.instruction {
        case .none:
            return nil
        case .framing:
            return p.upperBody
                ? tr("Sit where you will exercise — at a table is fine — about a metre from the phone, so your head, shoulders and hands are in the picture. Choose with a hand: raise it a little, move it towards a choice, hold it until the ring is full, then lower it.")
                : tr("Stand or sit where you will exercise, about 2 metres from the phone, the TV behind it. Choose with a hand: raise it a little, move it towards a choice, hold it until the ring is full, then lower it.")
        case .practice(let step):
            return step == 1
                ? tr("Raise a hand a little, move it towards “Try it here” and hold it there until the ring is full. Then lower it.")
                : tr("Now the other side: move the hand towards “Now this side”, hold it there, then lower it.")
        case .getReady(let position, let recorded):
            let line = FollowAlongSession.setupLine(position)
            if recorded { return line }
            return line + " " + (surface == .tv ? tr("Press Begin on the phone when you are ready.") : tr("Tap Begin when you are ready."))
        case .follow(let recorded):
            return recorded
                ? tr("Follow the figure, slowly and in a range that feels comfortable. To stop: step out of the picture, or press Pause on the phone.")
                : tr("Follow the figure, slowly and in a range that feels comfortable.")
        case .rest(let recorded):
            if p.autoAdvance {
                // A continuous session: the countdown ends in the next exercise.
                if recorded { return tr("The next exercise starts by itself when the countdown ends. For more time, choose “+30 s rest”.") }
                return surface == .tv ? tr("The next exercise starts by itself when the countdown ends.")
                                      : tr("The next exercise starts by itself when the countdown ends. Pause at any time.")
            }
            if recorded { return tr("Take your time: nothing starts by itself.") }
            return surface == .tv ? nil : tr("Tap Next when you are ready, or wait for the rest to end.")
        case .paused(_, let recorded):
            if recorded { return tr("Nothing is recorded while paused.") }
            return surface == .tv ? tr("Paused. Resume on the phone when you are ready.") : tr("Paused. Tap Resume when you are ready.")
        case .arming:
            return tr("Lower your hand. The figure begins after the countdown.")
        case .recordFailed:
            return tr("Try again, or go on without filming this exercise.")
        case .saving:
            return nil
        case .finished(let recorded):
            guard recorded, let r = p.recording else { return surface == .tv ? tr("The summary is on the phone.") : nil }
            return recordingOutcome(r)
        }
    }

    /// What happened to the videos, only as the files confirmed it.
    static func recordingOutcome(_ r: ExerciseRecordingStatus) -> String {
        if r.failed > 0 { return tr("A video could not be saved. Its file is kept on this iPhone.") }
        if r.saving > 0 { return tr("Saving the video…") }
        if r.saved > 0 { return AnalysisWords.sessionVideosSaved }
        return tr("No video was recorded.")
    }

    /// The files' line under REC: saving, saved and waiting for their analysis, not saved.
    static func files(_ r: ExerciseRecordingStatus) -> String? {
        var parts: [String] = []
        if r.saving > 0 { parts.append(tr("Saving the video…")) }
        if r.saved > 0 { parts.append(AnalysisWords.filesSaved(r.saved)) }
        if r.failed > 0 { parts.append(r.failed == 1 ? tr("1 video not saved") : tr("%lld videos not saved", r.failed)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The words column of an exercise screen, in a fixed order, so nothing jumps between phases.
struct ExerciseStageInfo<Clock: View>: View {
    let presentation: ExerciseStagePresentation
    let exercises: [Exercise]
    var reading: UXReading = .handheld
    var surface: ExerciseStageSurface = .phone
    /// The rest countdown (ExerciseRestClock), drawn only when the projection says a rest is shown.
    @ViewBuilder let clock: () -> Clock

    var body: some View {
        let p = presentation
        VStack(alignment: .leading, spacing: reading == .handheld ? UXSpace.m : UXSpace.l) {
            if let position = ExerciseStageWords.position(p, exercises), !p.isFinal, p.phase != .setup {
                Label(position.title, systemImage: position.symbol)
                    .uxFont(.supporting, reading)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.uxExercise)
            }
            if let label = ExerciseStageWords.phaseLabel(p) {
                Text(label).uxFont(.instruction, reading).foregroundStyle(Color.uxText)
            }
            let title = ExerciseStageWords.title(p, exercises)
            if !title.isEmpty {
                Text(title)
                    .font(titleFont)
                    .foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let d = ExerciseStageWords.demonstration(p) {
                Text(d).uxFont(.instruction, reading).monospacedDigit().foregroundStyle(Color.uxText)
            }
            if let c = p.countdown {
                Text(verbatim: "\(c)").uxFont(.timer, reading).foregroundStyle(Color.uxText)
                    .accessibilityLabel(tr("Starting in %lld", c))
            }
            if p.showsRestClock { clock() }
            if let next = ExerciseStageWords.next(p, exercises) {
                Text(next).uxFont(.instruction, reading).foregroundStyle(Color.uxText).fixedSize(horizontal: false, vertical: true)
            }
            if let line = ExerciseStageWords.instruction(p, exercises, surface: surface) {
                Text(line).uxFont(.supporting, reading).foregroundStyle(Color.uxSupportingText).fixedSize(horizontal: false, vertical: true)
            }
            if !p.caption.isEmpty, !p.isFinal {
                Label {
                    Text(p.caption).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "text.bubble").accessibilityHidden(true)
                }
                .font(reading == .handheld ? .footnote : .system(size: (UXReading.tv == reading ? 24 : 20)))
                .foregroundStyle(Color.uxSupportingText)
                .accessibilityLabel(tr("Last cue: %@", p.caption))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The exercise's name is the biggest words on the screen.
    private var titleFont: Font {
        switch reading {
        case .handheld: return .title.weight(.bold)
        case .stand: return .system(size: 40, weight: .heavy, design: .rounded)
        case .tv: return .system(size: 56, weight: .heavy, design: .rounded)
        }
    }
}

/// The rest's countdown, from the session's clock: the only part of the screen that redraws while a rest runs down.
/// VoiceOver reads it when it reaches it; it is not announced every second.
struct ExerciseRestClock: View {
    @ObservedObject var session: FollowAlongSession
    var reading: UXReading = .handheld

    var body: some View {
        if let left = session.engine.restRemaining(at: session.now) {
            Text(ExerciseTime.clock(left))
                .uxFont(.timer, reading)
                .foregroundStyle(Color.uxText)
                .accessibilityLabel(tr("Rest left: %@", ExerciseTime.text(left)))
        }
    }
}

/// The actions of the moment. Each press goes to the session with the state, choice and revision it was shown with
/// (the descriptor's token); the session decides whether it still applies.
///
/// They are a control deck, sized from the screen rather than from the text: the primary action
/// full width and tall (`height`: a share of the screen's height, clamped), the others beside each other beneath it,
/// each a big tile with its symbol above its word — like a game controller's buttons, easy to hit in passing. Hand
/// choices (they have a side on the TV) keep their left-to-right order, side by side and equally big. At the largest
/// text sizes, or `stacked`, everything is one under the other.
struct ExerciseActionButtons: View {
    let actions: [ExerciseActionDescriptor]
    var reading: UXReading = .handheld
    /// One under the other, whatever fits.
    var stacked = false
    /// The primary button's height (nil: the reading profile's minimum). The others are about three quarters of it.
    var height: CGFloat? = nil
    let dispatch: (ExerciseActionDescriptor) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The deck's height for a screen of `screenHeight`: about a tenth of it in the hand, more on the remote.
    static func height(for screenHeight: CGFloat, reading: UXReading) -> CGFloat {
        switch reading {
        case .handheld: return min(104, max(68, screenHeight * 0.11))
        case .stand: return min(132, max(84, screenHeight * 0.14))
        case .tv: return reading.buttonMinHeight
        }
    }

    var body: some View {
        let h = height ?? reading.buttonMinHeight
        let small = max(UXSpace.minTarget + 16, (h * 0.74).rounded())
        let oneColumn = stacked || typeSize.isAccessibilitySize
        VStack(spacing: UXSpace.m) {
            if actions.contains(where: { $0.zone != nil }) {
                // Hand choices: their own order (left, then right), equally big.
                if oneColumn {
                    ForEach(actions) { tile($0, primary: $0.emphasis == .primary, height: h) }
                } else {
                    HStack(spacing: UXSpace.m) { ForEach(actions) { tile($0, primary: $0.emphasis == .primary, height: h) } }
                }
            } else {
                let others = actions.filter { $0.emphasis != .primary }
                ForEach(actions.filter { $0.emphasis == .primary }) { tile($0, primary: true, height: h) }
                if oneColumn || others.count > 3 {
                    ForEach(others) { tile($0, primary: false, height: small) }
                } else if !others.isEmpty {
                    HStack(spacing: UXSpace.m) { ForEach(others) { tile($0, primary: false, height: small) } }
                }
            }
        }
    }

    private func tile(_ a: ExerciseActionDescriptor, primary: Bool, height: CGFloat) -> some View {
        Button { dispatch(a) } label: {
            Group {
                if primary {
                    HStack(spacing: 12) {
                        Image(systemName: a.symbol).font(symbolFont(primary: true)).accessibilityHidden(true)
                        Text(a.title)
                    }
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: a.symbol).font(symbolFont(primary: false)).accessibilityHidden(true)
                        Text(a.title)
                    }
                }
            }
            .font(titleFont(primary: primary))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(ExerciseDeckButtonStyle(primary: primary))
        .disabled(!a.enabled)
    }

    private func titleFont(primary: Bool) -> Font {
        switch reading {
        case .handheld: return primary ? .system(.title2, design: .rounded).weight(.heavy) : .system(.headline, design: .rounded).weight(.bold)
        case .stand, .tv:
            let size = reading.points(.button) ?? 26
            return .system(size: primary ? size + 4 : size - 2, weight: primary ? .heavy : .bold, design: .rounded)
        }
    }

    private func symbolFont(primary: Bool) -> Font {
        switch reading {
        case .handheld: return primary ? .title2.weight(.heavy) : .title3.weight(.bold)
        case .stand, .tv:
            let size = reading.points(.button) ?? 26
            return .system(size: primary ? size + 4 : size, weight: .bold)
        }
    }
}

/// Where the session is, as a row of pips (one per exercise: done, this one, to come) — read at a glance, like a
/// game's stage dots; the words ("Exercise 2 of 5") are what VoiceOver reads. Nothing for a single exercise.
struct ExerciseProgressPips: View {
    let presentation: ExerciseStagePresentation
    var reading: UXReading = .handheld

    var body: some View {
        let p = presentation
        if let i = p.shownIndex, p.total > 1, p.total <= 24, !p.isFinal, p.phase != .setup {
            let h: CGFloat = reading == .tv ? 12 : (reading == .stand ? 9 : 6)
            HStack(spacing: reading == .handheld ? 4 : 8) {
                // Done: filled sage; this one: wide, filled ink; to come: outlined (every mark ≥ 3:1 on the page).
                ForEach(0..<p.total, id: \.self) { k in
                    Group {
                        if k > i {
                            Capsule().strokeBorder(Color.uxSupportingText, lineWidth: max(1.5, h / 4))
                        } else {
                            Capsule().fill(k < i ? Color.uxStampInk : Color.uxText)
                        }
                    }
                    .frame(height: k == i ? h * 1.5 : h)
                    .frame(maxWidth: k == i ? .infinity : nil)
                    .frame(minWidth: h * 2)
                }
            }
            .frame(maxWidth: reading == .tv ? 640 : .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ExerciseStageWords.progress(p) ?? "")
        }
    }
}

/// A deck tile: the primary filled in sage with its own label colour, the others a light tile with an outline; pressed,
/// a shade deeper and a touch smaller; disabled, still readable (Checks/contrast-check.py measures every pair).
struct ExerciseDeckButtonStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        ExerciseDeckButtonBody(label: configuration.label, pressed: configuration.isPressed, primary: primary)
    }
}

private struct ExerciseDeckButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let pressed: Bool
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: primary ? 24 : 20, style: .continuous)
        let fill: Color = !enabled ? .uxDisabledFill
            : primary ? (pressed ? .uxExercisePressed : .uxExercise)
            : (pressed ? .uxExerciseSoft : .uxRowFill)
        let text: Color = !enabled ? .uxDisabledText : primary ? .uxOnAccent : (pressed ? .uxOnExerciseSoft : .uxExercise)
        label
            .foregroundStyle(text)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(primary || !enabled ? Color.clear : Color.uxRowLine, lineWidth: 2))
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
    }
}

extension FollowAlongSession {
    /// A press from a screen built from the projection: the command, for the state and revision it was shown with.
    func dispatch(_ a: ExerciseActionDescriptor) {
        guard case .follow(let c, let shown, let revision) = a.token else { return }
        command(c, shown: shown, revision: revision)
    }
}

/// The shared figure for Follow Along: its own small view on the session, whose figure changes only at transitions
/// and at each demonstration (the page is told only then; ExerciseViewer).
/// If the figure cannot be shown, a session that is moving pauses: the instructions are not left on screen as if the
/// figure were playing (the placeholder offers Try again; the person resumes when they choose).
struct FollowAlongFigureView: View {
    @ObservedObject var session: FollowAlongSession
    var theme: String
    var textScale: Double
    @ObservedObject private var viewer = ExerciseViewer.shared

    var body: some View {
        ExerciseFigure(config: ExerciseViewerConfig(exercise: session.shown?.id ?? "", lang: TestGuide.language,
                                                    theme: theme, ts: textScale, mode: "follow"),
                       playback: session.figure,
                       name: session.shown?.name.current ?? "")
            .onChange(of: viewer.unavailable) { _, gone in
                if gone, case .playing = session.state { session.pause() }
            }
    }
}

// MARK: - Read from across the room (the TV, the phone on a stand)

/// Bopstep-style far view: what is happening as one coloured band (word + symbol + colour), the exercise's name, one
/// big number (the demonstration or the rest), and at most one short line. The long sentences stay on the phone in the
/// hand and in the spoken cues.
extension ExerciseStageWords {
    struct Band { let word: String; let symbol: String; let color: Color }

    static func band(_ p: ExerciseStagePresentation) -> Band {
        switch p.phase {
        case .setup:
            if case .practice = p.instruction { return Band(word: tr("Practice"), symbol: "hand.raised.fill", color: .uxPhaseNeutral) }
            return Band(word: tr("Get in place"), symbol: "figure.stand", color: .uxPhaseNeutral)
        case .ready: return Band(word: tr("Get ready"), symbol: "flag.fill", color: .uxPhaseReady)
        case .moving: return Band(word: tr("Follow along"), symbol: "figure.mind.and.body", color: .uxPhaseMoving)
        case .resting: return Band(word: tr("Rest"), symbol: "cup.and.saucer.fill", color: .uxPhaseResting)
        case .paused: return Band(word: tr("Paused"), symbol: "pause.fill", color: .uxPhasePaused)
        case .arming: return Band(word: tr("Starting"), symbol: "record.circle", color: .uxPhaseReady)
        case .recordingProblem: return Band(word: tr("Not recording"), symbol: "exclamationmark.triangle.fill", color: .uxPhaseProblem)
        case .saving: return Band(word: tr("Saving"), symbol: "square.and.arrow.down.fill", color: .uxPhaseNeutral)
        case .finished, .ended: return Band(word: tr("Done"), symbol: "checkmark", color: .uxPhaseNeutral)
        }
    }

    /// The biggest words: the exercise (during a rest: the next one), or what to do.
    static func farTitle(_ p: ExerciseStagePresentation, _ exercises: [Exercise]) -> String? {
        switch p.phase {
        case .setup:
            if case .practice = p.instruction { return tr("Practise choosing with a hand") }
            return nil
        case .ready, .moving: return name(p.shownExerciseID, exercises)
        case .resting: return next(p, exercises)
        case .paused:
            if case .paused(resting: true, _) = p.instruction { return next(p, exercises) }
            return name(p.shownExerciseID, exercises)
        case .arming: return name(p.shownExerciseID, exercises)
        case .recordingProblem: return tr("The camera did not start recording.")
        case .saving: return tr("Saving the last video…")
        case .finished, .ended: return tr("That is the end of the session.")
        }
    }

    /// One short line under it (nil: nothing more to say).
    static func farLine(_ p: ExerciseStagePresentation, surface: ExerciseStageSurface) -> String? {
        switch p.instruction {
        case .none, .saving: return nil
        case .framing:
            return p.upperBody ? tr("About a metre from the phone: head, shoulders and hands in the picture. A table is fine.")
                               : tr("About 2 metres from the phone, the whole body in the picture.")
        case .practice(let step):
            return step == 1 ? tr("Raise a hand, move it to “Try it here”, hold it there.") : tr("Now the other side: “Now this side”, hold it there.")
        case .getReady(let position, _): return FollowAlongSession.setupLine(position)
        case .follow(let recorded): return recorded ? tr("To stop: step out of the picture.") : tr("Slowly, in a range that feels comfortable.")
        case .rest(let recorded):
            if p.autoAdvance { return tr("It starts by itself after the countdown.") }
            return recorded ? tr("Take your time: nothing starts by itself.") : nil
        case .paused(_, let recorded):
            return recorded ? tr("Nothing is recorded while paused.") : tr("Paused. Resume on the phone when you are ready.")
        case .arming: return tr("Lower your hand. The figure begins after the countdown.")
        case .recordFailed: return tr("Try again, or go on without filming this exercise.")
        case .finished(let recorded):
            if recorded, let r = p.recording { return recordingOutcome(r) }
            return surface == .tv ? tr("The summary is on the phone.") : nil
        }
    }

    /// What "in place" means now: the whole body, or the upper body (seated neck and upper-body exercises).
    static func goodFraming(upperBody: Bool) -> String {
        upperBody ? tr("Good: your head, shoulders and hands are in the picture.") : tr("Good: the whole body is in the picture.")
    }

    /// The demonstration as two big numbers ("2 / 3").
    static func bigDemonstration(_ p: ExerciseStagePresentation) -> String? {
        guard let d = p.demonstration, let n = p.demonstrations else { return nil }
        return "\(d) / \(n)"
    }
}

/// The phase band: word and symbol on its colour, big enough to see from across the room.
struct ExercisePhaseBand: View {
    let presentation: ExerciseStagePresentation
    var reading: UXReading = .tv

    var body: some View {
        let b = ExerciseStageWords.band(presentation)
        let size: CGFloat = reading == .tv ? 34 : 26
        Label {
            Text(b.word).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: b.symbol).accessibilityHidden(true)
        }
        .font(.system(size: size, weight: .heavy, design: .rounded))
        .foregroundStyle(Color.uxOnPhase)
        .padding(.horizontal, size * 0.7)
        .padding(.vertical, size * 0.3)
        .background(Capsule().fill(b.color))
        .accessibilityElement(children: .combine)
    }
}

/// The words of the far view, in a fixed order: title, the big number (demonstration or rest), one short line.
struct ExerciseFarWords<Clock: View>: View {
    let presentation: ExerciseStagePresentation
    let exercises: [Exercise]
    var reading: UXReading = .tv
    var surface: ExerciseStageSurface = .tv
    @ViewBuilder let clock: () -> Clock

    var body: some View {
        let p = presentation
        let tv = reading == .tv
        VStack(alignment: .leading, spacing: tv ? 20 : 14) {
            if let title = ExerciseStageWords.farTitle(p, exercises), !title.isEmpty {
                Text(title)
                    .font(.system(size: tv ? 60 : 42, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let d = ExerciseStageWords.bigDemonstration(p) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: d)
                        .font(.system(size: tv ? 130 : 96, weight: .black, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Color.uxText)
                    if let line = ExerciseStageWords.demonstration(p) {
                        Text(line).font(.system(size: tv ? 28 : 22, weight: .semibold)).foregroundStyle(Color.uxSupportingText)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ExerciseStageWords.demonstration(p) ?? d)
            }
            if let c = p.countdown {
                Text(verbatim: "\(c)")
                    .font(.system(size: tv ? 150 : 110, weight: .black, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Color.uxText)
                    .accessibilityLabel(tr("Starting in %lld", c))
            }
            if p.showsRestClock {
                clock()
            }
            if let line = ExerciseStageWords.farLine(p, surface: surface) {
                Text(line)
                    .font(.system(size: tv ? 34 : 26, weight: .semibold))
                    .foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Every spoken cue is also on the screen.
            if !p.caption.isEmpty, !p.isFinal {
                Label {
                    Text(p.caption).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "text.bubble").accessibilityHidden(true)
                }
                .font(.system(size: tv ? 24 : 20))
                .foregroundStyle(Color.uxSupportingText)
                .accessibilityLabel(tr("Last cue: %@", p.caption))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The rest's countdown for the far view: the biggest thing on the screen.
struct ExerciseFarRestClock: View {
    @ObservedObject var session: FollowAlongSession
    var reading: UXReading = .tv

    var body: some View {
        if let left = session.engine.restRemaining(at: session.now) {
            Text(ExerciseTime.clock(left))
                .font(.system(size: reading == .tv ? 150 : 110, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.uxText)
                .accessibilityLabel(tr("Rest left: %@", ExerciseTime.text(left)))
        }
    }
}
