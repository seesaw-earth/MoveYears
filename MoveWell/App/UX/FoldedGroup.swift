// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A group of entry points folded into one row (2026-11-28, the simpler pages): its name and one line on what is
// inside are always shown; a tap opens it in place. A native DisclosureGroup, so VoiceOver announces it as collapsed
// or expanded and it opens with a double tap. The caller keeps whether it is open (and may remember it), so a group
// someone uses often stays open.
//
// For lists of choices that are not needed every time — never for what a person must read before deciding (safety
// lines, what a recording keeps): those stay in the open (see ReadMoreSection).

import SwiftUI

struct FoldedGroup<Content: View>: View {
    let title: String
    /// One line on what is inside ("12 tests filmed with this iPhone").
    var supporting: String? = nil
    var systemImage: String? = nil
    @Binding var isOpen: Bool
    @ViewBuilder let content: () -> Content
    /// The function the screen belongs to: the symbol's chip and the disclosure arrow take its pigment.
    @Environment(\.uxArea) private var area

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: UXSpace.s) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, UXSpace.xs)
        } label: {
            HStack(spacing: 12) {
                if let systemImage { UXSymbolChip(systemImage: systemImage) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.uxText)
                    if let supporting {
                        Text(supporting)
                            .font(.subheadline)
                            .foregroundStyle(Color.uxSupportingText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(minHeight: 56, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .tint(area.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .uxRowCard()
    }
}
