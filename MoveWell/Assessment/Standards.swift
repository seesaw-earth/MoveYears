// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The published protocols' numbers: cut-offs, SPPB tables, reference values, change thresholds and codes, read
// from Assessment/Resources/standards.json (the same file the Python reference reads). Property names follow the
// JSON keys so no key conversion is involved. Foundation only.

import Foundation

struct StandardSource: Codable, Hashable, Sendable {
    let cite: String
    let url: String
    let basis: String
}

struct Cutoff: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let measure: String
    let op: String
    let value: Double
    let framework: String
    let meaning: String
    let sources: [String]
    let sex: String?
    let note: String?
    /// AWGS 2025's age-specific thresholds: 50–64 and 65 and over (whole years; nil = no limit).
    let age_min: Int?
    let age_max: Int?

    /// An age-limited cut-off applies at that age; without an age, every cut-off does.
    func applies(age: Double?) -> Bool {
        guard let age else { return true }
        return age >= Double(age_min ?? -1) && (age_max.map { age < Double($0 + 1) } ?? true)
    }
}

struct PointRow: Codable, Hashable, Sendable {
    let op: String
    let value: Double
    let points: Int
}

struct TandemRow: Codable, Hashable, Sendable {
    let min_s: Double
    let points: Int
}

struct CategoryRow: Codable, Hashable, Sendable {
    let min: Int
    let label: String
}

struct SPPBTables: Codable, Hashable, Sendable {
    let sources: [String]
    let gait4m_points: [PointRow]
    let chair5_points: [PointRow]
    let tandem_points: [TandemRow]
    let categories_wst888: [CategoryRow]
}

struct NormRow: Codable, Hashable, Sendable {
    let age_min: Int
    let age_max: Int
    let mean: Double?
    let ci_low: Double?
    let ci_high: Double?
    let male: Double?
    let female: Double?

    func value(_ sex: Sex) -> Double? { sex == .male ? male : female }
}

struct NormTable: Codable, Hashable, Sendable {
    let source: String
    let rows: [NormRow]

    func row(age: Double) -> NormRow? {
        let a = Int(age.rounded(.down))
        return rows.first { $0.age_min <= a && a <= $0.age_max }
    }
}

struct Norms: Codable, Hashable, Sendable {
    let tug_mean_s: NormTable
    let gait_speed_mean_mps: NormTable
    let chair30_below_average: NormTable
}

/// Senior Fitness Test reference ranges (standards.json "fitness_norms"): the 25th and 75th percentiles always,
/// the 10th, 50th and 90th when the set publishes them.
struct Percentiles: Codable, Hashable, Sendable {
    let p10: Double?
    let p25: Double
    let p50: Double?
    let p75: Double
    let p90: Double?
}

struct FitnessNormRow: Codable, Hashable, Sendable {
    let age_min: Int
    let age_max: Int
    let male: Percentiles
    let female: Percentiles

    func value(_ sex: Sex) -> Percentiles { sex == .male ? male : female }
}

struct FitnessNormSet: Codable, Hashable, Sendable {
    let source: String
    let population: String
    let rows: [FitnessNormRow]

    func row(age: Double) -> FitnessNormRow? {
        let a = Int(age.rounded(.down))
        return rows.first { $0.age_min <= a && a <= $0.age_max }
    }
}

struct FitnessNormMeasure: Codable, Hashable, Sendable {
    let unit: String
    let higher_is_better: Bool
    let sets: [String: FitnessNormSet]
}

struct FitnessNorms: Codable, Hashable, Sendable {
    /// StandardsRegion raw value → the set used first.
    let preferred: [String: String]
    let measures: [String: FitnessNormMeasure]
}

struct ChangeRule: Codable, Hashable, Sendable {
    let mdc: Double?
    let small: Double?
    let substantial: Double?
    let source: String
    let kind: String
    let mdc_source: String?
    /// kind "mcid_by_sex": the minimal clinically important difference for each sex.
    let mcid_male: Double?
    let mcid_female: Double?
}

struct MeasureCode: Codable, Hashable, Sendable {
    let system: String
    let code: String
    let display: String
    let unit: String
}

enum Sex: String, Codable, CaseIterable, Identifiable, Sendable {
    case female, male
    var id: String { rawValue }
}

struct AssessmentStandards: Codable, Sendable {
    let schema: String
    let sources: [String: StandardSource]
    let cutoffs: [Cutoff]
    let sppb: SPPBTables
    let norms: Norms
    let fitness_norms: FitnessNorms?
    let change: [String: ChangeRule]
    let codes: [String: MeasureCode]

    init(data: Data) throws {
        self = try JSONDecoder().decode(AssessmentStandards.self, from: data)
    }

    /// The copy bundled with the app (MoveWell/Assessment/Resources/standards.json).
    static let bundled: AssessmentStandards? = {
        guard let url = Bundle.main.url(forResource: "standards", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? AssessmentStandards(data: data)
    }()

    func cutoff(_ id: String) -> Cutoff? { cutoffs.first { $0.id == id } }

    static func compare(_ value: Double, _ op: String, _ threshold: Double) -> Bool {
        switch op {
        case "<": return value < threshold
        case "<=": return value <= threshold
        case ">": return value > threshold
        case ">=": return value >= threshold
        case "any": return true
        default: return false
        }
    }

    /// Whether `value` meets cut-off `id` (false for an unknown id).
    func hits(_ id: String, _ value: Double) -> Bool {
        guard let c = cutoff(id) else { return false }
        return Self.compare(value, c.op, c.value)
    }

    /// The cut-offs for one measure that `value` meets (sex-specific ones only for that sex).
    func cutoffsHit(measure: String, value: Double, sex: Sex? = nil, age: Double? = nil) -> [String] {
        cutoffs.filter { c in
            c.measure == measure && (c.sex == nil || c.sex == sex?.rawValue) && c.applies(age: age) && Self.compare(value, c.op, c.value)
        }.map(\.id)
    }

    /// Every cut-off defined for a measure (for drawing reference lines), sex-specific ones only for that sex,
    /// age-limited ones only at that age.
    func cutoffs(measure: String, sex: Sex? = nil, age: Double? = nil) -> [Cutoff] {
        cutoffs.filter { $0.measure == measure && ($0.sex == nil || $0.sex == sex?.rawValue) && $0.applies(age: age) }
    }
}
