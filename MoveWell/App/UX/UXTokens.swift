// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Semantic colour roles, spacing and reading profiles. The surfaces and the ink are in Theme.swift; these roles say
// what a colour is FOR, so a text colour is always chosen for the surface it sits on. Each role is a light / dark pair
// with an Increase Contrast variant, and every pair a screen really uses is measured by Checks/contrast-check.py
// against WCAG 2.2: ordinary text ≥ 4.5:1, large text and meaningful non-text marks ≥ 3:1 — in the default, pressed
// and disabled states.
//
// Colour by function (2026-11-29). The app does three things, and each has its own pigment (UXArea):
//   Exercise — vermilion, the colour of a seal's ink: the stamp a person puts on a day they moved;
//   Checks   — indigo: measuring;
//   Records  — teal: looking back over the videos and the trends.
// A screen takes the pigment of the function it belongs to (`.uxArea(_:)`): its primary button, its links, its
// switches, the symbol chips of its rows and the selected tab. A row that leads to another function wears that
// function's chip, so the colour says where a tap goes. Amber is kept for what asks for attention (uxCaution…) and a
// carmine for a real problem (uxAlertText); a status is always words and a symbol, never colour alone.
//
// Chosen for colour vision deficiency, and measured rather than judged by eye (Checks/contrast-check.py): under
// simulated protanopia, deuteranopia and tritanopia (Machado, Oliveira & Fernandes 2009, severity 1.0) any two of the
// three pigments stay at least 8 apart (Euclidean distance in OKLab × 100), in light and dark mode and with Increase
// Contrast — a red-green pair such as the old sage and blush is what this replaces. Vermilion stands in for red, and
// the green is a bluish one: the two substitutions Okabe and Ito's Color Universal Design recommends. The pigments
// are never the only cue: every function also has its own symbol and its name. One pair cannot be kept apart by hue —
// to a protanope vermilion and amber are both a dark yellow — so the caution text is made much darker than the
// vermilion and always carries its symbol.

import SwiftUI

extension Color {
    // MARK: text on the ordinary surfaces (mgPaper, mgCard)

    /// Body text and headings.
    static let uxText = Color(light: 0x3B332D, dark: 0xF3EDE6, lightHigh: 0x231E1A, darkHigh: 0xFFFFFF)
    /// A supporting sentence under a heading. A solid colour that keeps 4.5:1 on paper, card and the soft fills, unlike
    /// the system's translucent secondary label.
    static let uxSupportingText = Color(light: 0x645A51, dark: 0xB5ACA2, lightHigh: 0x3F3832, darkHigh: 0xDDD5CC)
    /// A status that asks for attention (needs review, stopped, experimental): words and an icon, never colour alone.
    /// A dark olive rather than a mustard: see the file comment (vermilion and amber under protanopia).
    static let uxCautionText = Color(light: 0x4A3900, dark: 0xE8C766, lightHigh: 0x2E2300, darkHigh: 0xF3DC9A)
    /// The soft fill behind a caution status.
    static let uxCautionSoft = Color(light: 0xF8E9B9, dark: 0x3D3418, lightHigh: 0xF8E9B9, darkHigh: 0x3D3418)
    /// A small amber mark that is not text: the star of My exercises, a dot on a video, a waiting symbol (≥ 3:1).
    static let uxCautionMark = Color(light: 0x946E0A, dark: 0xE0B64A, lightHigh: 0x6E5100, darkHigh: 0xF0CC6E)
    /// A real problem (the camera stopped, a fall alarm, an emergency sign): carmine, with its symbol and its words.
    static let uxAlertText = Color(light: 0x8A1238, dark: 0xFF9DB0, lightHigh: 0x660B28, darkHigh: 0xFFC2CE)

    // MARK: the three functions' pigments (UXArea)

    /// Exercise — vermilion. Text, symbols and links on paper, a card or a row; the fill of the primary button; the
    /// tint of the switches; the stamp's ink.
    static let uxExercise = Color(light: 0xB5360E, dark: 0xEE6A3A, lightHigh: 0x862506, darkHigh: 0xFF9E7A)
    /// The fill while pressed: a shade further from the label, so pressing never lowers the contrast.
    static let uxExercisePressed = Color(light: 0x972B09, dark: 0xF58A62, lightHigh: 0x6C1D04, darkHigh: 0xFFB79A)
    /// Quiet fills: a symbol's chip, a badge, a selected row.
    static let uxExerciseSoft = Color(light: 0xF9DCCC, dark: 0x4A2617, lightHigh: 0xF9DCCC, darkHigh: 0x4A2617)
    /// Text and symbols on uxExerciseSoft.
    static let uxOnExerciseSoft = Color(light: 0x8A2808, dark: 0xF9C9B3, lightHigh: 0x5E1A04, darkHigh: 0xFFFFFF)

