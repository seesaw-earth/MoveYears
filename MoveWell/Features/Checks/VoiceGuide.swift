// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's spoken instructions: the test's explanation, "Ready… Go", "Stop", in the app's language. Spoken
// through the .playback audio session so the ring/silent switch does not mute them (many older users keep
// phones on silent), ducking other audio. `onStart` fires when an utterance begins to be heard: the "Go" cue's
// time is taken there, so the video estimate and the helper's timer start from the same moment.

import AVFoundation
import Combine

@MainActor final class VoiceGuide: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    /// Spoken guidance can be turned off in Settings (the words stay on screen).
    static let enabledKey = "voiceGuidance"
    /// Follow Along (the Exercise tab) has its own spoken-cues switch, so its voice does not follow the tests'
    /// setting; the tests' voices always do.
    var respectsSetting = true
    private let synth = AVSpeechSynthesizer()
    private var started: [ObjectIdentifier: () -> Void] = [:]
    private var finished: [ObjectIdentifier: () -> Void] = [:]

    override init() {
        super.init()
        synth.delegate = self
    }

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// The unattended mode also listens for its start beep: speech then shares a play-and-record session that can
    /// still play on the TV (AirPlay, HDMI), and the session stays active between sentences.
    static var listening = false

    static func activateSession() {
        let session = AVAudioSession.sharedInstance()
        let (category, mode, options): (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions) = listening
            ? (.playAndRecord, .default, [.defaultToSpeaker, .allowAirPlay, .allowBluetoothA2DP, .duckOthers])
            : (.playback, .spokenAudio, [.duckOthers])
        // Every sentence comes here. Setting the category again while the session is active reconfigures the audio
        // route on the main thread (iOS warns that it can freeze the screen), so only when it differs. iOS adds
        // implied options (`.duckOthers` brings `.mixWithOthers`), hence "contains", not "equals".
        if session.category != category || session.mode != mode || !session.categoryOptions.isSuperset(of: options) {
            try? session.setCategory(category, mode: mode, options: options)
        }
        try? session.setActive(true)
    }

    private var voice: AVSpeechSynthesisVoice? {
        switch L10n.language {
        case .chinese: return AVSpeechSynthesisVoice(language: "zh-CN")
        case .spanish: return AVSpeechSynthesisVoice(language: "es-ES")
        default: return AVSpeechSynthesisVoice(language: "en-US")
        }
    }

    /// Speaks `text`; `onStart` when it begins (immediately when guidance is off), `onFinish` when done.
    func say(_ text: String, slow: Bool = true, onStart: (() -> Void)? = nil, onFinish: (() -> Void)? = nil) {
        guard Self.enabled || !respectsSetting else {
            onStart?()
            onFinish?()
            return
        }
        Self.activateSession()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        // A little slower than the default for older listeners.
        u.rate = slow ? AVSpeechUtteranceDefaultSpeechRate * 0.88 : AVSpeechUtteranceDefaultSpeechRate
        u.preUtteranceDelay = 0
        let key = ObjectIdentifier(u)
        if let onStart { started[key] = onStart }
        if let onFinish { finished[key] = onFinish }
        speaking = true
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        started = [:]
        finished = [:]
        speaking = false
        if !Self.listening { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in self.started.removeValue(forKey: key)?() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in
            self.finished.removeValue(forKey: key)?()
            if !self.synth.isSpeaking { self.speaking = false }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor in
            self.started.removeValue(forKey: key)
            self.finished.removeValue(forKey: key)
            if !self.synth.isSpeaking { self.speaking = false }
        }
    }
}
