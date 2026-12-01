// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A heading with its value or status and one supporting sentence, and the status badge that goes beside a number
// (UX roadmap 1.1/1.2). A status is words and a symbol, never colour alone; VoiceOver reads the row as one element in
// reading order: heading, value, status, sentence.

import SwiftUI

/// A short status shown beside a value: "Needs review", "Stopped — no value", "Experimental".
struct UXStatus: Equatable, Sendable {
    enum Tone: Sendable { case neutral, caution, accent }
    let text: String
    let systemImage: String
    var tone: Tone = .neutral

    /// The accent tone takes the soft fill of the function the screen belongs to.
    func foreground(_ area: UXArea) -> Color {
        switch tone {
        case .neutral: return .uxSupportingText
        case .caution: return .uxCautionText
        case .accent: return area.onSoft
        }
    }

    func background(_ area: UXArea) -> Color {
        switch tone {
        case .neutral: return .uxDisabledFill
        case .caution: return .uxCautionSoft
        case .accent: return area.soft
        }
    }
}

/// The status as a small badge: symbol and words on a soft fill. It wraps at large text sizes.
struct UXStatusBadge: View {
    let status: UXStatus
    @Environment(\.uxArea) private var area

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: UXSpace.xs) {
            Image(systemName: status.systemImage).accessibilityHidden(true)
            Text(status.text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(status.foreground(area))
        .padding(.horizontal, UXSpace.s)
        .padding(.vertical, UXSpace.xs)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(status.background(area)))
    }
}

/// Heading, then value and status side by side (stacked at large text sizes), then one supporting sentence.
struct ActionSummaryRow: View {
    let heading: String
    var value: String? = nil
    var status: UXStatus? = nil
    var supporting: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: UXSpace.xs) {
            Text(heading)
                .font(.headline)
                .foregroundStyle(Color.uxText)
                .fixedSize(horizontal: false, vertical: true)
            if value != nil || status != nil {
                AdaptiveActionLayout(spacing: UXSpace.s) {
                    if let value {
                        Text(value)
                            .font(.mgNumber)
                            .foregroundStyle(Color.uxText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let status { UXStatusBadge(status: status) }
                }
            }
            if let supporting {
                Text(supporting)
                    .font(.subheadline)
                    .foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
