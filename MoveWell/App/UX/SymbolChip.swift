// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Two small pieces every list of entry points shares (2026-11-29, colour by function):
//
//   UXSymbolChip — a row's symbol on the soft fill of a function. By default the function of the screen it is on; a
//     row that leads to another function names it, so the chip's colour says where the tap goes (the Exercise page's
//     row to the movement trends wears Records' teal). The chip is decoration for VoiceOver: the row's words say what
//     it is, and a function is never told by its colour alone — each has its own symbol and its name.
//   uxRowCard() — the one card every entry row sits on outside a List: the row fill with a hairline, the same in the
//     three tabs. Before, a page mixed cream cards and white rows. (`mgCard()` in Theme.swift is the same card with
//     its padding.)
//   UXArea(tab:) — which function a root tab belongs to.

import SwiftUI

struct UXSymbolChip: View {
    let systemImage: String
    /// The function this row belongs or leads to; nil: the screen's own.
    var area: UXArea? = nil
    @Environment(\.uxArea) private var screenArea
    /// The chip grows with the text size, like the symbol in it.
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 40

    var body: some View {
        let a = area ?? screenArea
        Image(systemName: systemImage)
            .font(.title3)
            .foregroundStyle(a.ink)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: side * 0.3, style: .continuous).fill(a.soft))
            .accessibilityHidden(true)
    }
}

extension View {
    /// The card of an entry row outside a List: the row fill and a hairline (decoration: nothing is told by it).
    func uxRowCard(radius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.uxRowFill))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.uxRowLine, lineWidth: 1))
    }
}

extension UXArea {
    /// The function's name, as on its tab.
    var title: String {
        switch self {
        case .exercise: return tr("Exercise")
        case .checks: return tr("Checks")
        case .records: return tr("Records")
        }
    }

    /// The function a root tab belongs to (RootTabs' tags, also one an earlier version kept); Exercise otherwise.
    init(tab: String) {
        switch RootTabs.current(tab) {
        case RootTabs.checks: self = .checks
        case RootTabs.records: self = .records
        default: self = .exercise
        }
    }
}
