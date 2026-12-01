// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI
import UIKit

/// MoveYears · 常动's surfaces and ink (2026-11-29): warm paper, a card a shade deeper, and ink. On them go the three
/// pigments that say which of the app's functions a screen belongs to — vermilion for Exercise, indigo for Checks, teal
/// for Records — and amber for what asks for attention. Those are the semantic roles in App/UX/UXTokens.swift; this
/// file holds only what every screen shares. Every colour adapts to dark mode.
///
/// The sage, blush and champagne gold that came from MoveGrow are gone: one accent could not say which function a
/// screen belongs to, and sage beside blush is a red-green pair. Checks/static-check.py keeps those names out.
extension Color {
    /// Screen background and card surface.
    static let mgPaper = Color(light: 0xFBF8F4, dark: 0x161513)
    static let mgCard = Color(light: 0xF3ECE2, dark: 0x24221F)
    /// Skeleton bones drawn over video: pale sage-mint stays visible on skin tones.
    static let mgSkeleton = Color(light: 0xBFE0AE, dark: 0xBFE0AE)
    /// Data series (left arm, right arm, left leg, right leg). The functions' pigments say where a screen belongs;
    /// data uses this validated categorical set:
    /// CVD ΔE ≥ 8 between neighbours in light and dark; right-side limbs are also
    /// dashed so identity never depends on colour alone.
    static let mgSeries1 = Color(light: 0x2A78D6, dark: 0x3987E5)
    static let mgSeries2 = Color(light: 0xEB6834, dark: 0xD95926)
    static let mgSeries3 = Color(light: 0x1BAF7A, dark: 0x199E70)
    static let mgSeries4 = Color(light: 0xEDA100, dark: 0xC98500)
    /// Warm near-black for display titles.
    static let mgInk = Color(light: 0x3B332D, dark: 0xF3EDE6)

    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    /// A colour with its Increase Contrast variants (Settings → Accessibility → Display & Text Size): the semantic
    /// roles in App/UX/UXTokens.swift.
    init(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) {
        self.init(UIColor { traits in
            let high = traits.accessibilityContrast == .high
            if traits.userInterfaceStyle == .dark { return UIColor(hex: high ? darkHigh : dark) }
            return UIColor(hex: high ? lightHigh : light)
        })
    }
}

extension ShapeStyle where Self == Color {
    static var mgPaper: Color { Color.mgPaper }
    static var mgCard: Color { Color.mgCard }
    static var mgInk: Color { Color.mgInk }
    static var mgSkeleton: Color { Color.mgSkeleton }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Type scale. Titles are the system's own face (SF, with PingFang for Chinese), so a line that mixes Latin letters,
/// digits and Chinese is one face — the serif reached only the Latin letters. Weight and size carry the hierarchy.
/// All styles are text-style based, so Dynamic Type keeps working.
///   display   — first-run title                  (Large Title, bold)
///   title     — sheet and card questions         (Title 2, bold)
///   section   — "Guided checks", "One test at a time" (Title 3, semibold)
///   headline  — card titles, buttons             (Headline)
///   body/sub  — explanations                     (Body / Subheadline)
///   note      — secondary help text (≥ 13 pt)    (Footnote)
///   tag       — counters, durations, badges      (Caption)
///   number    — big counts and stats             (Title 2, rounded)
extension Font {
    static let mgDisplay = Font.largeTitle.weight(.bold)
    static let mgTitle = Font.title2.weight(.bold)
    static let mgSection = Font.title3.weight(.semibold)
    static let mgNumber = Font.system(.title2, design: .rounded).weight(.semibold)
}

enum Theme {
    /// Navigation titles in warm ink, in the system's own face; call once at launch.
    static func applyAppearance() {
        let ink = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xF3EDE6) : UIColor(hex: 0x3B332D) }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.foregroundColor: ink]
        bar.titleTextAttributes = [.foregroundColor: ink]
    }
}

extension View {
    /// Warm paper background behind a List or Form instead of system grey.
    func mgListBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.mgPaper)
    }

    /// The rounded card used for grouped content outside Lists: the row fill with a hairline, so a card on a scrolling
    /// page is the same surface as a row in a List (2026-11-29; it was a cream a shade deeper than the page, beside
    /// white rows). `Color.mgCard` stays for small fills such as an unselected chip.
    func mgCard(padding: CGFloat = 14, radius: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .uxRowCard(radius: radius)
    }
}