    /// Checks — indigo.
    static let uxChecks = Color(light: 0x3C3D86, dark: 0x8E8ADC, lightHigh: 0x232456, darkHigh: 0xC9C8FA)
    static let uxChecksPressed = Color(light: 0x2F306F, dark: 0xA6A3E8, lightHigh: 0x191A42, darkHigh: 0xDAD9FD)
    static let uxChecksSoft = Color(light: 0xDCDCF2, dark: 0x2A2B57, lightHigh: 0xDCDCF2, darkHigh: 0x2A2B57)
    static let uxOnChecksSoft = Color(light: 0x33347A, dark: 0xD2D1F6, lightHigh: 0x21224F, darkHigh: 0xFFFFFF)

    /// Records — teal.
    static let uxRecords = Color(light: 0x157171, dark: 0x3FA39B, lightHigh: 0x0D5A5A, darkHigh: 0x5CC4BB)
    static let uxRecordsPressed = Color(light: 0x0F5C5C, dark: 0x5BB8B0, lightHigh: 0x084646, darkHigh: 0x7ED6CE)
    static let uxRecordsSoft = Color(light: 0xCDE7E3, dark: 0x123A36, lightHigh: 0xCDE7E3, darkHigh: 0x123A36)
    static let uxOnRecordsSoft = Color(light: 0x0E5959, dark: 0xAEE0DA, lightHigh: 0x083E3E, darkHigh: 0xFFFFFF)

    // MARK: filled controls

    /// Text and symbols on a function's fill (white in light mode, near-black in dark mode, where the pigments are
    /// lighter so that they still read on the dark paper).
    static let uxOnAccent = Color(light: 0xFFFFFF, dark: 0x10100E, lightHigh: 0xFFFFFF, darkHigh: 0x000000)
    /// A strong neutral button (the tests' "Done", "Stop"; the welcome pages' "Continue"): warm ink.
    static let uxInkFill = Color(light: 0x3B332D, dark: 0xF3EDE6, lightHigh: 0x231E1A, darkHigh: 0xFFFFFF)
    /// uxInkFill while pressed.
    static let uxInkFillPressed = Color(light: 0x564C44, dark: 0xD9D2CA, lightHigh: 0x3A3029, darkHigh: 0xE8E1D9)
    /// Text and icons on uxInkFill.
    static let uxOnInk = Color(light: 0xFFFFFF, dark: 0x161513, lightHigh: 0xFFFFFF, darkHigh: 0x000000)
    /// A control that cannot be used right now. Still readable (≥ 4.5:1), so the person can see what it would do.
    static let uxDisabledFill = Color(light: 0xE7E1D9, dark: 0x34312D, lightHigh: 0xDDD5CB, darkHigh: 0x3E3A35)
    static let uxDisabledText = Color(light: 0x5F574F, dark: 0xBDB4AA, lightHigh: 0x3F3832, darkHigh: 0xE0D8CF)
}

extension ShapeStyle where Self == Color {
    static var uxExercise: Color { Color.uxExercise }
    static var uxChecks: Color { Color.uxChecks }
    static var uxRecords: Color { Color.uxRecords }
}

/// One of the app's three functions and its pigment (see the file comment): what a screen draws with. Which
/// function a root tab belongs to is in App/UX/SymbolChip.swift (`UXArea(tab:)`).
enum UXArea: String, Sendable, CaseIterable {
    case exercise, checks, records

    /// Text, symbols and links on paper, a card or a row; the tint of the function's controls.
    var ink: Color {
        switch self {
        case .exercise: return .uxExercise
        case .checks: return .uxChecks
        case .records: return .uxRecords
        }
    }

    /// The fill of the function's primary button (the same pigment as `ink`: it is chosen to carry `onFill`).
    var fill: Color { ink }

    /// The fill while pressed.
    var pressedFill: Color {
        switch self {
        case .exercise: return .uxExercisePressed
        case .checks: return .uxChecksPressed
        case .records: return .uxRecordsPressed
        }
    }

