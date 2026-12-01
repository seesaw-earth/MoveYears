// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Stand-ins for what the review screens of a test's video and of the album reach in the app's SwiftUI code
// (Checks/linux/review-ui-typecheck.sh): the theme's colours and card, and the review player's clock. Same names and
// labels as the app's own declarations. The models, the catalogue and the measures are the app's real files.
import SwiftUI
import UIKit

/// Theme.swift
extension Color {
    static let mgPaper = Color(light: 0xFBF8F4, dark: 0x161513)
    static let mgCard = Color(light: 0xF3ECE2, dark: 0x24221F)
    static let mgInk = Color(light: 0x3B332D, dark: 0xF3EDE6)
    static let mgSeries1 = Color(light: 0x2A78D6, dark: 0x3987E5)
    static let mgSeries2 = Color(light: 0xEB6834, dark: 0xD95926)
    init(light: UInt32, dark: UInt32) { self.init(UIColor()) }
    init(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) { self.init(UIColor()) }
}
extension View {
    func mgCard(padding: CGFloat = 14, radius: CGFloat = 16) -> some View { self }
}

/// Features/Review/ReviewPlayer.swift: the review player's clock.
@MainActor final class PlayerClock: ObservableObject {
    @Published var time: Double = 0
}
