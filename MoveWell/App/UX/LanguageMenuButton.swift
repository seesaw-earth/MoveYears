// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The app's language, one tap away at the top of every tab: 简体中文 · English · Español, or the same as the iPhone.
// It is the same choice as Settings › Language (AppLanguage, Models/L10n.swift) and takes effect at once — no restart.
// The button shows a globe and the language's own short mark (中, EN, ES), so that someone who cannot read the
// language the app is in can still find their own.

import SwiftUI

struct LanguageMenuButton: View {
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue

    private var chosen: AppLanguage { AppLanguage(rawValue: language) ?? .system }

    var body: some View {
        Menu {
            Picker(tr("Language"), selection: Binding(get: { chosen }, set: { AppLanguage.set($0) })) {
                ForEach(AppLanguage.allCases) { l in Text(l.nativeName).tag(l) }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "globe")
                Text(verbatim: Self.mark(chosen.resolved)).font(.caption.weight(.bold))
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Language"))
        .accessibilityValue(chosen.resolved.nativeName)
    }

    /// The language's own short mark.
    static func mark(_ language: AppLanguage) -> String {
        switch language {
        case .chinese: return "中"
        case .spanish: return "ES"
        case .english, .system: return "EN"
        }
    }
}