    /// Text and symbols on `fill`.
    var onFill: Color { .uxOnAccent }

    /// Quiet fills: a symbol's chip, a badge, a selected row.
    var soft: Color {
        switch self {
        case .exercise: return .uxExerciseSoft
        case .checks: return .uxChecksSoft
        case .records: return .uxRecordsSoft
        }
    }

    /// Text and symbols on `soft`.
    var onSoft: Color {
        switch self {
        case .exercise: return .uxOnExerciseSoft
        case .checks: return .uxOnChecksSoft
        case .records: return .uxOnRecordsSoft
        }
    }

    /// The function's own symbol: with its name, what says which function this is when the colour cannot.
    var symbol: String {
        switch self {
        case .exercise: return "figure.flexibility"
        case .checks: return "checklist"
        case .records: return "chart.xyaxis.line"
        }
    }
}

private struct UXAreaKey: EnvironmentKey {
    static let defaultValue = UXArea.exercise
}

extension EnvironmentValues {
    /// The function the screen belongs to. The shared controls (the filled button, a folded group, a badge) read it.
    var uxArea: UXArea {
        get { self[UXAreaKey.self] }
        set { self[UXAreaKey.self] = newValue }
    }
}

extension View {
    /// Says which function this screen belongs to: the shared controls take its pigment, and so do the system's own
    /// (links, switches, the toolbar's buttons) through the tint.
    func uxArea(_ area: UXArea) -> some View {
        environment(\.uxArea, area).tint(area.ink)
    }
}

extension Color {
    // MARK: the phase of an exercise, read from across the room (always on a dark screen: the TV, the phone on a stand)

    /// Get ready (amber), moving (green), rest (blue), paused (grey), a problem (red), the rest (near white). Each
    /// is shown with its word and symbol, never by colour alone; the text on them is uxOnPhase. Retuned on 2026-11-29:
    /// the green and the red of before were 2.8 apart under simulated deuteranopia, and the green and the grey 6.0. Now
    /// they also differ in lightness — the green light, the red and the blue deeper, the grey in between — and every
    /// pair is at least 8 apart under protanopia and deuteranopia (Checks/contrast-check.py).
    static let uxPhaseReady = Color(light: 0xF2AE2E, dark: 0xF2AE2E, lightHigh: 0xF7BE4E, darkHigh: 0xF7BE4E)
    static let uxPhaseMoving = Color(light: 0x77E5A2, dark: 0x77E5A2, lightHigh: 0x9BEFBC, darkHigh: 0x9BEFBC)
    static let uxPhaseResting = Color(light: 0x4C9FD6, dark: 0x4C9FD6, lightHigh: 0x5EABE3, darkHigh: 0x5EABE3)
    static let uxPhasePaused = Color(light: 0xA8A49F, dark: 0xA8A49F, lightHigh: 0xB0ACA7, darkHigh: 0xB0ACA7)
    static let uxPhaseProblem = Color(light: 0xE0654F, dark: 0xE0654F, lightHigh: 0xEB7C63, darkHigh: 0xEB7C63)
    static let uxPhaseNeutral = Color(light: 0xEEF4ED, dark: 0xEEF4ED, lightHigh: 0xFFFFFF, darkHigh: 0xFFFFFF)
    static let uxOnPhase = Color(light: 0x14110D, dark: 0x14110D, lightHigh: 0x000000, darkHigh: 0x000000)
}

extension Color {
    // MARK: fixed colours (the same in light and dark mode: they sit on a video, or on a screen that is always dark)

    /// The fall alarm's screen, under white text. The dark red of before was, to a protanope, almost the black of
    /// the screen it replaces (11 apart); this carmine is 24 apart, and the words say what is happening.
    static let uxAlarmFill = Color(light: 0xC0264A, dark: 0xC0264A)
    /// The dot beside "REC": a bright vermilion-red that stays visible on the dark stage with every kind of colour
    /// vision (a pure red is dark to a protanope).
    static let uxRecDot = Color(light: 0xFF5A3C, dark: 0xFF5A3C)
    /// Badges on a video's thumbnail, under white text. They say what kind of video it is with the pigment of the
    /// function it came from — a test (indigo), a recorded exercise (vermilion) — beside the test's name or the
    /// exercise symbol; dark amber for a video without a date.
    static let uxVideoBadgeChecks = Color(light: 0x3C3D86, dark: 0x3C3D86)
    static let uxVideoBadgeExercise = Color(light: 0xB5360E, dark: 0xB5360E)
    static let uxVideoBadgeCaution = Color(light: 0x6E5100, dark: 0x6E5100)
}

