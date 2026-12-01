// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Core Animation layers as UIKit reaches them, for Live/LiveCameraView.swift (the camera's own feed on an
// AVSampleBufferDisplayLayer), in Checks/linux/recorded-ui-typecheck.sh. Signatures follow the iOS 17 SDK; nothing
// here runs or draws.
import Foundation
import SwiftUI

public final class CGColor: @unchecked Sendable {}
extension UIColor { public var cgColor: CGColor { CGColor() } }
open class CALayer: NSObject {
    public override init() {}
    open var bounds: CGRect = .zero
    open var position: CGPoint = .zero
    open var backgroundColor: CGColor?
    open func addSublayer(_ layer: CALayer) {}
    open func setAffineTransform(_ m: CGAffineTransform) {}
}
public enum CATransaction {
    public static func begin() {}
    public static func commit() {}
    public static func setDisableActions(_ flag: Bool) {}
}
extension UIView {
    public var layer: CALayer { CALayer() }
    public var isUserInteractionEnabled: Bool { get { true } set {} }
    public func setNeedsLayout() {}
}
