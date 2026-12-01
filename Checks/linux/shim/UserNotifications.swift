// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
@_exported import Foundation
public struct UNAuthorizationOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let alert = UNAuthorizationOptions(rawValue: 1)
    public static let sound = UNAuthorizationOptions(rawValue: 2)
}
public final class UNNotificationSound: @unchecked Sendable {
    public static let `default` = UNNotificationSound()
}
open class UNNotificationContent: @unchecked Sendable {
    public internal(set) var titleText = ""
    public internal(set) var bodyText = ""
    public init() {}
}
public final class UNMutableNotificationContent: UNNotificationContent, @unchecked Sendable {
    public var title: String { get { titleText } set { titleText = newValue } }
    public var body: String { get { bodyText } set { bodyText = newValue } }
    public var sound: UNNotificationSound?
    public override init() { super.init() }
}
open class UNNotificationTrigger: @unchecked Sendable {}
public final class UNNotificationRequest: @unchecked Sendable {
    public let identifier: String
    public let content: UNNotificationContent
    public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {
        self.identifier = identifier
        self.content = content
    }
}
/// Records what the app asks for; nothing is shown.
public final class UNUserNotificationCenter: @unchecked Sendable {
    private static let shared = UNUserNotificationCenter()
    public static func current() -> UNUserNotificationCenter { shared }
    /// Every request ever added, and the ones still delivered.
    public private(set) var history: [UNNotificationRequest] = []
    public private(set) var delivered: [UNNotificationRequest] = []
    public var grant = true
    public func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { grant }
    public func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: ((Error?) -> Void)? = nil) {
        history.append(request)
        delivered.append(request)
        completionHandler?(nil)
    }
    public func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        delivered.removeAll { identifiers.contains($0.identifier) }
    }
}
