// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Pressing the big buttons from across the room, with a raised hand: the unattended mode's remote control between
// tests. Adapted from Bopstep 2.7 (Features/PoseControl/PoseRemote.swift, PosePad.swift).
//
// - Engage: raise a hand (for older adults: to chest height is enough) and a glowing cursor appears.
// - Point: the hand moves in a box next to its shoulder, sized by the torso (the same near or far).
// - Press: hold the cursor on a button (1.3 s); a ring fills around it. Only a fairly still hand counts.
// - Never while a test runs: the arms are part of several tests (arms held out, finger-to-nose, hand movements), so
//   the remote is switched off from the start of a test until its result.

import SwiftUI
import QuartzCore
import AudioToolbox

@MainActor
@Observable
final class PoseRemote {
    struct Pad {
        var frame: CGRect
        var hold: Double
        var enabled: Bool
        var owner: UUID
    }

    private(set) var engaged = false
    private(set) var hoveredID: String?
    private(set) var fireCount = 0
    private(set) var firedID: String?
    /// Off while a test runs (and when turned off in Settings).
    var isEnabled = true {
        didSet { if !isEnabled { reset() } }
    }
    var surface: DisplaySurface = .phone {
        didSet {
            guard surface != oldValue else { return }
            pads.removeAll()
            release()
        }
    }
    /// How high the hand must come up to engage, in torsos below the shoulder (Bopstep 0.15 ≈ shoulder height;
    /// 0.35 ≈ chest height, easier with stiff shoulders).
    var engageBar: CGFloat = 0.35
    /// Seconds to hold on a button.
    var baseHold = UserDefaults.standard.object(forKey: "poseHold") as? Double ?? 1.3

    @ObservationIgnored private(set) var cursor: CGPoint?
    @ObservationIgnored var windowSize: CGSize = .zero
    @ObservationIgnored private var pads: [String: Pad] = [:]
    @ObservationIgnored private var hand: Int?
    @ObservationIgnored private var handLowSince: CFTimeInterval?
    @ObservationIgnored private var filterX = LiveOneEuro(minCutoff: 1.6, beta: 4)
    @ObservationIgnored private var filterY = LiveOneEuro(minCutoff: 1.6, beta: 4)
    @ObservationIgnored private var lastPoint: CGPoint?
    @ObservationIgnored private var lastUpdate: CFTimeInterval = 0
    @ObservationIgnored private var speed: Double = 0
    @ObservationIgnored private var held: Double = 0
    @ObservationIgnored private var holdTickAt: CFTimeInterval?
    @ObservationIgnored private var lastFireAt: CFTimeInterval = 0
    @ObservationIgnored private var mustLeave: String?

    func register(id: String, frame: CGRect, hold: Double, enabled: Bool, owner: UUID) {
        pads[id] = Pad(frame: frame, hold: hold, enabled: enabled, owner: owner)
    }

    func unregister(id: String, owner: UUID) {
        guard pads[id]?.owner == owner else { return }
        pads[id] = nil
        if hoveredID == id {
            hoveredID = nil
            held = 0
            holdTickAt = nil
        }
    }

    var hoveredFrame: CGRect? { hoveredID.flatMap { pads[$0]?.frame } }

    func holdProgress(now: CFTimeInterval) -> Double {
        guard let id = hoveredID, let pad = pads[id] else { return 0 }
        var h = held
        if let t = holdTickAt { h += min(0.1, max(0, now - t)) }
        return min(1, h / (baseHold * pad.hold))
    }

    var showsCursor: Bool { engaged }

    /// Feed every live pose (about 15 a second).
    func update(pose: LivePose?, aspect: Double, mirrored: Bool, now: CFTimeInterval) {
        guard isEnabled, let pose else {
            release()
            return
        }
        guard let raw = handPoint(pose, aspect: aspect, mirrored: mirrored, now: now) else {
            if engaged && hand != nil && now - lastUpdate < 0.3 { return }
            release()
            return
        }
        if !engaged {
            filterX.reset()
            filterY.reset()
            lastPoint = nil
            speed = 0
        }
        let p = CGPoint(x: filterX.filter(Double(raw.x), at: now), y: filterY.filter(Double(raw.y), at: now))
        let dt = now - lastUpdate
        if let last = lastPoint, dt > 0.001 {
            speed = speed * 0.5 + min(Double(hypot(p.x - last.x, p.y - last.y)) / dt, 10) * 0.5
        }
        lastPoint = p
        cursor = p
        if !engaged { engaged = true }
        updateHover(p, now: now, dt: min(0.12, max(0, dt)))
        lastUpdate = now
    }

    func reset() {
        release()
        hand = nil
        handLowSince = nil
    }

    private func release() {
        if engaged { engaged = false }
        if hoveredID != nil { hoveredID = nil }
        cursor = nil
        lastPoint = nil
        held = 0
        holdTickAt = nil
        mustLeave = nil
    }

