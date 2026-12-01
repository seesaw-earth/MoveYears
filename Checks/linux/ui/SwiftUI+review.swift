// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// More of the SwiftUI stand-in (SwiftUI.swift), for the recorded exercises' review (Features/ExerciseReview: the
// movement card's curves and the trends' chart, both drawn on a Canvas): text resolved and drawn at an anchor, a task
// with an identity, a view compared before it redraws, a tap with its place, and VoiceOver's adjustable action. Same
// names, labels and defaults as SwiftUI's own; they do nothing here.
import Foundation

extension Text {
    public func foregroundColor(_ color: Color?) -> Text { self }
}
extension GraphicsContext {
    public struct ResolvedText {}
    public func resolve(_ text: Text) -> ResolvedText { ResolvedText() }
    public func draw(_ text: ResolvedText, at point: CGPoint, anchor: UnitPoint = .center) {}
}
public struct EquatableView<Content: Equatable & View>: _Leaf {
    public init(content: Content) {}
}
extension View where Self: Equatable {
    public func equatable() -> EquatableView<Self> { EquatableView(content: self) }
}
public enum CoordinateSpace: Sendable { case local, global }
public enum AccessibilityAdjustmentDirection: Sendable { case increment, decrement }
extension View {
    public func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated,
                                   _ action: @escaping @Sendable () async -> Void) -> some View { _Modified<Self>() }
    public func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace = .local,
                             perform action: @escaping (CGPoint) -> Void) -> some View { _Modified<Self>() }
    public func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void) -> some View { _Modified<Self>() }
}

// The menu picker (the measure chosen in the tests by date).
public struct MenuPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == MenuPickerStyle { public static var menu: MenuPickerStyle { .init() } }

// The export for the Mac (Features/Exchange): a determinate progress bar, the system's share sheet for a file URL,
// moving a file to a place chosen in Files, and a list row drawn to its edges.
public struct EdgeInsets: Equatable, Sendable {
    public var top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat
    public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        self.top = top; self.leading = leading; self.bottom = bottom; self.trailing = trailing
    }
    public init() { self.init(top: 0, leading: 0, bottom: 0, trailing: 0) }
}
extension ProgressView where Label == EmptyView, CurrentValueLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) {}
}
/// SwiftUI's ShareLink is generic over what it shares; the app shares a file URL with a label of its own.
public struct ShareLink<Label: View>: _Leaf {
    public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {}
}
extension View {
    public func listRowInsets(_ insets: EdgeInsets?) -> some View { _Modified<Self>() }
    public func listRowBackground<V: View>(_ view: V?) -> some View { _Modified<Self>() }
    public func fileMover(isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View { _Modified<Self>() }
}
// A link by its title (Settings' rows).
extension NavigationLink where Label == Text {
    public init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination) {}
}
