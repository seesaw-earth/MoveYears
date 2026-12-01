// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Stand-ins for the app code the Exercise tab reaches but that is checked elsewhere or too heavy here (L10n with
// the string catalog, Theme with UIKit, the test guide, the TV screen, the voice), for
// Checks/linux/exercise-ui-typecheck.sh. Same names, types and labels as the app's own declarations.
import SwiftUI

func tr(_ key: String, _ args: Any...) -> String { key }

enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "", english = "en", chinese = "zh-Hans", spanish = "es"
    var id: String { rawValue }
    static let storageKey = "appLanguage"
    static var current: AppLanguage { .system }
    var resolved: AppLanguage { self == .system ? .english : self }
    var nativeName: String { rawValue }
    static func set(_ language: AppLanguage) {}
}
enum L10n {
    static var language: AppLanguage { .english }
    static var locale: Locale { Locale(identifier: "en") }
    static func number(_ x: Double, digits: Int = 2) -> String { "" }
    static func percent(_ fraction: Double) -> String { "" }
    static func date(_ d: Date, _ date: Date.FormatStyle.DateStyle = .abbreviated, time: Date.FormatStyle.TimeStyle = .omitted) -> String { "" }
    static func monthDay(_ d: Date) -> String { "" }
}

extension Color {
    static let mgPaper = Color(light: 0xFBF8F4, dark: 0x161513)
    static let mgCard = Color(light: 0xF3ECE2, dark: 0x24221F)
    static let mgInk = Color(light: 0x3B332D, dark: 0xF3EDE6)
    init(light: UInt32, dark: UInt32) { self.init(UIColor()) }
    init(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) { self.init(UIColor()) }
}
extension View {
    func mgListBackground() -> some View { self }
}
extension Font {
    static let mgNumber = Font.system(.title2, design: .rounded).weight(.semibold)
}

/// Features/Checks/TestGuideView.swift
enum TestGuide {
    static var language: String { "en" }
    static func textScale(_ size: DynamicTypeSize) -> Double { 1 }
}

/// Live/TVDisplay.swift (@Observable there)
@MainActor final class TVDisplay {
    static let shared = TVDisplay()
    private(set) var connected = false
}

/// Features/Checks/VoiceGuide.swift
@MainActor final class VoiceGuide: NSObject, ObservableObject {
    @Published private(set) var speaking = false
    static let enabledKey = "voiceGuidance"
    var respectsSetting = true
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    func say(_ text: String, slow: Bool = true, onStart: (() -> Void)? = nil, onFinish: (() -> Void)? = nil) {}
    func stop() {}
}
