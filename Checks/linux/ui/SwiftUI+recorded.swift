// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// More of SwiftUI for the TV screens and the recorded exercise (Checks/linux/recorded-ui-typecheck.sh): Observation,
// custom environment keys, a few modifiers (the hosting controller is in UIKit+scenes.swift: it needs UIViewController). Signatures follow the iOS 17 SDK.
@_exported import Observation

// (EnvironmentKey, the keyed subscript, environment(_:_:) for a writable key path and accessibilityLabel(Text) are in
// SwiftUI+ux.swift since 2026-11-29: the functions' colours (UXArea) are an environment value every screen reads.)
extension View {
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some View { _Modified<Self>() }
    public func persistentSystemOverlays(_ visibility: Visibility) -> some View { _Modified<Self>() }
    public func statusBarHidden(_ hidden: Bool = true) -> some View { _Modified<Self>() }
}

// (ViewModifier is in SwiftUI+ux.swift, which every build with this file includes.)
extension View {
    public func environment<V>(_ keyPath: KeyPath<EnvironmentValues, V>, _ value: V) -> some View { _Modified<Self>() }
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View { _Modified<Self>() }
}
extension Animation {
    public static func smooth(duration: TimeInterval) -> Animation { Animation() }
}
extension UIColor { public static let black = UIColor(), white = UIColor() }

public struct _TrimmedShape<S: Shape>: Shape {
    public func path(in rect: CGRect) -> Path { Path() }
}
extension Shape {
    public func trim(from startFraction: CGFloat = 0, to endFraction: CGFloat = 1) -> _TrimmedShape<Self> { _TrimmedShape() }
}
extension View {
    public func scaleEffect(_ s: CGFloat) -> some View { _Modified<Self>() }
}
