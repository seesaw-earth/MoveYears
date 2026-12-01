// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// What the sessions reach in UIKit, for the session simulation (Checks/linux/session-sim.sh).
@_exported import Foundation

@MainActor public final class UIApplication {
    public static let shared = UIApplication()
    public var isIdleTimerDisabled = false
    public nonisolated static let willResignActiveNotification = Notification.Name("UIApplicationWillResignActiveNotification")
}
public enum UIAccessibility {
    public struct Notification: Sendable { public static let announcement = Notification() }
    public static var isVoiceOverRunning: Bool { false }
    public static func post(notification: Notification, argument: Any?) {}
}
