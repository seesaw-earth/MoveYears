// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The filled button style and the one prominent action of a screen (UX roadmap 1.2).
//
// UXFilledButtonStyle replaces `.borderedProminent` + `.tint(…)` where the fill is a function's pigment or the warm
// ink: the system style draws its label in white whatever the tint, which is about 3:1 on a dark-mode pigment and
// about 1.2:1 on dark-mode ink. Here the label takes the role's own foreground (uxOnAccent, uxOnInk), a disabled
// button stays readable, and a pressed one takes a deeper shade of its fill, which only raises the contrast. It is
// still a native Button: VoiceOver, the keyboard, the pointer and Dynamic Type work as before.
//
// The accent fill is the pigment of the function the screen belongs to (UXArea, read from the environment): vermilion
// on an Exercise screen, indigo on a Checks screen, teal on a Records screen. A screen says which it is with
// `.uxArea(_:)`; nothing is passed to the button.

import SwiftUI

/// What a filled control is filled with.
enum UXFillRole: Sendable {
    /// The pigment of the screen's function (UXArea): the primary action.
    case accent
    /// The warm ink: a strong neutral action (a test's Done or Stop, the welcome pages' Continue).
    case ink

    func fill(_ area: UXArea) -> Color {
        switch self {
        case .accent: return area.fill
        case .ink: return .uxInkFill
        }
    }

    /// The fill while pressed: a shade further from the label (opacity would lower the contrast).
    func pressedFill(_ area: UXArea) -> Color {
        switch self {
        case .accent: return area.pressedFill
        case .ink: return .uxInkFillPressed
        }
    }

    func onFill(_ area: UXArea) -> Color {
        switch self {
        case .accent: return area.onFill
        case .ink: return .uxOnInk
        }
    }
}

/// A filled, rounded button whose label colour is chosen for its fill (see the file comment).
struct UXFilledButtonStyle: ButtonStyle {
    var role: UXFillRole = .accent

    func makeBody(configuration: Configuration) -> some View {
        UXFilledButtonBody(label: configuration.label, pressed: configuration.isPressed, role: role)
    }
}

private struct UXFilledButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let pressed: Bool
    let role: UXFillRole
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The function the screen belongs to: its pigment is the accent fill.
    @Environment(\.uxArea) private var area

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        label
            .foregroundStyle(enabled ? role.onFill(area) : Color.uxDisabledText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minWidth: UXSpace.minTarget, minHeight: UXSpace.minTarget)
            .background(shape.fill(enabled ? (pressed ? role.pressedFill(area) : role.fill(area)) : Color.uxDisabledFill))
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
    }
}

extension ButtonStyle where Self == UXFilledButtonStyle {
    /// The fill of the screen's function, with its own label colour.
    static var uxFilled: UXFilledButtonStyle { UXFilledButtonStyle() }
    /// A fill role of your choice.
    static func uxFilled(_ role: UXFillRole) -> UXFilledButtonStyle { UXFilledButtonStyle(role: role) }
}

/// A screen's one prominent action: full width, a text label (and an optional symbol, hidden from VoiceOver), wrapping
/// rather than shrinking at large text sizes, at least `minHeight` tall.
struct PrimaryActionButton: View {
    let title: String
    var systemImage: String? = nil
    var role: UXFillRole = .accent
    var reading: UXReading = .handheld
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: UXSpace.s) {
                if let systemImage {
                    Image(systemName: systemImage).accessibilityHidden(true)
                }
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .uxFont(.button, reading)
            .frame(maxWidth: .infinity, minHeight: reading.buttonMinHeight - 16)
            .padding(.horizontal, UXSpace.xs)
        }
        .buttonStyle(.uxFilled(role))
    }
}
