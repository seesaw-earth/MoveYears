// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// More of the SwiftUI stand-in (compiled into the same module as SwiftUI.swift and SwiftUI+exercise.swift): what the
// touchscreen tests' screen uses besides (Features/Checks/TouchTestView.swift), for
// Checks/linux/touch-ui-typecheck.sh. Signatures follow the iOS 17 SDK; nothing here draws anything.

@propertyWrapper public struct EnvironmentObject<ObjectType: ObservableObject> {
    public init() {}
    public var wrappedValue: ObjectType { fatalError() }
    public var projectedValue: ObservedObject<ObjectType>.Wrapper { fatalError() }
}

public enum ScenePhase: Comparable, Hashable, Sendable { case background, inactive, active }
extension EnvironmentValues {
    public var scenePhase: ScenePhase { .active }
}

public struct PeriodicTimelineSchedule: TimelineSchedule {
    public init(from startDate: Date, by interval: TimeInterval) {}
}
extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    public static func periodic(from startDate: Date, by interval: TimeInterval) -> PeriodicTimelineSchedule { .init(from: startDate, by: interval) }
}

extension Color {
    public static let gray = Color(UIColor())
}

extension View {
    public func environmentObject<T: ObservableObject>(_ object: T) -> some View { _Modified<Self>() }
    public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View { _Modified<Self>() }
    public func labelsHidden() -> some View { _Modified<Self>() }
    public func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { _Modified<Self>() }
    public func sheet<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                          @ViewBuilder content: @escaping (Item) -> Content) -> some View { _Modified<Self>() }
}
