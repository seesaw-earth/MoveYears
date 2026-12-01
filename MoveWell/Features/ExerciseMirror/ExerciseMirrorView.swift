// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The pane beside the figure in Follow Along: the person as in a mirror, with their skeleton (ExerciseMirror.swift has
// what it does and does not do). Its own view on the mirror: it redraws with each pose, the rest of the screen does not.

import SwiftUI

struct ExerciseMirrorView: View {
    @ObservedObject var mirror: ExerciseMirror

    var body: some View {
        ZStack {
            Color.black
            if mirror.denied {
                message("video.slash", tr("To see yourself here, allow the camera in Settings › MoveYears. Follow Along works without it."))
            } else {
                LivePictureView(camera: mirror.camera, pose: mirror.pose, aspect: mirror.aspect, mirrored: true)
                if !mirror.running {
                    ProgressView().tint(.white)
                } else if mirror.nobody {
                    message("iphone.gen3", tr("Stand the phone up facing you, a metre or two away, to see yourself here."))
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Label(tr("You"), systemImage: "person.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.uxOnExerciseSoft)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.uxExerciseSoft))
                .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mirror.denied ? tr("Camera not allowed") : tr("You, as in a mirror. Nothing is recorded."))
    }

    private func message(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title.weight(.semibold))
            Text(text).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.white)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.55))
    }
}
