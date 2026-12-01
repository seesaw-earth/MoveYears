// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI

@main struct MoveWellApp: App {
    /// Scene configurations, and on iOS 26 and earlier the TV's own screen (Live/TVDisplay.swift). The app's root
    /// offers no TV screen: only the TV-aware screens do (`.tvAccessory(_:)`); elsewhere the TV mirrors the phone.
    @UIApplicationDelegateAdaptor(MoveWellAppDelegate.self) private var appDelegate
    @StateObject private var store = LocalStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Background-task handlers must be registered before launch finishes.
        BackgroundWork.register()
        AppLanguage.adoptSystemSetting()
        Theme.applyAppearance()
    }

    var body: some Scene {
        WindowGroup {
            // RootView gives each tab and each sheet the pigment of its function (`.uxArea`); until then, Exercise's.
            RootView().environmentObject(store).uxArea(.exercise)
                .alert(tr("Couldn’t complete that action"),isPresented:Binding(get:{store.error != nil},set:{if !$0 {store.error = nil}})) {
                    Button(tr("OK"),role:.cancel) { store.error = nil }
                } message: { Text(store.error ?? "") }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: store.appDidBecomeActive()
            case .background: store.appDidEnterBackground()
            default: break
            }
        }
    }
}
