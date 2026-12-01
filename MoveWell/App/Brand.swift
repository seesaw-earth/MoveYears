// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The product's name (2026-11-29): MoveYears · 常动 — a personal movement intelligence platform. "MoveWell" was the
// working name; it remains only where changing it would change what the app IS to its own files or to Xcode: the
// Xcode project, target and module, and the data folder in Application Support. The bundle identifier and the
// background-task identifiers say moveyears (changed the same day, before the first upload: they cannot change after
// it), and so do the repository and its pages (seesaw-earth/MoveYears), which the app's Settings link to. Everything a person reads says MoveYears, or 常动 in Chinese.
//
// Foundation only (and `tr`).

import Foundation

enum Brand {
    /// The name in English and Spanish, on exported files and in file names (Latin letters travel best).
    static let name = "MoveYears"
    /// The name in Chinese.
    static let chineseName = "常动"
    /// The full name, where the product introduces itself: the first screen, About, the TV's waiting screen.
    static let fullName = "MoveYears · 常动"

    /// The name in running text and as a mark, in the app's language: 常动 in Chinese, MoveYears otherwise (the catalog
    /// translates it, like every other text).
    static var localName: String { tr("MoveYears") }

    /// "Understand how you move. Keep doing what you love."
    static var tagline: String { tr("Understand how you move. Keep doing what you love.") }
    /// What kind of product this is.
    static var category: String { tr("Personal Movement Intelligence Platform") }
}
