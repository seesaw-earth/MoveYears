// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Local notifications about background analysis, only if the person asked for them (the result screen asks once,
// the processing panel has the switch). They say that videos are analysed, or that iOS paused the analysis — never
// a result: a lock screen is not private. Nothing leaves the iPhone; no remote notifications.

import Foundation
import UIKit
import UserNotifications

@MainActor enum AnalysisNotifier {
    static let doneID = "movewell.analysis.done"
    static let pausedID = "movewell.analysis.paused"

    /// The person turned notifications on (and iOS allowed them).
    static var enabled: Bool { UserDefaults.standard.bool(forKey: BackgroundPrefs.notify) }
    /// The person has answered the question once (yes or no); the result screen does not ask again.
    static var asked: Bool { UserDefaults.standard.bool(forKey: BackgroundPrefs.notifyAsked) }

    /// Turns notifications on (asking iOS the first time) or off; returns whether they are on.
    @discardableResult
    static func setEnabled(_ on: Bool) async -> Bool {
        UserDefaults.standard.set(true, forKey: BackgroundPrefs.notifyAsked)
        guard on else {
            UserDefaults.standard.set(false, forKey: BackgroundPrefs.notify)
            return false
        }
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        UserDefaults.standard.set(granted, forKey: BackgroundPrefs.notify)
        return granted
    }

    /// The videos the person was waiting for are analysed.
    static func videosReady(_ count: Int) {
        guard count > 0 else { return }
        post(id: doneID, title: tr("Video analysis finished"),
             body: count == 1 ? tr("Open MoveYears to see the result.") : tr("%lld videos are analysed. Open MoveYears to see the results.", count))
    }

    /// iOS stopped the analysis in the background before it was finished.
    static func pausedByiOS() {
        post(id: pausedID, title: tr("Video analysis paused"),
             body: tr("iOS paused it in the background. It carries on while the iPhone charges, or when you open MoveYears. Nothing is lost."))
    }

    /// The app is open: what the notifications said is on screen now.
    static func clearDelivered() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [doneID, pausedID])
    }

    private static func post(id: String, title: String, body: String) {
        guard enabled, UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil),
                                               withCompletionHandler: nil)
    }
}
