// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// UIKit's scene types for Live/TVDisplay.swift's iOS 26 path (scene configurations, the TV's scene delegate and
// window), for Checks/linux/recorded-ui-typecheck.sh. Signatures follow the iOS 17 SDK; nothing here runs.
import Foundation
import SwiftUI

@MainActor open class UIResponder: NSObject {}
@MainActor open class UIViewController: UIResponder {
    open var view: UIView! { nil }
}
@MainActor open class UIScene: UIResponder {
    public struct ConnectionOptions {}
    public final class Session {}
}
@MainActor open class UIWindowScene: UIScene {}
public final class UISceneSession: NSObject {
    public struct Role: Hashable, Sendable {
        public static let windowApplication = Role(), windowExternalDisplayNonInteractive = Role()
    }
    public var role: Role { .windowApplication }
}
public final class UISceneConfiguration: NSObject {
    public init(name: String?, sessionRole: UISceneSession.Role) {}
    public var delegateClass: AnyClass?
}
@MainActor public protocol UISceneDelegate: AnyObject {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions)
    func sceneDidDisconnect(_ scene: UIScene)
}
@MainActor public protocol UIWindowSceneDelegate: UISceneDelegate {}
public protocol UIApplicationDelegate: AnyObject {}
extension UIWindow {
    public convenience init(windowScene: UIWindowScene) { self.init(frame: .zero) }
}
extension UIView {
    public var isHidden: Bool { get { false } set {} }
}
private var rootControllers: [ObjectIdentifier: UIViewController] = [:]
extension UIWindow {
    public var rootViewController: UIViewController? { get { nil } set {} }
    public var windowScene: UIWindowScene? { get { nil } set {} }
}
/// SwiftUI's in the SDK; here, where UIViewController is.
@MainActor open class UIHostingController<Content: View>: UIViewController {
    public init(rootView: Content) {}
}
