// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell: the person whose movement is checked. Age and sex select the reference values (Bohannon's TUG and
// gait speed means, STEADI's 30 s chair-stand table); height scales the 4 m walk's video estimate; the walking
// aid is recorded with every test; the region picks which sarcopenia consensus leads the interpretation (all
// relevant cut-offs are always listed with their sources). Foundation only.

import Foundation

enum WalkingAid: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, cane, walker, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return tr("No walking aid")
        case .cane: return tr("Cane or stick")
        case .walker: return tr("Walker or frame")
        case .other: return tr("Other aid")
        }
    }
}

/// Which consensus leads the interpretation. Falls: WFG 2022 and WS/T 887 agree, so both regions use them.
enum StandardsRegion: String, Codable, CaseIterable, Identifiable, Sendable {
    /// AWGS 2019 and the Chinese WS/T 887 / 888 standards.
    case asia
    /// EWGSOP2, STEADI and WHO ICOPE.
    case international
    var id: String { rawValue }
    var title: String {
        switch self {
        case .asia: return tr("Asia (AWGS 2019, WS/T 887/888)")
        case .international: return tr("International (EWGSOP2, STEADI)")
        }
    }
    var sarcopeniaFramework: String { self == .asia ? "AWGS" : "EWGSOP2" }
    /// Chinese → Asia; everything else → International.
    static var automatic: StandardsRegion { L10n.language == .chinese ? .asia : .international }
}

/// The muscle-health standard in Asia: AWGS 2019 (the default, and the basis of WS/T 888) or AWGS 2025, which
/// decides possible sarcopenia by grip strength alone and has thresholds for 50–64.
enum SarcopeniaStandard: String, Codable, CaseIterable, Identifiable, Sendable {
    case awgs2019, awgs2025
    var id: String { rawValue }
    var title: String {
        switch self {
        case .awgs2019: return tr("AWGS 2019 (default, as in WS/T 888)")
        case .awgs2025: return tr("AWGS 2025 (newer: grip strength decides)")
        }
    }
}

struct Person: Codable, Equatable, Sendable {
    var name: String
    var birthday: Date
    var sex: Sex?
    var heightCm: Double?
    var walkingAid: WalkingAid = .none
    /// nil = automatic (from the app's language).
    var region: StandardsRegion?
    /// Body weight (kg), for sit-to-stand muscle power. Each chair-stand result keeps the weight it was done at.
    var weightKg: Double?
    /// Asia only; nil = AWGS 2019.
    var sarcopeniaStandard: SarcopeniaStandard?
    /// The neurological movement tests are offered (off unless turned on: for Parkinson's disease, after a stroke,
    /// multiple sclerosis, nerve damage in the feet, or when a doctor asks).
    var neuroTests: Bool?
    /// Kept for the shared date code (VideoAge); adults have none.
    var dueDate: Date? { nil }

    var effectiveRegion: StandardsRegion { region ?? .automatic }
    var heightM: Double? { heightCm.map { $0 / 100 } }
    /// "AWGS", "AWGS2025" or "EWGSOP2".
    var sarcopeniaFramework: String {
        effectiveRegion == .asia ? (sarcopeniaStandard == .awgs2025 ? "AWGS2025" : "AWGS") : "EWGSOP2"
    }

    /// Whole years on `date`.
    func ageYears(on date: Date = Date()) -> Int {
        let c = Calendar.current.dateComponents([.year], from: Calendar.current.startOfDay(for: birthday),
                                                to: Calendar.current.startOfDay(for: date))
        return max(0, c.year ?? 0)
    }

    /// Age in years with a fraction (reference tables use whole years).
    func ageValue(on date: Date = Date()) -> Double {
        date.timeIntervalSince(Calendar.current.startOfDay(for: birthday)) / (365.2425 * 86_400)
    }

    /// "72 years old". `corrected` is ignored (kept for the shared date code).
    func age(on date: Date, corrected: Bool = true) -> String {
        tr("%lld years old", ageYears(on: date))
    }

    // Shared with the video-date and trend code, which counts age in weeks (MoveGrow counted babies' ages so).
    func chronologicalWeeks(on date: Date) -> Double {
        date.timeIntervalSince(Calendar.current.startOfDay(for: birthday)) / (7 * 86_400)
    }
    func usesCorrectedAge(on date: Date) -> Bool { false }
    func correctedWeeks(on date: Date) -> Double? { nil }
    func analysisWeeks(on date: Date) -> Double { max(0, chronologicalWeeks(on: date)) }

    /// Axis label for an age given in weeks: whole years ("72 y").
    static func weeksLabel(_ weeks: Double) -> String {
        tr("%lld y", Int(max(0, weeks) / 52.1775))
    }
}
