// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Side by side when there is room, stacked when there is not (UX roadmap 1.2): instead of shrinking or truncating
// essential text (`.minimumScaleFactor`, `.lineLimit(1)`), a row of actions or a value with its status becomes a
// column at accessibility text sizes or in a narrow column (an iPad split view, a compact phone).

import SwiftUI

struct AdaptiveActionLayout<Content: View>: View {
    var spacing: CGFloat = UXSpace.m
    /// Each child as wide as the row (a pair of buttons) or as wide as its content (a value and a badge).
    var fillsWidth = false
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            column
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: fillsWidth ? .center : .firstTextBaseline, spacing: spacing) { content() }
                column
            }
        }
    }

    private var column: some View {
        VStack(alignment: fillsWidth ? .center : .leading, spacing: spacing) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