    private func updateHover(_ p: CGPoint, now: CFTimeInterval, dt: Double) {
        guard windowSize.width > 0, windowSize.height > 0 else { return }
        let point = CGPoint(x: p.x * windowSize.width, y: p.y * windowSize.height)
        var current: String?
        if let id = hoveredID, let pad = pads[id], pad.enabled, pad.frame.insetBy(dx: -46, dy: -46).contains(point) {
            current = id
        } else {
            var best = CGFloat.infinity
            for (id, pad) in pads where pad.enabled && pad.frame.insetBy(dx: -16, dy: -16).contains(point) {
                let d = hypot(pad.frame.midX - point.x, pad.frame.midY - point.y)
                if d < best { best = d; current = id }
            }
        }
        if current != hoveredID {
            hoveredID = current
            held = 0
            holdTickAt = nil
            if current != nil && current != mustLeave { AudioServicesPlaySystemSound(1104) }
        }
        if let pressed = mustLeave, current != pressed { mustLeave = nil }
        guard let id = current, let pad = pads[id], id != mustLeave, now - lastFireAt > 0.45, speed < 1.3 else {
            holdTickAt = nil
            return
        }
        held += dt
        holdTickAt = now
        if held >= baseHold * pad.hold {
            held = 0
            holdTickAt = nil
            lastFireAt = now
            mustLeave = id
            firedID = id
            fireCount &+= 1
            AudioServicesPlaySystemSound(1105)
        }
    }

    /// The raised hand's place on the screen (0…1), or nil when no hand is up.
    private func handPoint(_ pose: LivePose, aspect: Double, mirrored: Bool, now: CFTimeInterval) -> CGPoint? {
        let a = CGFloat(aspect)
        let ls = pose[LJ.lShoulder], rs = pose[LJ.rShoulder]
        guard ls.isVisible, rs.isVisible else { return nil }
        let size: CGFloat
        if let t = pose.torsoLength(aspect: aspect) {
            size = CGFloat(t)
        } else {
            size = hypot(CGFloat(ls.x - rs.x) * a, CGFloat(ls.y - rs.y)) * 1.35
        }
        guard size > 0.02 else { return nil }
        let midX = CGFloat(ls.x + rs.x) / 2 * a
        let releaseBar: CGFloat = max(engageBar + 0.3, 0.68)
        if let current = hand {
            if isRaised(current, pose, size, releaseBar) {
                handLowSince = nil
            } else {
                let since = handLowSince ?? now
                handLowSince = since
                if now - since > 0.25 {
                    hand = nil
                    handLowSince = nil
                }
                return nil
            }
        }
        if hand == nil {
            hand = [LJ.lWrist, LJ.rWrist].filter { isRaised($0, pose, size, engageBar) }.min { pose[$0].y < pose[$1].y }
        }
        guard let w = hand else { return nil }
        let wrist = pose[w], shoulder = pose[w == LJ.lWrist ? LJ.lShoulder : LJ.rShoulder]
        let elbow = pose[w == LJ.lWrist ? LJ.lElbow : LJ.rElbow]
        guard wrist.isVisible, shoulder.isVisible else { return nil }
        var hx = CGFloat(wrist.x) * a, hy = CGFloat(wrist.y)
        if elbow.isVisible {
            hx += (hx - CGFloat(elbow.x) * a) * 0.25
            hy += (hy - CGFloat(elbow.y)) * 0.25
        }
        let sx = CGFloat(shoulder.x) * a, sy = CGFloat(shoulder.y)
        let outward: CGFloat = sx >= midX ? 1 : -1
        let inner = sx - outward * 0.35 * size, outer = sx + outward * 0.95 * size
        let across = (hx - inner) / (outer - inner)
        let top = sy - 0.95 * size, bottom = sy + 0.6 * size
        let down = (hy - top) / (bottom - top)
        let outwardOnScreen: CGFloat = mirrored ? -outward : outward
        let x0: CGFloat = outwardOnScreen > 0 ? across : 1 - across
        let x = (x0 - 0.5) * 1.1 + 0.5, y = (down - 0.5) * 1.1 + 0.5
        return CGPoint(x: min(0.98, max(0.02, x)), y: min(0.98, max(0.02, y)))
    }

    private func isRaised(_ wrist: Int, _ pose: LivePose, _ size: CGFloat, _ bar: CGFloat) -> Bool {
        let w = pose[wrist], s = pose[wrist == LJ.lWrist ? LJ.lShoulder : LJ.rShoulder]
        guard w.isVisible, s.isVisible else { return false }
        return CGFloat(w.y) < CGFloat(s.y) + bar * size
    }
}

// MARK: - Big buttons

enum PosePadStyle { case primary, normal, danger }

