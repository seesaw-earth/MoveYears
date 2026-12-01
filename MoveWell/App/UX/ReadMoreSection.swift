// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Progressive disclosure (UX roadmap 1.3): a one-line summary that is always shown, and the details on request in a
// native DisclosureGroup, so VoiceOver announces it as collapsed or expanded and it opens with a double tap.
//
// Not for what a person must read before deciding: first-time recording consent, safety instructions and material
// uncertainty stay at the point of decision, never folded away under "Read more".

import SwiftUI

struct ReadMoreSection<Details: View>: View {
    /// Always visible: what this is about, in one sentence.
    let summary: String
    /// The disclosure's own label; "Read more" when nil.
    var label: String? = nil
    @ViewBuilder let details: () -> Details
    @State private var expanded = false
    @Environment(\.uxArea) private var area

    var body: some View {
        VStack(alignment: .leading, spacing: UXSpace.s) {
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: UXSpace.s) { details() }
                    .font(.subheadline)
                    .foregroundStyle(Color.uxText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, UXSpace.xs)
            } label: {
                Text(label ?? tr("Read more"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(area.ink)
                    .frame(minHeight: UXSpace.minTarget, alignment: .leading)
            }
            .tint(area.ink)
        }
    }
}