extension Color {
    // MARK: the exercise records (the summary, the week, the stamp card: Features/Exercise/ExerciseRecordsViews.swift)

    /// The stamp's ink: the person's own mark on a day. Vermilion, as a seal's — and as everything of Exercise.
    static let uxStampInk = uxExercise
    /// A big row to tick, and its outline while not ticked (the outline is decoration; the dashed circle and the words
    /// say the state).
    static let uxRowFill = Color(light: 0xFFFFFF, dark: 0x24221F, lightHigh: 0xFFFFFF, darkHigh: 0x24221F)
    static let uxRowLine = Color(light: 0xE7DFD4, dark: 0x3A3631, lightHigh: 0xC9BFB2, darkHigh: 0x5A544C)
    /// The results tiles: the phase colours of the far view (the same in light and dark mode), with uxOnPhase text —
    /// time (amber), what played to its end (blue), the week (green).
    static let uxTileTime = uxPhaseReady
    static let uxTilePlayed = uxPhaseResting
    static let uxTileWeek = uxPhaseMoving
}

/// Spacing steps. New layouts use these; old ones keep their numbers until they are migrated.
enum UXSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    /// The smallest touch target anywhere (Apple HIG): 44 × 44 pt.
    static let minTarget: CGFloat = 44
}

/// Where the screen is read from. The sizes are starting points from the roadmap's typography table, to be checked on
/// real screens at real distances — not physical guarantees.
///   handheld — in the hand: system text styles, Dynamic Type as set
///   stand    — the phone on a stand 1–2 m away: larger fixed sizes, still scaled by Dynamic Type (capped)
///   tv       — a TV 2–4 m away: larger again; the phone's text size setting does not apply to the TV
enum UXReading: Sendable {
    case handheld, stand, tv

    /// The roles a screen read from a distance needs.
    enum Role: Sendable { case instruction, supporting, timer, button }

    /// The point size of a role on a stand or a TV (nil: handheld, which uses text styles).
    func points(_ role: Role) -> CGFloat? {
        switch (self, role) {
        case (.handheld, _): return nil
        case (.stand, .instruction): return 32
        case (.stand, .supporting): return 24
        case (.stand, .timer): return 72
        case (.stand, .button): return 26
        case (.tv, .instruction): return 48
        case (.tv, .supporting): return 32
        case (.tv, .timer): return 120
        case (.tv, .button): return 34
        }
    }

    /// The handheld text style of a role.
    func handheldFont(_ role: Role) -> Font {
        switch role {
        case .instruction: return .title3.weight(.semibold)
        case .supporting: return .body
        case .timer: return .system(.largeTitle, design: .rounded).weight(.semibold).monospacedDigit()
        case .button: return .headline
        }
    }

    /// A button's minimum height for this profile.
    var buttonMinHeight: CGFloat {
        switch self {
        case .handheld: return 56
        case .stand: return 72
        case .tv: return 96
        }
    }

    /// The most Dynamic Type may enlarge a fixed size: a stand's 32 pt at AX5 would push the Pause button off screen.
    var maxScale: CGFloat {
        switch self {
        case .handheld: return 3
        case .stand: return 1.6
        case .tv: return 1
        }
    }
}

/// A role's font for a reading profile: text styles in the hand; on a stand, a larger size scaled by the person's text
/// size setting up to a cap; on a TV, the TV size. Instructions, buttons and numbers are SF, never the serif.
struct UXReadingFont: ViewModifier {
    let role: UXReading.Role
    let reading: UXReading
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.font(font)
    }

    private var font: Font {
        guard let points = reading.points(role) else { return reading.handheldFont(role) }
        let size = points * min(max(scale, 1), reading.maxScale)
        switch role {
        case .timer: return .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
        case .instruction, .button: return .system(size: size, weight: .semibold)
        case .supporting: return .system(size: size)
        }
    }
}

extension View {
    /// The font of a reading role for where the screen is read from (UXReading).
    func uxFont(_ role: UXReading.Role, _ reading: UXReading = .handheld) -> some View {
        modifier(UXReadingFont(role: role, reading: reading))
    }
}
