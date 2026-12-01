// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import AVFoundation
import Vision
import Combine
import CoreImage
import CoreMotion
import UIKit

/// Decides from the phone's rotation rate and acceleration whether it is being held still, and sums
/// a recording up. The limits are product defaults to be calibrated on devices, not validated
/// thresholds: a phone resting on a stand stays far below them; walking, panning or re-framing
/// goes above. Slow hand-held drift changes threshold-based movement measures, so the summary is
/// stored with the video (`CaptureSteadiness`).
struct SteadinessMeter {
    /// Smoothed rotation rate (rad/s) above which the phone counts as moving, and below which it
    /// counts as still again.
    static let movingAbove = 0.15
    static let stillBelow = 0.08
    /// Smoothed acceleration from movement of the phone itself (g).
    static let accelerationLimit = 0.05

    private(set) var still = true
    private var rate = 0.0
    private var acceleration = 0.0
    private var counting = false
    private var samples = 0
    private var stillSamples = 0
    private var rateSum = 0.0
    private var ratePeak = 0.0

    /// One motion sample (about 10 per second). Returns whether the phone counts as still.
    mutating func add(rotationRate: Double, userAcceleration: Double) -> Bool {
        // About a second of exponential averaging, so that one bump does not flip the state.
        rate += 0.2 * (rotationRate - rate)
        acceleration += 0.2 * (userAcceleration - acceleration)
        if still {
            if rate > Self.movingAbove || acceleration > Self.accelerationLimit { still = false }
        } else if rate < Self.stillBelow && acceleration < Self.accelerationLimit * 0.6 {
            still = true
        }
        if counting {
            samples += 1
            rateSum += rotationRate
            ratePeak = max(ratePeak, rotationRate)
            if still { stillSamples += 1 }
        }
        return still
    }

    mutating func beginCounting() {
        counting = true
        samples = 0; stillSamples = 0; rateSum = 0; ratePeak = 0
    }

    /// The summary of the samples since `beginCounting` (nil without motion sensors).
    mutating func finishCounting() -> CaptureSteadiness? {
        counting = false
        guard samples > 0 else { return nil }
        return CaptureSteadiness(steadyFraction: Double(stillSamples) / Double(samples), meanRotationRate: rateSum / Double(samples),
                                 peakRotationRate: ratePeak, samples: samples)
    }
}

/// A movie file's start or end (CameraController.onFile).
enum CameraFileEvent: Sendable {
    case started(URL, host: Double, exact: Bool)
    case finished(URL, success: Bool, reachedMax: Bool)
}

final class CameraController: NSObject, ObservableObject, @unchecked Sendable {
    @Published var checks = EnvironmentChecks.empty
    @Published var pose: PoseFrame?
    @Published var running = false
    @Published var recording = false
    @Published var preparing = false
    @Published var denied = false
    @Published var error: String?
    @Published var seconds = 0.0
    @Published var multiplePeople = false
    @Published var completedURL: URL?
    /// The phone is being held still (always true without motion sensors, e.g. in the simulator).
    @Published var steady = true
    /// How still the phone was during the recording that just finished.
    private(set) var lastSteadiness: CaptureSteadiness?
    /// Tests filmed in landscape (TUG, 4 m walk: a portrait picture cannot hold the whole path). Set before `start`.
    /// The recording then follows the way the phone is turned, as the Camera app does (RotationCoordinator), so
    /// that the file's up is the room's up. This only orients the video; no measurement uses it.
    var landscape = false
    /// Frames per second to record (set before `start`): 30, or 60 for the hand movements, whose taps are quick.
    /// Falls back to 30 where the camera's format cannot do it.
    var frameRate = 30
    /// The unattended mode's live pose (LivePipeline): set before `start`. Its frames then go to the pipeline
    /// instead of the framing check.
    var live: LivePipeline?
    /// The unattended mode listens for its start beep (StartBeep.swift): set before `start`. The microphone's sound
    /// goes only to `beepListener`; the movie file stays silent.
    var listensForBeep = false
    let beepListener = BeepListener()
    /// Host-clock seconds of the recording's first frame (exact from iOS 18, else when recording began).
    private(set) var recordingStartHost: Double?
    /// The longest a file may run before the movie output ends it (the recorded exercise splits longer blocks).
    var maxRecordingSeconds = 180.0
    /// Free space a recording needs beyond the usual margin (the recorded exercise: its block's estimated size).
    var extraFreeBytes: Int64 = 0
    /// The recorded exercise's recorder (RecordedExercise/ExerciseRecorder.swift): each file's start and end, by name,
    /// on the main thread. A late callback of an earlier file names that file, never the current one.
    var onFile: (@MainActor (CameraFileEvent) -> Void)?
    /// The lens's field of view along the picture's long side (degrees), once the camera runs.
    private(set) var fieldOfView: Double?
    /// The side that films (Models/CaptureLens.swift): set before `start`. The back camera, unless the person films
    /// themselves with no TV (then the front one, so the screen faces them). Each side takes its widest picture.
    var facing: CameraFacing = .back
    /// The lens and picture in use once the camera runs; kept with each recording.
    private(set) var lens: CaptureLens?
    /// Main thread: follow the phone's rotation only to portrait angles (the front camera in a portrait test).
    private var rotationPortraitOnly = false
    private var rotationDeviceID: String?
    /// The clock the frames' and sounds' times are on.
    var captureClock: CMClock? { session.synchronizationClock }
    /// The rotation that makes the recorded picture level (90: upright portrait; 0 or 180: the phone on its side).
    @Published private(set) var captureAngle: CGFloat = 90
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    /// How the live check reads the camera's frames (portrait: .right). Written on the main thread, read on the
    /// vision queue.
    private let orientationLock = NSLock()
    private var liveOrientation = CGImagePropertyOrientation.right
    /// The live picture on screen (LiveCameraView): every frame the camera delivers goes straight to these layers on
    /// the camera's queue, as it comes — no copy, no conversion, no main thread, nothing waiting for the pose model.
    /// The frames are not turned or mirrored here (the pose pipeline needs them as they are): the view does that.
    private let feedLock = NSLock()
    private var feeds: [WeakFeed] = []