/// A big button you can tap, or press from across the room: point at it with a raised hand and hold.
struct PosePad: View {
    let id: String
    let title: String
    let systemImage: String
    var style: PosePadStyle = .normal
    var height: CGFloat = 110
    var hold: Double = 1
    var enabled = true
    let action: () -> Void

    @Environment(PoseRemote.self) private var remote: PoseRemote?
    @Environment(\.displaySurface) private var surface

    private var tint: Color {
        switch style {
        case .primary: return .uxChecks
        case .normal: return .white.opacity(0.18)
        case .danger: return .uxPhaseProblem
        }
    }

    /// The label for its fill. These screens are always dark, where the pigments and the phase colours are light:
    /// white on them was about 3:1. (Checks/contrast-check.py: uxOnAccent on a pigment, uxOnPhase on a phase.)
    private var label: Color {
        switch style {
        case .primary: return .uxOnAccent
        case .normal: return .white
        case .danger: return .uxOnPhase
        }
    }

    var body: some View {
        let hovered = remote?.surface == surface && remote?.hoveredID == id
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage).font(.system(size: height * 0.27, weight: .bold))
                Text(title).font(.system(size: min(30, height * 0.2), weight: .heavy, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
            }
            .foregroundStyle(label)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(tint))
            .overlay {
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(.white.opacity(hovered ? 0.95 : 0.2), lineWidth: hovered ? 3 : 1)
                    if hovered, let remote {
                        TimelineView(.animation) { _ in
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .trim(from: 0, to: remote.holdProgress(now: CACurrentMediaTime()))
                                .stroke(Color.uxChecks, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        }
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .scaleEffect(hovered ? 1.05 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovered)
        .poseTarget(id: id, hold: hold, enabled: enabled, action: action)
        .accessibilityLabel(Text(title))
    }
}

private struct PoseTargetRegistration: Equatable {
    let id: String
    let frame: CGRect
    let hold: Double
    let enabled: Bool
    let active: Bool
}

private struct PoseTargetModifier: ViewModifier {
    let id: String
    let hold: Double
    let enabled: Bool
    let action: () -> Void

    @Environment(PoseRemote.self) private var remote: PoseRemote?
    @Environment(\.displaySurface) private var surface
    @State private var frame: CGRect = .zero
    @State private var owner = UUID()

    private var active: Bool { remote?.surface == surface }

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { frame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, f in frame = f }
                }
            }
            .onChange(of: PoseTargetRegistration(id: id, frame: frame, hold: hold, enabled: enabled, active: active), initial: true) { old, new in
                if old.id != new.id || !new.active { remote?.unregister(id: old.id, owner: owner) }
                guard new.active, new.frame.width > 1, new.frame.height > 1 else { return }
                remote?.register(id: new.id, frame: new.frame, hold: new.hold, enabled: new.enabled, owner: owner)
            }
            .onDisappear { remote?.unregister(id: id, owner: owner) }
            .onChange(of: remote?.fireCount ?? 0) { _, _ in
                guard enabled, active, let remote, remote.firedID == id else { return }
                action()
            }
    }
}

extension View {
    /// Lets the pose remote press this view (point with a raised hand and hold).
    func poseTarget(id: String, hold: Double = 1, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        modifier(PoseTargetModifier(id: id, hold: hold, enabled: enabled, action: action))
    }
}

/// The glowing cursor, drawn over everything on the screen the remote points at.
struct PoseCursorLayer: View {
    let remote: PoseRemote
    @Environment(\.displaySurface) private var surface

    private var active: Bool { remote.surface == surface }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !remote.engaged || !active)) { _ in
                Canvas { ctx, size in
                    guard active, let c = remote.cursor else { return }
                    var p = CGPoint(x: c.x * size.width, y: c.y * size.height)
                    if let f = remote.hoveredFrame { p = CGPoint(x: p.x + (f.midX - p.x) * 0.4, y: p.y + (f.midY - p.y) * 0.4) }
                    let progress = remote.holdProgress(now: CACurrentMediaTime())
                    let ring = Path(ellipseIn: CGRect(x: p.x - 18, y: p.y - 18, width: 36, height: 36))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 30, y: p.y - 30, width: 60, height: 60)), with: .color(Color.uxChecks.opacity(0.25)))
                    ctx.stroke(ring, with: .color(.white), lineWidth: 4)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(.white))
                    if progress > 0.001 {
                        var arc = Path()
                        arc.addArc(center: p, radius: 27, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * progress), clockwise: false)
                        ctx.stroke(arc, with: .color(Color.uxChecks), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    }
                }
            }
            .onAppear { if active { remote.windowSize = geo.size } }
            .onChange(of: geo.size) { _, s in if active { remote.windowSize = s } }
            .onChange(of: active) { _, a in if a { remote.windowSize = geo.size } }
        }
        .ignoresSafeArea()
        .opacity(remote.showsCursor && active ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
