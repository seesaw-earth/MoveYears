// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// What MoveWell/App/Voice/AppShortcuts.swift needs of the app and of UIKit, as small stand-ins
// (Checks/linux/voice-typecheck.sh): the album's two facts, the first-run key, `tr`, the theme's surfaces, and the
// windows asked whether something is presented.
import Foundation
import SwiftUI
import UIKit

func tr(_ key: String, _ args: Any...) -> String { key }

struct Person {}
struct Album { var person: Person? }
@MainActor final class LocalStore {
    static let shared = LocalStore()
    var album = Album()
    var recoveryRequired = false
}
enum Onboarding { static let exerciseFirstKey = "onboardingExerciseFirst" }

extension Color {
    static let mgPaper = Color(light: 0xFBF8F4, dark: 0x161513)
    init(light: UInt32, dark: UInt32) { self.init(UIColor()) }
    init(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) { self.init(UIColor()) }
}

// UIKit: the scenes and what a window's root presents (signatures of the iOS 17 SDK).
extension UIApplication { public var connectedScenes: Set<UIScene> { [] } }
extension UIScene { public var session: UISceneSession { UISceneSession() } }
extension UIWindowScene { public var windows: [UIWindow] { [] } }
extension UIViewController { public var presentedViewController: UIViewController? { nil } }