    private struct WeakFeed { weak var layer: AVSampleBufferDisplayLayer? }

    /// A screen showing the live picture came on screen.
    func addFeed(_ layer: AVSampleBufferDisplayLayer) {
        feedLock.lock(); defer { feedLock.unlock() }
        feeds.removeAll { $0.layer == nil || $0.layer === layer }
        feeds.append(WeakFeed(layer: layer))
    }

    /// It went away: its layer gets no more frames.
    func removeFeed(_ layer: AVSampleBufferDisplayLayer) {
        feedLock.lock(); defer { feedLock.unlock() }
        feeds.removeAll { $0.layer == nil || $0.layer === layer }
    }

    /// On the camera's queue: show the frame at once (not by its time stamp) on every screen that shows the picture.
    private func showOnFeeds(_ sampleBuffer: CMSampleBuffer) {
        feedLock.lock()
        let layers = feeds.compactMap(\.layer)
        feedLock.unlock()
        guard !layers.isEmpty else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        for layer in layers {
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(sampleBuffer) }
        }
    }
    let session = AVCaptureSession()
    private let movie = AVCaptureMovieFileOutput()
    private let video = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label:"movewell.camera")
    private let visionQueue = DispatchQueue(label:"movewell.vision")
    /// The live pose model's queue (LivePipeline.process), apart from the camera's, and whether it has a frame now.
    private let poseQueue = DispatchQueue(label: "movewell.pose", qos: .userInitiated)
    private let poseLock = NSLock()
    private var poseBusy = false
    private let audioQueue = DispatchQueue(label:"movewell.beep")
    private let audio = AVCaptureAudioDataOutput()
    private lazy var audioReceiver = BeepAudioReceiver(owner: self)
    private let context = CIContext()
    private var configured = false
    private var lastAnalysis = 0.0
    private var history: [EnvironmentChecks] = []
    private var timer: Timer?
    private var began: Date?
    private var observer: NSObjectProtocol?
    private var sessionGeneration = UUID()
    private let motion = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "movewell.motion"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    /// Only touched on the main thread.
    private var meter = SteadinessMeter()
    override init() {
        super.init()
        observer = NotificationCenter.default.addObserver(forName:AVCaptureSession.wasInterruptedNotification,object:session,queue:.main) { [weak self] _ in
            self?.stopRecording()
            self?.error = tr("Recording was interrupted. Any completed video will be saved.")
        }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) }; timer?.invalidate(); motion.stopDeviceMotionUpdates() }
    func start() {
        let generation = UUID(); sessionGeneration = generation
        if !landscape {
            // Upright again after a landscape station (the unattended mode reuses one controller).
            orientationLock.lock(); liveOrientation = .right; orientationLock.unlock()
            captureAngle = 90
        }
        AVCaptureDevice.requestAccess(for:.video) { [weak self] granted in
            guard let self else { return }
            DispatchQueue.main.async {
            guard self.sessionGeneration == generation else { return }
            guard granted else { self.denied = true; return }
            self.denied = false
            self.startMotion()
            self.queue.async {
                do {
                    self.session.beginConfiguration()
                    var failure: Error?
                    do {
                        if !self.configured { self.session.sessionPreset = .hd1280x720 }
                        // The widest picture on the side asked for (CaptureLens.swift): a new lens or format when the
                        // side or the frame rate changed since the last start (the unattended mode reuses one camera).
                        let changed = try self.useWidestCamera(facing: self.facing, fps: self.frameRate)
                        if !self.configured {
                            guard self.session.canAddOutput(self.movie),self.session.canAddOutput(self.video) else { throw CocoaError(.featureUnsupported) }
                            // Native 4:2:0 for the live check (Vision reads it directly; no per-frame BGRA conversion).
                            self.video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                            self.video.alwaysDiscardsLateVideoFrames = true
                            self.video.setSampleBufferDelegate(self,queue:self.visionQueue)
                            self.session.addOutput(self.video); self.session.addOutput(self.movie)
                            if self.listensForBeep { self.addBeepAudio() }
                            self.configured = true
                        }
                        if changed { self.configureConnections() }
                    } catch { failure = error }
                    self.session.commitConfiguration()
                    if let failure { throw failure }
                    if !self.session.isRunning { self.session.startRunning() }
                    // After the configuration commits and the session runs (a preset resets frame timing and exposure limits).
                    let device = self.session.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device }.first { $0.hasMediaType(.video) }
                    if let device { Self.tuneForMovement(device, fps: self.frameRate) }
                    let fov = device.map { Double($0.activeFormat.videoFieldOfView) }
                    let lens = device.map(Self.lens(of:))
                    DispatchQueue.main.async {
                        self.running = true
                        self.fieldOfView = fov
                        self.lens = lens
                        // Landscape tests follow the phone's turn; the front camera in portrait asks the phone which
                        // upright angle its own sensor needs (it may be mounted the other way round).
                        if let device, self.landscape || device.position == .front {
                            self.followRotation(of: device, portraitOnly: !self.landscape)
                        }
                    }
                } catch { DispatchQueue.main.async { self.error = error.localizedDescription } }
            }
            }
        }
    }
    /// The microphone for the start beep only: the app keeps its own audio session (the TV must still play the
    /// spoken instructions), and the movie file gets no sound. Camera queue, inside the configuration.
    private func addBeepAudio() {
        session.automaticallyConfiguresApplicationAudioSession = false
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let mic = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: mic),
              session.canAddInput(input), session.canAddOutput(audio) else { return }
        session.addInput(input)
        audio.setSampleBufferDelegate(audioReceiver, queue: audioQueue)
        session.addOutput(audio)
        movie.connection(with: .audio)?.isEnabled = false
    }

    /// Puts the widest camera on `facing` (else the back) in the session, with its widest 1280 × 720 format that reaches
    /// `fps`. Camera queue, inside the configuration. Returns whether the camera or its format changed.
    private func useWidestCamera(facing: CameraFacing, fps: Int) throws -> Bool {
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera],
                                                       mediaType: .video, position: .unspecified).devices
        let described = devices.enumerated().map { i, d in
            CameraLensChooser.Camera(index: i, kind: Self.kind(of: d), facing: d.position == .front ? .front : .back,
                                     formats: d.formats.enumerated().map { j, f in
                                         let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                                         return CameraLensChooser.Format(index: j, width: Int(dims.width), height: Int(dims.height),
                                                                         fieldOfView: Double(f.videoFieldOfView),
                                                                         maxFrameRate: f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
                                     })
        }
        guard let choice = CameraLensChooser.choose(described, facing: facing, fps: fps)
                ?? CameraLensChooser.choose(described, facing: .back, fps: fps) else {
            throw NSError(domain:"Camera",code:1,userInfo:[NSLocalizedDescriptionKey:tr("Use an iPhone with a rear camera to record.")])
        }
        let device = devices[choice.camera]
        var changed = false
        let current = session.inputs.compactMap { $0 as? AVCaptureDeviceInput }.first { $0.device.hasMediaType(.video) }
        if current?.device.uniqueID != device.uniqueID {
            if let current { session.removeInput(current) }
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                if let current, session.canAddInput(current) { session.addInput(current) }
                throw CocoaError(.featureUnsupported)
            }
            session.addInput(input)
            changed = true
        }
        if device.position == .front, AVCaptureDevice.centerStageControlMode != .app || AVCaptureDevice.isCenterStageEnabled {
            // Center Stage crops and pans to follow faces: a picture that moves by itself is no use for movement.
            AVCaptureDevice.centerStageControlMode = .app
            AVCaptureDevice.isCenterStageEnabled = false
        }
        if let i = choice.format {
            let format = device.formats[i]
            if device.activeFormat != format {
                try device.lockForConfiguration()
                device.activeFormat = format
                device.unlockForConfiguration()
                changed = true
            }
        } else if session.sessionPreset != .hd1280x720, session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
            changed = true
        }
        if (try? device.lockForConfiguration()) != nil {
            // Straight lines stay straight on the ultra-wide lens; no digital zoom.
            if device.isGeometricDistortionCorrectionSupported { device.isGeometricDistortionCorrectionEnabled = true }
            if device.videoZoomFactor != 1, device.minAvailableVideoZoomFactor <= 1 { device.videoZoomFactor = 1 }
            device.unlockForConfiguration()
        }
        return changed
    }

    /// After a new camera: the movie file in HEVC, and neither the file nor the frames mirrored — the front camera's
    /// video is kept as the camera sees, like the back camera's, so left is the person's left in every file and pose;
    /// only the screen mirrors the picture (LiveCameraView). Camera queue, inside the configuration.
    private func configureConnections() {
        // HEVC: about half the storage of H.264 at the same quality, hardware-decoded during analysis.
        if let c = movie.connection(with:.video), movie.availableVideoCodecTypes.contains(.hevc) {
            movie.setOutputSettings([AVVideoCodecKey:AVVideoCodecType.hevc], for:c)
        }
        for c in [movie.connection(with: .video), video.connection(with: .video)].compactMap({ $0 }) where c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
    }

    private static func kind(of device: AVCaptureDevice) -> String {
        switch device.deviceType {
        case .builtInUltraWideCamera: return "ultraWide"
        case .builtInWideAngleCamera: return "wide"
        case .builtInTrueDepthCamera: return "trueDepth"
        default: return "other"
        }
    }

    private static func lens(of device: AVCaptureDevice) -> CaptureLens {
        let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        return CaptureLens(facing: device.position == .front ? .front : .back, kind: kind(of: device),
                           fieldOfView: Double(device.activeFormat.videoFieldOfView), width: Int(dims.width), height: Int(dims.height))
    }

    /// Seconds into the recording of a host-clock time (nil before the recording started).
    func videoTime(ofHost host: Double) -> Double? {
        recordingStartHost.map { host - $0 }
    }

    /// 30 fps (enough for the 4–14 Hz rhythm band, brighter in dim rooms and half the analysis work
    /// of 60 fps) with exposure capped at 1/60 s so quick hand and foot movements stay sharp; 60 fps when asked
    /// (the hand movements) and the format allows it.
    private static func tuneForMovement(_ device: AVCaptureDevice, fps: Int = 30) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        let rate = ranges.contains(where: { $0.minFrameRate <= Double(fps) && $0.maxFrameRate >= Double(fps) }) ? fps : 30
        let frame = CMTime(value:1, timescale:CMTimeScale(rate))
        if ranges.contains(where: { $0.minFrameRate <= Double(rate) && $0.maxFrameRate >= Double(rate) }) {
            device.activeVideoMinFrameDuration = frame
            device.activeVideoMaxFrameDuration = frame
        }
        let cap = CMTime(value:1, timescale:60)
        if device.isExposureModeSupported(.continuousAutoExposure),
           CMTimeCompare(device.activeFormat.maxExposureDuration, cap) > 0,
           CMTimeCompare(device.activeFormat.minExposureDuration, cap) < 0 {
            device.exposureMode = .continuousAutoExposure
            device.activeMaxExposureDuration = cap
        }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
    }

    /// Landscape tests: keep the capture rotation that gives a level picture, and read the live frames the same way.
    /// `portraitOnly` (the front camera in a portrait test): only the upright angles (90° or 270°, whichever this
    /// camera's sensor needs); the phone lying flat or on its side changes nothing. Main thread.
    private func followRotation(of device: AVCaptureDevice, portraitOnly: Bool = false) {
        rotationPortraitOnly = portraitOnly
        guard rotation == nil || rotationDeviceID != device.uniqueID else { return }
        rotationObservation = nil
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        rotation = coordinator
        rotationDeviceID = device.uniqueID
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] c, _ in
            let angle = c.videoRotationAngleForHorizonLevelCapture
            DispatchQueue.main.async {
                guard let self else { return }
                if self.rotationPortraitOnly && Int(angle.rounded()) % 180 != 90 { return }
                self.captureAngle = angle
                self.orientationLock.lock()
                self.liveOrientation = Self.orientation(forRotation: angle)
                self.orientationLock.unlock()
            }
        }
    }

    /// The image orientation of an unrotated camera frame shown at `angle` degrees clockwise.
    private static func orientation(forRotation angle: CGFloat) -> CGImagePropertyOrientation {
        switch Int((angle.truncatingRemainder(dividingBy: 360) + 360).rounded()) % 360 {
        case 0: return .up
        case 180: return .down
        case 270: return .left
        default: return .right
        }
    }

    /// A landscape test with the phone still upright (or a portrait test: always true).
    var onItsSide: Bool {
        guard landscape else { return true }
        return Int(captureAngle.rounded()) % 180 == 0
    }

    /// `fileName`: the recorded exercise names its files after their segments; nil: `recording-<UUID>.mov`.
    /// Returns false when nothing was started (not running, already recording, no space).
    @discardableResult
    func beginRecording(fileName: String? = nil) -> Bool {
        guard running,!recording,!preparing else { return false }
        recordingStartHost = nil
        do {
            try LocalFiles.prepare()
            let capacity = try LocalFiles.root.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
            guard capacity > 150_000_000 + extraFreeBytes else {
                error = tr("Free up some storage before recording."); return false
            }
            let url = LocalFiles.url(fileName ?? "recording-\(UUID()).mov")
            // Portrait: upright (90°), or the front camera's own upright angle (followRotation).
            let angle = landscape || lens?.facing == .front ? captureAngle : 90
            if let c = movie.connection(with:.video), c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            movie.maxRecordedDuration = CMTime(seconds:maxRecordingSeconds,preferredTimescale:600)
            preparing = true; seconds = 0; completedURL = nil
            movie.startRecording(to:url,recordingDelegate:self)
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func stopRecording() { if movie.isRecording { movie.stopRecording() } }
    /// Motion sensors (no permission prompt; nothing leaves the phone): is the phone held still?
    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] sample, _ in
            guard let self, let sample else { return }
            let r = sample.rotationRate, a = sample.userAcceleration
            let rotation = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
            let acceleration = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            DispatchQueue.main.async {
                let still = self.meter.add(rotationRate: rotation, userAcceleration: acceleration)
                if still != self.steady { self.steady = still }
            }
        }
    }
    func stopSession() {
        sessionGeneration = UUID()
        rotationObservation?.invalidate(); rotationObservation = nil; rotation = nil
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        stopRecording(); timer?.invalidate(); timer = nil
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
        running = false
    }
    var ready: Bool { checks.allClear && checks.missingCriticalJoints.isEmpty && !multiplePeople && steady && onItsSide }


    var guidance: String {
        if !onItsSide { return tr("Turn the phone on its side (landscape) so the whole walking path fits in the picture.") }
        if multiplePeople { return tr("Only the person doing the test should be fully in view.") }
        if !checks.bodyOK { return tr("Bring the whole body into view, head to feet.") }
        if checks.missingCriticalJoints.contains(.nose) { return tr("Keep the head in view.") }
        if !checks.lightingOK { return tr("Try a brighter, evenly lit spot.") }
        if !checks.limbsOK { return tr("Keep both hands and feet in view.") }
        if !checks.framingOK { return tr("Leave more room around the head, hands and feet.") }
        if !steady { return tr("Hold the phone still, or rest it on a stand.") }
        return tr("You’re all set.")
    }
}
extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,didStartRecordingTo fileURL: URL,from connections:[AVCaptureConnection]) {
        let host = LivePipeline.hostNow
        startedRecording(fileURL, host: host, exact: false)
    }

    /// iOS 18: the first frame's own time, for the unattended mode's frame-exact start and beep.
    @available(iOS 18.0, *)
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, startPTS: CMTime, from connections: [AVCaptureConnection]) {
        let host = session.synchronizationClock.map { CMSyncConvertTime(startPTS, from: $0, to: CMClockGetHostTimeClock()).seconds } ?? startPTS.seconds
        startedRecording(fileURL, host: host, exact: true)
    }

    /// Either delegate call (or both) marks the recording as started, once.
    private func startedRecording(_ fileURL: URL, host: Double, exact: Bool) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { self.onFile?(.started(fileURL, host: host, exact: exact)) }
            if exact || self.recordingStartHost == nil || !self.recording { self.recordingStartHost = host }
            guard !self.recording else { return }
            self.preparing = false; self.recording = true; self.began = Date()
            self.meter.beginCounting()
            try? LocalFiles.protect(fileURL)
            if UIApplication.shared.applicationState != .active { self.stopRecording() }
            self.timer = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { [weak self] _ in
                guard let self,let start = self.began else { return }; self.seconds = Date().timeIntervalSince(start)
            }
        }
    }
    func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,from connections:[AVCaptureConnection],error:Error?) {
        let success = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
        let reachedMax = (error as NSError?)?.code == AVError.Code.maximumDurationReached.rawValue
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onFile?(.finished(outputFileURL, success: success, reachedMax: reachedMax)) }
            self.timer?.invalidate();self.timer = nil;self.recording = false;self.preparing = false
            // Before `completedURL`, which the recording screen reacts to.
            self.lastSteadiness = self.meter.finishCounting()
            if success { self.completedURL = outputFileURL }
            else { self.error = error?.localizedDescription ?? tr("We couldn’t finish this recording. Please try again.") }
        }
    }
}
extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        // The picture first, so the screen never waits for the pose model.
        showOnFeeds(sampleBuffer)
        if let live {
            orientationLock.lock()
            let orientation = liveOrientation
            orientationLock.unlock()
            // The pose model on its own queue, one frame at a time, so this queue (and the picture) never waits for it.
            // A frame that comes while the model is busy is skipped for the pose only, as the camera dropped it before
            // when the model ran here (alwaysDiscardsLateVideoFrames); it was still shown, and the movie file has its
            // own output.
            poseLock.lock()
            if poseBusy { poseLock.unlock(); return }
            poseBusy = true
            poseLock.unlock()
            let clock = session.synchronizationClock
            poseQueue.async { [weak self] in
                live.process(sampleBuffer, orientation: orientation, clock: clock)
                guard let self else { return }
                self.poseLock.lock(); self.poseBusy = false; self.poseLock.unlock()
            }
            return
        }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time-lastAnalysis > 0.12, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = time
        orientationLock.lock()
        let orientation = liveOrientation
        orientationLock.unlock()
        let request = VNDetectHumanBodyPoseRequest()
        try? VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation,options:[:]).perform([request])
        let all = request.results ?? []
        // Keep one visible body for the live overlay even if a caregiver briefly
        // enters frame. Pick the observation with the largest recognized-joint
        // footprint, matching MoveWell' single-subject visual behavior.
        let selected = PoseDetection.largestObservation(all)
        let points = selected.map(PoseDetection.points) ?? [:]
        let frame = PoseFrame(timestamp:time,joints:points.mapValues { JointPoint(x:$0.x,y:$0.y,confidence:$0.confidence) })
        let light = PoseDetection.luminance(pixels,orientation:orientation,context:context,points:points)
        let raw = EnvironmentValidator.evaluate(sceneLuma:light,bodyLuma:light,pose:points.isEmpty ? nil : frame)
        history.append(raw); if history.count > 5 { history.removeFirst() }
        // Three consecutive valid observations before the ready state; a missing
        // frame is reflected immediately in QC rather than inventing visibility.
        let stable = history.count >= 3 && history.suffix(3).allSatisfy { $0.allClear && $0.missingCriticalJoints.isEmpty }
        DispatchQueue.main.async {
            self.pose = points.isEmpty ? nil : frame;self.multiplePeople = all.count > 1
            self.checks = raw
            if raw.allClear && !stable { self.checks.framing = 0.8 }
        }
    }
}

/// Hands the microphone's sound to the beep listener (a separate object: the controller is already the video
/// frames' delegate).
final class BeepAudioReceiver: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private weak var owner: CameraController?
    init(owner: CameraController) { self.owner = owner }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let owner else { return }
        owner.beepListener.feed(sampleBuffer, clock: owner.captureClock)
    }
}
