// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A stand-in for the part of UIKit the Exercise tab uses (the shared web view's host view, the app's notifications,
// VoiceOver) and the touchscreen tests' surface (touches), for Checks/linux/exercise-ui-typecheck.sh and
// touch-ui-typecheck.sh. UIColor comes from the SwiftUI stand-in. Signatures follow
// the iOS 17 SDK; nothing here runs.
@_exported import Foundation
import SwiftUI

extension UIColor { public static let clear = UIColor() }

@MainActor open class UIView: NSObject {
    public struct AutoresizingMask: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let flexibleWidth = AutoresizingMask(rawValue: 2), flexibleHeight = AutoresizingMask(rawValue: 16)
    }
    public init(frame: CGRect) {}
    public required init?(coder: NSCoder) {}
    public convenience override init() { self.init(frame: .zero) }
    open var frame: CGRect = .zero
    open var bounds: CGRect { .zero }
    open var window: UIWindow? { nil }
    open var superview: UIView? { nil }
    open var backgroundColor: UIColor?
    open var isOpaque = true
    open var autoresizingMask: AutoresizingMask = []
    open func addSubview(_ view: UIView) {}
    open func removeFromSuperview() {}
    open func didMoveToWindow() {}
    open func layoutSubviews() {}
    // Touches (UIResponder in the SDK; the touchscreen tests' surface overrides them).
    open var isMultipleTouchEnabled = false
    open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}
}
@MainActor open class UIWindow: UIView {}
@MainActor open class UITouch: NSObject {
    open var timestamp: TimeInterval { 0 }
    open func location(in view: UIView?) -> CGPoint { .zero }
}
@MainActor open class UIEvent: NSObject {
    open func coalescedTouches(for touch: UITouch) -> [UITouch]? { nil }
}
@MainActor open class UIScrollView: UIView {
    public enum ContentInsetAdjustmentBehavior: Sendable { case automatic, scrollableAxes, never, always }
    open var isScrollEnabled = true
    open var bounces = true
    open var contentInsetAdjustmentBehavior: ContentInsetAdjustmentBehavior = .automatic
}
@MainActor public final class UIApplication {
    public static let shared = UIApplication()
    public var isIdleTimerDisabled = false
    nonisolated public static let didBecomeActiveNotification = Notification.Name("UIApplicationDidBecomeActiveNotification")
    nonisolated public static let willResignActiveNotification = Notification.Name("UIApplicationWillResignActiveNotification")
    nonisolated public static let didEnterBackgroundNotification = Notification.Name("UIApplicationDidEnterBackgroundNotification")
    nonisolated public static let didReceiveMemoryWarningNotification = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")
}
public enum UIAccessibility {
    public struct Notification: Sendable { public static let announcement = Notification() }
    @MainActor public static var isVoiceOverRunning: Bool { false }
    @MainActor public static func post(notification: Notification, argument: Any?) {}
}
// Darwin's Foundation has these; Linux's does not.
extension Notification.Name { public static let NSProcessInfoPowerStateDidChange = Notification.Name("NSProcessInfoPowerStateDidChangeNotification") }
extension ProcessInfo { public var isLowPowerModeEnabled: Bool { false } }
