// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The start of a timed test in the unattended mode: "Ready…", then a short beep with "Go!". The beep is when the
// clock starts (STEADI and the SPPB start timing on Go). The sound comes out of the TV, and AirPlay delays it by a
// fraction of a second, so the phone's microphone listens for the beep itself and notes the moment it is heard in
// the room, on the same clock as the video frames. Nothing is recorded: each short slice of sound is checked for
// the beep's pitch and dropped, and the movie file has no sound track. When the beep is not heard (a quiet TV, a
// noisy room), the start falls back to when the beep was played plus the delay iOS reports for the audio output.

import Foundation
import AVFoundation

/// Plays the start beep (2 kHz, 160 ms) and says when it should be heard.
@MainActor
final class StartBeep {
    nonisolated static let frequency = 2000.0   // also read by the listener on the audio queue
    static let seconds = 0.16

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let frames = AVAudioFrameCount(Self.seconds * format.sampleRate)
        if let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) {
            b.frameLength = frames
            let ramp = Int(0.01 * format.sampleRate)
            if let p = b.floatChannelData?[0] {
                for i in 0..<Int(frames) {
                    let edge = min(1.0, Double(min(i, Int(frames) - 1 - i)) / Double(ramp))
                    p[i] = Float(0.8 * edge * sin(2 * .pi * Self.frequency * Double(i) / format.sampleRate))
                }
            }
            buffer = b
        }
    }

    /// Plays it 0.1 s from now. Returns the host-clock seconds it should be heard, from the reported delays.
    @discardableResult
    func play() -> Double {
        if !engine.isRunning { try? engine.start() }
        let session = AVAudioSession.sharedInstance()
        let delay = 0.1
        let nowHost = CMClockConvertHostTimeToSystemUnits(CMClockGetTime(CMClockGetHostTimeClock()))
        let start = AVAudioTime(hostTime: nowHost + AVAudioTime.hostTime(forSeconds: delay))
        if let buffer {
            player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            player.play(at: start)
        }
        return AVAudioTime.seconds(forHostTime: start.hostTime) + session.outputLatency + session.ioBufferDuration
    }

    func stop() {
        player.stop()
        engine.stop()
    }
}

/// Listens to the microphone's sound (from the capture session, on its clock) for the start beep. Thread-safe: fed
/// on the audio queue, armed and read on the main actor.
final class BeepListener: @unchecked Sendable {
    private let lock = NSLock()
    private var window: (from: Double, to: Double)?
    private var heard: Double?
    private var noise: Double = 1e-6
    private var run = 0
    private var runStart = 0.0

    /// Listen for a beep heard between `from` and `to` (host seconds).
    func arm(from: Double, to: Double) {
        lock.lock(); window = (from, to); heard = nil; run = 0; lock.unlock()
    }

    /// The host seconds the beep was heard, once it has been.
    var heardAt: Double? { lock.lock(); defer { lock.unlock() }; return heard }

    func disarm() { lock.lock(); window = nil; lock.unlock() }

    /// One slice of sound from the capture session's audio output.
    func feed(_ sampleBuffer: CMSampleBuffer, clock: CMClock?) {
        guard let desc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let start = clock.map { CMSyncConvertTime(pts, from: $0, to: CMClockGetHostTimeClock()).seconds } ?? pts.seconds
        let rate = asbd.mSampleRate
        guard rate > 0 else { return }
        var blockBuffer: CMBlockBuffer?
        var list = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil, bufferListOut: &list, bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &blockBuffer)
        guard status == noErr, let data = list.mBuffers.mData else { return }
        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let bytes = Int(asbd.mBitsPerChannel / 8)
        let count = Int(list.mBuffers.mDataByteSize) / max(1, bytes * channels)
        var samples = [Double](repeating: 0, count: count)
        if isFloat && bytes == 4 {
            let p = data.assumingMemoryBound(to: Float.self)
            for i in 0..<count { samples[i] = Double(p[i * channels]) }
        } else if bytes == 2 {
            let p = data.assumingMemoryBound(to: Int16.self)
            for i in 0..<count { samples[i] = Double(p[i * channels]) / 32768 }
        } else {
            return
        }
        analyse(samples, rate: rate, start: start)
    }

    /// Goertzel at the beep's pitch over 5 ms blocks: the beep starts at the first of three loud blocks in a row
    /// (20 times the room's level at that pitch, measured while waiting).
    private func analyse(_ x: [Double], rate: Double, start: Double) {
        lock.lock(); defer { lock.unlock() }
        guard heard == nil else { return }
        let block = max(32, Int(rate * 0.005))
        let k = 2 * cos(2 * .pi * StartBeep.frequency / rate)
        var i = 0
        while i + block <= x.count {
            var s1 = 0.0, s2 = 0.0
            for n in i..<(i + block) {
                let s0 = x[n] + k * s1 - s2
                s2 = s1
                s1 = s0
            }
            let power = (s1 * s1 + s2 * s2 - k * s1 * s2) / Double(block * block)
            let t = start + Double(i) / rate
            if window == nil || t < window!.from {
                // The room's level at this pitch while not listening
                noise = noise * 0.9 + power * 0.1
            } else if t <= window!.to {
                if power > max(noise * 20, 1e-5) {
                    if run == 0 { runStart = t }
                    run += 1
                    if run >= 3 { heard = runStart; return }
                } else {
                    run = 0
                }
            }
            i += block
        }
    }
}
