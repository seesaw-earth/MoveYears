// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Follow Along on a TV (TV, Casting and Remote Interaction plan, phase B). With a TV connected, the cover registers
// MoveWell's TV screen (`.tvAccessory(.exercise)`); the TV shows the figure large, the exercise, the demonstration
// under way or the rest's countdown and the last cue, and the phone becomes the remote.
//
// - One session, one clock, one voice: the TV reads the same FollowAlongSession the phone does. No timer of its own,
//   no second voice (the spoken cues go wherever iOS sends the sound: with AirPlay, to the TV).
// - One renderer: the TV's figure is the app's one exercise web view (ExerciseViewer), moved to the TV. The remote
//   shows no figure, so nothing competes for it; when the TV goes, the phone's screen takes it back.
// - Nothing personal on the TV: the exercise's name and its place in the session, never the routine's own title.
// - The remote's buttons are the phone screen's (the stage projection's actions), each press carrying the state and the
//   state revision it was shown for.
//   End is always there; "Use this phone's screen" gives the figure back to the phone. A TV coming or going pauses
//   the session (FollowAlongRunView), and nothing resumes by itself.

import SwiftUI

/// The TV: the figure on the left, the words on the right — the same parts and order as the phone's screen
/// (ExerciseStageInfo), sized for 2–4 m. It redraws from the stage projection; the countdown and the figure have their
/// own small views on the session's clock.
struct TVFollowAlongView: View {
    let session: FollowAlongSession
    @ObservedObject private var screen: ExerciseStageModel

    init(session: FollowAlongSession) {
        self.session = session
        _screen = ObservedObject(wrappedValue: session.screen)
    }

    var body: some View {
        let p = screen.presentation
        if p.isFinal {
            // The end, as a results board: the headline, what played, and that the day is stamped on the phone.
            ExerciseResultsBoard(results: ExerciseResults(session.engine), reading: .tv)
                .background(Color(white: 0.08).ignoresSafeArea())
        } else {
            playing(p)
        }
    }

    private func playing(_ p: ExerciseStagePresentation) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                figure(p).frame(width: geo.size.width * 0.56)
                // Read from across the room: the phase as a coloured band, the exercise, one big number, one line.
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 20) {
                        ExercisePhaseBand(presentation: p, reading: .tv)
                        if let progress = ExerciseStageWords.progress(p) {
                            Text(progress)
                                .font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(Color.uxSupportingText)
                        }
                    }
                    ExerciseFarWords(presentation: p, exercises: session.exercises, reading: .tv, surface: .tv) {
                        ExerciseFarRestClock(session: session, reading: .tv)
                    }
                    Spacer(minLength: 0)
                    if !p.isFinal {
                        Label(tr("The buttons are on the phone."), systemImage: "iphone")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(Color.uxSupportingText)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Color(white: 0.08).ignoresSafeArea())
    }

    private func figure(_ p: ExerciseStagePresentation) -> some View {
        FollowAlongFigureView(session: session, theme: "dark", textScale: 1.6)
            .overlay(alignment: .topLeading) {
                if p.nextExerciseID != nil {
                    Text(tr("Next"))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Color.uxOnExerciseSoft)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(Capsule().fill(Color.uxExerciseSoft))
                        .padding(24)
                }
            }
    }
}

/// The phone while the TV shows the session: big buttons, the state in words, no figure.
struct FollowAlongRemoteView: View {
    let session: FollowAlongSession
    @ObservedObject private var screen: ExerciseStageModel
    @Binding var confirmEnd: Bool
    @State private var tv = TVDisplay.shared

    init(session: FollowAlongSession, confirmEnd: Binding<Bool>) {
        self.session = session
        _screen = ObservedObject(wrappedValue: session.screen)
        _confirmEnd = confirmEnd
    }

    var body: some View {
        let p = screen.presentation
        GeometryReader { geo in
            remote(p, deck: ExerciseActionButtons.height(for: geo.size.height, reading: .stand))
        }
        .background(Color.mgPaper.ignoresSafeArea())
    }

    private func remote(_ p: ExerciseStagePresentation, deck: CGFloat) -> some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    status(p)
                    // Bigger than on the phone's own screen: the remote is used at arm's length, in passing.
                    ExerciseActionButtons(actions: p.actions, reading: .stand, height: deck) { session.dispatch($0) }
                    Picker(tr("Pace"), selection: Binding(get: { p.pace }, set: { session.setPace($0) })) {
                        Text(tr("Slower")).tag(FollowAlongPace.slower)
                        Text(tr("Normal")).tag(FollowAlongPace.normal)
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    Toggle(tr("Spoken cues"), isOn: Binding(get: { p.spokenCues }, set: { session.spokenCues = $0 }))
                        .frame(minHeight: 44)
                    Button { tv.usePhone() } label: {
                        Label(tr("Use this phone's screen"), systemImage: "iphone").frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) { confirmEnd = true } label: {
                        Label(tr("End the exercise session"), systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(20)
            }
        }
        .background(Color.mgPaper.ignoresSafeArea())
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "tv").font(.title2).foregroundStyle(Color.uxExercise).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("On the TV")).font(.headline)
                Text(session.title).font(.footnote).foregroundStyle(Color.uxSupportingText).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func status(_ p: ExerciseStagePresentation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let progress = ExerciseStageWords.progress(p) {
                Text(progress).font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
            }
            ExerciseStageInfo(presentation: p, exercises: session.exercises, reading: .handheld, surface: .remote) {
                ExerciseRestClock(session: session)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.uxExerciseSoft.opacity(0.5)))
    }
}

extension FollowAlongState {
    /// Resting, or paused during a rest (the figure shows the next exercise).
    var isResting: Bool {
        switch self {
        case .resting, .paused(_, resting: true): return true
        default: return false
        }
    }
}
