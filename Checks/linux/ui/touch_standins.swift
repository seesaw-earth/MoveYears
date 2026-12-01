// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Stand-ins for the app code the touchscreen tests' screen (Features/Checks/TouchTestView.swift) reaches but that is
// checked elsewhere or too heavy here (the store, the catalog's texts, the guide and help screens, the spiral drawing,
// the album folder), for Checks/linux/touch-ui-typecheck.sh, used with exercise_standins.swift (tr, L10n, colours,
// the voice). Same names, types and labels as the app's own declarations.
import SwiftUI

/// Services/LocalStore.swift (+Checks)
@MainActor final class LocalStore: ObservableObject {
    static let shared = LocalStore()
    @Published var error: String?
    @Published var checks: [CheckRecord] = []
    func check(_ id: UUID) -> CheckRecord? { checks.first { $0.id == id } }
    func saveCheck(_ record: CheckRecord) {}
}

/// Features/Checks/CheckCatalog.swift, NeuroParts.swift
struct CheckInfo {
    let kind: CheckKind
    let title: String
    let shows: String
    let equipment: [String]
    let timing: String
}
enum CheckCatalog {
    static func info(_ kind: CheckKind) -> CheckInfo { CheckInfo(kind: kind, title: "", shows: "", equipment: [], timing: "") }
    static var strokeQuestion: String { "" }
    static func safetyQuestions(_ kind: CheckKind) -> [String] { [] }
}

/// Features/Checks/TestGuideView.swift, GetHelpView, NeuroResultViews.swift
enum GuideTab: String, Identifiable { case move, setup; var id: String { rawValue } }
struct TestGuideView: View {
    init(kind: CheckKind, tab: GuideTab, showsDone: Bool) {}
    var body: some View { EmptyView() }
}
struct GetHelpView: View { var body: some View { EmptyView() } }
struct SpiralDrawing { static func template(_ t: SpiralTemplate) -> [CGPoint] { [] } }

/// Theme
extension Font { static let mgTitle = Font.title2 }
// (L10n.number is in exercise_standins.swift.)

/// Services/LocalFiles.swift (TouchTraceStore writes through it)
enum LocalFiles {
    static func url(_ filename: String) -> URL { URL(fileURLWithPath: filename) }
    static func write<T: Encodable>(_ value: T, to filename: String) throws {}
    static func remove(_ filename: String) {}
    static func jsonDecoder() -> JSONDecoder { JSONDecoder() }
}
