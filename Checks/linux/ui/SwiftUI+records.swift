// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// More of the SwiftUI stand-in, for the exercise records (Features/Exercise/ExerciseRecordsViews.swift and the
// summary): toggle and label styles, an accessibility representation, lazy grids, the stamp's spring and transition,
// and sensory feedback. Signatures follow the iOS 17 SDK; nothing here draws anything.

// MARK: toggle styles
public struct ToggleStyleConfiguration {
    public struct Label: _Leaf {}
    public let label: ToggleStyleConfiguration.Label
    @Binding public var isOn: Bool
}
@MainActor @preconcurrency public protocol ToggleStyle {
    associatedtype Body: View
    typealias Configuration = ToggleStyleConfiguration
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
}
extension View {
    public func toggleStyle<S: ToggleStyle>(_ style: S) -> some View { _Modified<Self>() }
}

// MARK: label styles
public struct LabelStyleConfiguration {
    public struct Title: _Leaf {}
    public struct Icon: _Leaf {}
    public let title: LabelStyleConfiguration.Title
    public let icon: LabelStyleConfiguration.Icon
}
@MainActor @preconcurrency public protocol LabelStyle {
    associatedtype Body: View
    typealias Configuration = LabelStyleConfiguration
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
}
extension View {
    public func labelStyle<S: LabelStyle>(_ style: S) -> some View { _Modified<Self>() }
    public func accessibilityRepresentation<V: View>(@ViewBuilder representation: () -> V) -> some View { _Modified<Self>() }
    public func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View { _Modified<Self>() }
}

// MARK: lazy grids
public struct GridItem: Sendable {
    public enum Size: Sendable {
        case fixed(CGFloat)
        case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
        case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
    }
    public init(_ size: GridItem.Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {}
}
public struct LazyVGrid<Content: View>: _Leaf {
    public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                @ViewBuilder content: () -> Content) {}
}

// MARK: the stamp landing
extension Animation {
    public static func spring(response: Double = 0.5, dampingFraction: Double = 0.825, blendDuration: TimeInterval = 0) -> Animation { Animation() }
}
extension AnyTransition {
    public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> AnyTransition { AnyTransition() }
    public static func asymmetric(insertion: AnyTransition, removal: AnyTransition) -> AnyTransition { AnyTransition() }
    public func combined(with other: AnyTransition) -> AnyTransition { self }
}

// MARK: sensory feedback
public struct SensoryFeedback: Equatable, Sendable {
    public static let success = SensoryFeedback(), warning = SensoryFeedback(), error = SensoryFeedback(),
                      selection = SensoryFeedback(), start = SensoryFeedback(), stop = SensoryFeedback()
}
