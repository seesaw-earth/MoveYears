// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Stand-ins for the app code the TV screens and the recorded exercise reach but that is checked elsewhere or too
// heavy here (L10n, Theme, the test guide, the voice, the camera, the live pose, the setup check, the store, the
// unattended stage), for Checks/linux/recorded-ui-typecheck.sh. Same names, types and labels as the app's own
// declarations; the TV screen itself (Live/TVDisplay.swift) is the real one.
import SwiftUI
import AVFoundation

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
    static let mgSkeleton = Color(light: 0xBFE0AE, dark: 0xBFE0AE)
    static let mgSeries1 = Color(light: 0x2A78D6, dark: 0x3987E5)
    static let mgSeries2 = Color(light: 0xEB6834, dark: 0xD95926)
    init(light: UInt32, dark: UInt32) { self.init(UIColor()) }
    init(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) { self.init(UIColor()) }
}
extension View {
    func mgListBackground() -> some View { self }
    func mgCard(padding: CGFloat = 14, radius: CGFloat = 16) -> some View { self }
}

/// Features/Review/ReviewPlayer.swift: the review player's clock (the movement card's cursor follows it).
@MainActor final class PlayerClock: ObservableObject {
    @Published var time: Double = 0
}

/// Services/ExerciseAnalysisPipeline.swift (it reads the stored 3D track; checked in Checks/linux/run.sh).
enum ExerciseAnalysisPipeline {
    static func labels(for link: ExerciseLink, duration: Double) -> [ExerciseTimeLabel] { [] }
    static func analysis(memoryID id: UUID, link: ExerciseLink, duration: Double) -> ExerciseMovementAnalysis? { nil }
}
extension Font {
    static let mgNumber = Font.system(.title2, design: .rounded).weight(.semibold)
}

/// Features/Checks/TestGuideView.swift
enum TestGuide {
    static var language: String { "en" }
    static func textScale(_ size: DynamicTypeSize) -> Double { 1 }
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

/// QuartzCore (through UIKit in the SDK).
typealias CFTimeInterval = Double
func CACurrentMediaTime() -> CFTimeInterval { 0 }

/// Live/PoseRemote.swift and Features/Unattended (what TVDisplay reaches).
@MainActor @Observable final class PoseRemote { var surface: DisplaySurface = .phone }
@MainActor final class UnattendedSession { let remote = PoseRemote() }
struct UnattendedStage: View {
    let session: UnattendedSession
    var body: some View { EmptyView() }
}

/// Live/LivePose.swift, Live/LivePipeline.swift, Assessment/LiveEvents.swift
struct LiveKeypoint: Equatable, Sendable {
    var x: Float
    var y: Float
    var c: Float
    var isVisible: Bool { c >= 0.3 }
}
struct LivePose: Equatable, Sendable {
    var keypoints: [LiveKeypoint]
    subscript(_ i: Int) -> LiveKeypoint { keypoints[i] }
}
enum LJ {
    static let nose = 0, lShoulder = 5, rShoulder = 6, lElbow = 7, rElbow = 8, lWrist = 9, rWrist = 10
    static let lHip = 11, rHip = 12, lKnee = 13, rKnee = 14, lAnkle = 15, rAnkle = 16
    static let count = 17
}
struct LivePicture: @unchecked Sendable {}
struct LiveResult: Sendable {
    var hostTime: Double
    var pose: LivePose?
    var aspect: Double
    var people: Int
    var picture: LivePicture?
    var subject: Int? = nil
}
final class LivePipeline: @unchecked Sendable {
    var rate = 15.0
    var wantsPicture = true
    var onResult: (@MainActor (LiveResult) -> Void)?
    func resetSubject() {}
    static var hostNow: Double { 0 }
}


/// Live/SetupCheck.swift
enum SetupNeed: Sendable { case wholeBody, upperBody, hands, walking }
struct SetupIssue: Identifiable, Equatable {
    enum Kind: Int, CaseIterable, Hashable {
        case noPerson, phoneFlat, turnPhone, dark, backlight, tooClose, feetCut, headCut, tooFar, offCenter, tilted, leaning
    }
    let kind: Kind
    let title: String
    let advice: String
    let icon: String
    let severity: Int
    var id: Int { kind.rawValue }
}
struct SetupReport: Equatable {
    var issues: [SetupIssue] = []
    var personFound = false
    var top: SetupIssue? { issues.first }
    var isGood: Bool { personFound }
}
@MainActor @Observable final class SetupMonitor {
    private(set) var report = SetupReport()
    func update(_ result: LiveResult, fieldOfView: Double?, need: SetupNeed, heightM: Double, facing: CameraFacing = .back, now: CFTimeInterval) {}
    func stop() {}
}

/// Services/CameraController.swift
struct CaptureSteadiness: Codable, Hashable, Sendable {}
enum CameraFileEvent: Sendable {
    case started(URL, host: Double, exact: Bool)
    case finished(URL, success: Bool, reachedMax: Bool)
}
final class CameraController: NSObject, ObservableObject, @unchecked Sendable {
    @Published var running = false
    @Published var recording = false
    @Published var preparing = false
    @Published var denied = false
    @Published var error: String?
    var landscape = false
    var frameRate = 30
    var live: LivePipeline?
    var listensForBeep = false
    var maxRecordingSeconds = 180.0
    var extraFreeBytes: Int64 = 0
    var onFile: (@MainActor (CameraFileEvent) -> Void)?
    private(set) var fieldOfView: Double?
    var facing: CameraFacing = .back
    private(set) var lens: CaptureLens?
    private(set) var lastSteadiness: CaptureSteadiness?
    @Published private(set) var captureAngle: CGFloat = 90
    func addFeed(_ layer: AVSampleBufferDisplayLayer) {}
    func removeFeed(_ layer: AVSampleBufferDisplayLayer) {}
    func start() {}
    func stopSession() {}
    func stopRecording() {}
    @discardableResult func beginRecording(fileName: String? = nil) -> Bool { false }
}

/// Services/LocalStore.swift (what the recorded exercise reaches)
enum RecordingContext: String, Codable, Sendable { case sitting, standing, other }
struct StandinPerson { var heightM: Double? }
struct StandinAlbum { var person: StandinPerson? }
@MainActor final class LocalStore: ObservableObject {
    static let shared = LocalStore()
    private(set) var album = StandinAlbum()
    func setCaptureActive(_ active: Bool) {}
    @discardableResult
    func registerRecording(id: UUID, url: URL, recordedDate: Date? = nil, context: RecordingContext? = nil,
                           exercise: ExerciseLink?, steadiness: CaptureSteadiness? = nil, lens: CaptureLens? = nil,
                           title: String = "") async throws -> UUID { id }
}

/// Services/LocalFiles.swift (its album writer needs the whole album model; checked in Checks/linux/run.sh).
enum LocalFiles {
    static var root: URL { URL(fileURLWithPath: "/") }
    static func url(_ filename: String) -> URL { root.appendingPathComponent(filename) }
    static func write<T: Encodable>(_ value: T, to filename: String) throws {}
    static func jsonDecoder() -> JSONDecoder { JSONDecoder() }
}
