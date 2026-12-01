// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// What the recorded exercise's session reaches in AVFoundation (checking a finished file), for the session simulation:
// a "video" is a small text file the simulated camera wrote, "sim-video:<seconds>".
@_exported import Foundation

public struct CMTime: Sendable {
    public var seconds: Double
    public init(seconds: Double) { self.seconds = seconds }
}
public struct AVMediaType: Sendable { public static let video = AVMediaType() }
public struct AVAssetTrack: Sendable {}
public final class AVAsyncProperty<Value>: @unchecked Sendable {
    let get: (URL) throws -> Value
    init(_ get: @escaping (URL) throws -> Value) { self.get = get }
}
extension AVAsyncProperty where Value == CMTime {
    public static var duration: AVAsyncProperty<CMTime> {
        AVAsyncProperty { url in
            let text = try String(contentsOf: url, encoding: .utf8)
            guard text.hasPrefix("sim-video:"), let d = Double(text.dropFirst(10)) else { throw CocoaError(.fileReadCorruptFile) }
            return CMTime(seconds: d)
        }
    }
}
public final class AVURLAsset: @unchecked Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func loadTracks(withMediaType type: AVMediaType) async throws -> [AVAssetTrack] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.hasPrefix("sim-video:") ? [AVAssetTrack()] : []
    }
    public func load<T>(_ property: AVAsyncProperty<T>) async throws -> T { try property.get(url) }
}
