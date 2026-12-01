// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The camera's live picture: while the person gets into place for the tests on their own, and beside the figure in the
// recorded exercise and in Follow Along ("Show me"), on the TV or the phone.
//
// It used to be a small picture (360 px high) made by the pose pipeline after each pose, every other analysed frame:
// about 7 pictures a second, each one already late by the pose model's time and a trip through the main thread — and
// with AirPlay the network's delay came on top. Now the screen shows the camera's own frames, every one, as they come
// (AVSampleBufferDisplayLayer fed on the camera's queue; CameraController.addFeed), as Bopstep does: the picture keeps
// up with the person, and only the skeleton drawn over it follows the pose model's rate.
//
// The frames reach the layer as the sensor gives them; the view turns them upright (the camera's capture angle) and
// mirrors them on screen only, so the person sees themselves as in a mirror while the pose pipeline and the files get
// the frames unchanged. The whole frame is shown (aspect fit): whether the feet or the head are cut off is what the
// person needs to see. The tests on your own show it only while setting up (UnattendedSession.showsPicture: a mirror
// would change how people balance and walk); the recorded exercise and Follow Along's "Show me" (ExerciseMirror) show
// it through the session, beside the figure.
// With AirPlay the TV still adds its own delay; a cable (USB-C or Lightning to HDMI) adds almost none.

import SwiftUI
import UIKit
import AVFoundation
import Combine

/// The live picture with the person's skeleton over it.
struct LivePictureView: View {
    let camera: CameraController
    let pose: LivePose?
    /// Width / height of the upright picture.
    let aspect: Double
    let mirrored: Bool
    /// The hand control sees a raised hand: the wrists glow, so the person sees that they are seen.
    var handActive = false

    var body: some View {
        ZStack {
            LiveCameraView(camera: camera, mirrored: mirrored)
            LiveSkeletonOverlay(pose: pose, aspect: aspect, mirrored: mirrored, handActive: handActive)
        }
        .background(Color.black)
        .accessibilityHidden(true)
    }
}

/// The skeleton, drawn in the same place as the picture (aspect fit).
struct LiveSkeletonOverlay: View {
    let pose: LivePose?
    let aspect: Double
    let mirrored: Bool
    var handActive = false

    private static let bones: [(Int, Int)] = [(LJ.lShoulder, LJ.rShoulder), (LJ.lShoulder, LJ.lElbow), (LJ.lElbow, LJ.lWrist),
                                              (LJ.rShoulder, LJ.rElbow), (LJ.rElbow, LJ.rWrist), (LJ.lShoulder, LJ.lHip),
                                              (LJ.rShoulder, LJ.rHip), (LJ.lHip, LJ.rHip), (LJ.lHip, LJ.lKnee), (LJ.lKnee, LJ.lAnkle),
                                              (LJ.rHip, LJ.rKnee), (LJ.rKnee, LJ.rAnkle)]

    var body: some View {
        Canvas { ctx, size in
            guard let pose, aspect > 0, size.width > 0, size.height > 0 else { return }
            // Where the picture sits inside the view (aspect fit, centred).
            let picture: CGRect
            if size.width / size.height > CGFloat(aspect) {
                let w = size.height * CGFloat(aspect)
                picture = CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
            } else {
                let h = size.width / CGFloat(aspect)
                picture = CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
            }
            func p(_ i: Int) -> CGPoint? {
                let k = pose[i]
                guard k.isVisible else { return nil }
                let x = mirrored ? 1 - CGFloat(k.x) : CGFloat(k.x)
                return CGPoint(x: picture.minX + x * picture.width, y: picture.minY + CGFloat(k.y) * picture.height)
            }
            let width = max(4, picture.height / 120)
            for (a, b) in Self.bones {
                guard let pa = p(a), let pb = p(b) else { continue }
                var path = Path()
                path.move(to: pa)
                path.addLine(to: pb)
                ctx.stroke(path, with: .color(Color.mgSkeleton), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            if handActive {
                for wrist in [LJ.lWrist, LJ.rWrist] {
                    guard let c = p(wrist) else { continue }
                    let r = width * 4
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.6, y: c.y - r * 1.6, width: r * 3.2, height: r * 3.2)),
                             with: .color(Color.white.opacity(0.25)))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The camera's frames on an AVSampleBufferDisplayLayer, turned upright and mirrored on screen.
struct LiveCameraView: UIViewRepresentable {
    let camera: CameraController
    var mirrored: Bool

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.mirrored = mirrored
        view.camera = camera
        return view
    }

    func updateUIView(_ view: Host, context: Context) {
        view.camera = camera
        view.mirrored = mirrored
    }

    static func dismantleUIView(_ view: Host, coordinator: ()) {
        view.camera?.removeFeed(view.display)
    }

    final class Host: UIView {
        let display = AVSampleBufferDisplayLayer()
        private var angleLink: AnyCancellable?

        weak var camera: CameraController? {
            didSet {
                guard oldValue !== camera else { return }
                oldValue?.removeFeed(display)
                // The camera turns its frames for a landscape test when the phone is turned: follow it.
                angleLink = camera?.$captureAngle.sink { [weak self] _ in
                    DispatchQueue.main.async { self?.setNeedsLayout() }
                }
                if window != nil { camera?.addFeed(display) }
                setNeedsLayout()
            }
        }

        var mirrored = true {
            didSet { if oldValue != mirrored { setNeedsLayout() } }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            isUserInteractionEnabled = false
            display.videoGravity = .resizeAspect
            display.backgroundColor = UIColor.black.cgColor
            layer.addSublayer(display)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { camera?.addFeed(display) } else { camera?.removeFeed(display) }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let degrees = camera?.captureAngle ?? 90
            let quarter = (Int(degrees.rounded()) / 90) % 2 != 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            display.setAffineTransform(.identity)
            display.bounds = CGRect(origin: .zero, size: quarter ? CGSize(width: bounds.height, height: bounds.width) : bounds.size)
            display.position = CGPoint(x: bounds.midX, y: bounds.midY)
            var turn = CGAffineTransform(rotationAngle: degrees * .pi / 180)
            if mirrored { turn = turn.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
            display.setAffineTransform(turn)
            CATransaction.commit()
        }
    }
}
