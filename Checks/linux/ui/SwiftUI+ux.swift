// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// More of the SwiftUI stand-in (compiled into the same module as SwiftUI.swift and SwiftUI+exercise.swift): what the
// shared UX components (MoveWell/App/UX) use — custom button styles, the enabled state, disclosure groups and scaled
// metrics — so they and the screens that use them can be TYPE-CHECKED on Linux. Signatures follow the iOS 17 SDK.
// Nothing here draws anything, and an Xcode build is still required.

// MARK: button styles
public struct ButtonStyleConfiguration {
    public struct Label: _Leaf {}
    public let label: ButtonStyleConfiguration.Label
    public let isPressed: Bool
    public let role: ButtonRole?
}
@MainActor @preconcurrency public protocol ButtonStyle {
    associatedtype Body: View
    typealias Configuration = ButtonStyleConfiguration
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
}
extension View {
    public func buttonStyle<S: ButtonStyle>(_ style: S) -> some View { _Modified<Self>() }
}

// MARK: environment
extension EnvironmentValues {
    public var isEnabled: Bool { true }
}
// Custom environment values (the function a screen belongs to: MoveWell/App/UX/UXTokens.swift, `uxArea`).
public protocol EnvironmentKey { associatedtype Value; static var defaultValue: Value { get } }
extension EnvironmentValues {
    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value { get { K.defaultValue } set {} }
}
extension View {
    public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some View { _Modified<Self>() }
    public func accessibilityLabel(_ label: Text) -> some View { _Modified<Self>() }
}
extension View {
    /// A tab's label in the tab bar (RootView's three tabs, each with its function's symbol).
    public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View { _Modified<Self>() }
}
extension Binding {
    /// A binding to a value that does not change (the Siri phrases in Settings are always shown).
    public static func constant(_ value: Value) -> Binding<Value> { Binding(get: { value }, set: { _ in }) }
}

// MARK: disclosure
public struct DisclosureGroup<Label: View, Content: View>: _Leaf {
    public init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {}
    public init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {}
}

// MARK: scaled metrics
@propertyWrapper public struct ScaledMetric<Value: BinaryFloatingPoint> {
    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle) {}
    public init(wrappedValue: Value) {}
    public var wrappedValue: Value { fatalError() }
}

// MARK: view modifiers (the reading fonts; a TV-aware screen's registration)
@MainActor @preconcurrency public protocol ViewModifier {
    associatedtype Body: View
    typealias Content = _ViewModifier_Content<Self>
    @ViewBuilder func body(content: Content) -> Body
}
public struct _ViewModifier_Content<Modifier: ViewModifier>: _Leaf {}
extension View {
    public func modifier<M: ViewModifier>(_ modifier: M) -> some View { _Modified<Self>() }
}

// MARK: scrolling to an anchor (the Exercise screen's Explore)
public struct ScrollViewProxy {
    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {}
}
public struct ScrollViewReader<Content: View>: _Leaf {
    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {}
}
public struct UnitPoint: Hashable, Sendable {
    public static let top = UnitPoint(), center = UnitPoint(), bottom = UnitPoint(), leading = UnitPoint(), trailing = UnitPoint()
}
extension View {
    @_disfavoredOverload public func accessibilityHint<S: StringProtocol>(_ hint: S) -> some View { _Modified<Self>() }
    public func monospacedDigit() -> some View { _Modified<Self>() }
}

// MARK: gradients and safe areas (the far-view camera screen)
public struct LinearGradient: ShapeStyle, _Leaf {
    public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {}
}
public enum SafeAreaRegions: Sendable { case all, container, keyboard }
extension View {
    public func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { _Modified<Self>() }
    public func allowsHitTesting(_ enabled: Bool) -> some View { _Modified<Self>() }
}
