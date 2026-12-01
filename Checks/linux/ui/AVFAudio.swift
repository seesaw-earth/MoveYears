// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A stand-in for the audio-session notifications Follow Along listens to, for Checks/linux/exercise-ui-typecheck.sh.
import Foundation

public final class AVAudioSession {
    public static let interruptionNotification = Notification.Name("AVAudioSessionInterruptionNotification")
    public enum InterruptionType: UInt, Sendable { case ended = 0, began = 1 }
}
public let AVAudioSessionInterruptionTypeKey = "AVAudioSessionInterruptionTypeKey"
