// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A stand-in for the part of AVFoundation the recorded exercise reads (a finished file's video track and duration),
// for Checks/linux/recorded-ui-typecheck.sh. Signatures follow the iOS 17 SDK; nothing here runs.
@_exported import Foundation
import UIKit
public struct CMTime: Sendable { public var seconds: Double { 0 } }
public struct AVMediaType: Hashable, Sendable { public static let video = AVMediaType(), audio = AVMediaType() }
public final class AVAssetTrack: @unchecked Sendable {}
public struct AVAsyncProperty<Root, Value>: Sendable {}
extension AVAsyncProperty where Root == AVAsset, Value == CMTime { public static var duration: AVAsyncProperty<AVAsset, CMTime> { .init() } }
open class AVAsset: @unchecked Sendable {
    public func load<T>(_ property: AVAsyncProperty<AVAsset, T>) async throws -> T { fatalError() }
    public func loadTracks(withMediaType mediaType: AVMediaType) async throws -> [AVAssetTrack] { [] }
}
public final class AVURLAsset: AVAsset, @unchecked Sendable { public init(url: URL) {} }

// The camera's own feed (Live/LiveCameraView.swift).
public struct AVLayerVideoGravity: Hashable, Sendable { public static let resizeAspect = AVLayerVideoGravity(), resizeAspectFill = AVLayerVideoGravity() }
public final class AVSampleBufferVideoRenderer: NSObject {}
open class AVSampleBufferDisplayLayer: CALayer {
    open var videoGravity: AVLayerVideoGravity = .resizeAspect
    open var sampleBufferRenderer: AVSampleBufferVideoRenderer { AVSampleBufferVideoRenderer() }
}
