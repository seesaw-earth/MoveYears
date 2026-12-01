// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A stand-in for the part of App Intents that MoveWell/App/Voice/AppShortcuts.swift uses, so that file can be
// TYPE-CHECKED on Linux (Checks/linux/voice-typecheck.sh): the intents, the two enums a person can name, the App
// Shortcuts with their phrases, what Siri says on a refusal, and the phrases shown in Settings. The declarations follow
// Apple's documentation for the iOS 17 SDK (and, for `supportedModes`, iOS 26); they are written from it, not from the
// SDK, so this catches a wrong label, type or name on OUR side — a build in Xcode is still what proves the file.
// Nothing here runs.
import Foundation
import SwiftUI

// Foundation's on Apple platforms; Linux's has neither.
public struct LocalizedStringResource: ExpressibleByStringInterpolation, Hashable, Sendable {
    public init(stringLiteral value: String) {}
    public init(_ key: String) {}
}
public protocol CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { get }
}

public struct IntentDescription: ExpressibleByStringLiteral, Sendable {
    public init(_ descriptionText: LocalizedStringResource, categoryName: LocalizedStringResource? = nil, searchKeywords: [LocalizedStringResource] = []) {}
    public init(stringLiteral value: String) {}
}
public struct IntentDialog: ExpressibleByStringInterpolation, Sendable {
    public init(_ resource: LocalizedStringResource) {}
    public init(stringLiteral value: String) {}
}
public struct TypeDisplayRepresentation: ExpressibleByStringLiteral, Sendable {
    public init(name: LocalizedStringResource) {}
    public init(stringLiteral value: String) {}
}
public struct DisplayRepresentation: ExpressibleByStringInterpolation, Sendable {
    public init(title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil) {}
    public init(stringLiteral value: String) {}
}

public protocol IntentResult: Sendable {}
public struct IntentResultContainer<Value, Dialog>: IntentResult {}
extension IntentResult where Self == IntentResultContainer<Never, Never> {
    public static func result() -> IntentResultContainer<Never, Never> { IntentResultContainer() }
}

/// iOS 26: whether the app must be in front when the intent runs (it replaces `openAppWhenRun`).
public struct IntentModes: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let background = IntentModes(rawValue: 1), foreground = IntentModes(rawValue: 2)
}

public protocol AppIntent: Sendable {
    associatedtype PerformResult: IntentResult
    static var title: LocalizedStringResource { get }
    static var description: IntentDescription? { get }
    static var openAppWhenRun: Bool { get }
    static var supportedModes: IntentModes { get }
    init()
    func perform() async throws -> PerformResult
}
extension AppIntent {
    public static var description: IntentDescription? { nil }
    public static var openAppWhenRun: Bool { false }
    public static var supportedModes: IntentModes { .background }
    public typealias Parameter<Value> = IntentParameter<Value>
}

public protocol AppEnum: CaseIterable, Hashable, Sendable, RawRepresentable where RawValue: LosslessStringConvertible {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { get }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] { get }
}

@propertyWrapper public final class IntentParameter<Value>: @unchecked Sendable {
    public var wrappedValue: Value { get { fatalError() } set {} }
    public var projectedValue: IntentParameter<Value> { self }
    public init(title: LocalizedStringResource, description: LocalizedStringResource? = nil, requestValueDialog: IntentDialog? = nil,
                requestDisambiguationDialog: IntentDialog? = nil) where Value: AppEnum {}
}

public enum AppShortcutPhraseToken: Sendable { case applicationName }
public struct AppShortcutPhrase<Intent: AppIntent>: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol {
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) {}
        public mutating func appendInterpolation(_ token: AppShortcutPhraseToken) {}
        public mutating func appendInterpolation<Value: AppEnum>(_ keyPath: KeyPath<Intent, IntentParameter<Value>>) {}
    }
    public init(stringLiteral value: String) {}
    public init(stringInterpolation: StringInterpolation) {}
}
public struct AppShortcut: Sendable {
    public init<Intent: AppIntent>(intent: Intent, phrases: [AppShortcutPhrase<Intent>], shortTitle: LocalizedStringResource, systemImageName: String) {}
}
@resultBuilder public enum AppShortcutsBuilder {
    public static func buildBlock(_ shortcuts: AppShortcut...) -> [AppShortcut] { shortcuts }
}
public protocol AppShortcutsProvider: Sendable {
    @AppShortcutsBuilder static var appShortcuts: [AppShortcut] { get }
}

/// The phrase of an App Shortcut, as Siri knows it. `isVisible` is optional in the SDK.
public struct SiriTipView: View {
    public init<Intent: AppIntent>(intent: Intent, isVisible: Binding<Bool>?) {}
    public typealias Body = Never
    public var body: Never { fatalError() }
}
/// A button to the app's page in the Shortcuts app.
public struct ShortcutsLink: View {
    public init() {}
    public typealias Body = Never
    public var body: Never { fatalError() }
}
