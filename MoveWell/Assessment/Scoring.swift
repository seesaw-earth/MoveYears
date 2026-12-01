// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Scoring and decision rules exactly as published (numbers from standards.json). Mirrors
// Research/elder-assessment/elder/scoring.py; Tests/AssessmentKitTests checks the two agree.
//
// Only values measured the standard way reach these functions in the public build (a helper's timer, a count,
// a confirmed 10 s hold). Video estimates are experimental and are never scored (App/DisplayPolicy.swift).
// Foundation only.

import Foundation

struct SPPBResult: Codable, Hashable, Sendable {
    var balance: Int
    var gait: Int
    var chair: Int
    var total: Int
    var category_wst888: String
    var low_ewgsop2: Bool
    var low_awgs: Bool
}

struct FrailResult: Codable, Hashable, Sendable {
    var points: Int
    var category: String          // robust | prefrail | frail
}

struct SarcFResult: Codable, Hashable, Sendable {
    var points: Int
    var positive: Bool
    var calf_low: Bool?
    var sarccalf_points: Int?
    var sarccalf_positive: Bool?
}

/// The falls questions of WFG 2022 / WS/T 887. Nil = not answered yet. The falls-severity questions are false
/// for a person who has not fallen.
struct FallAnswers: Codable, Hashable, Sendable {
    var fell: Bool?
    var unsteady: Bool?
    var worried: Bool?
    var injury: Bool?
    var two_or_more: Bool?
    var could_not_get_up: Bool?
    var syncope: Bool?

    var anyKey: Bool? {
        guard let fell, let unsteady, let worried else { return nil }
        return fell || unsteady || worried
    }
}

struct FallRisk: Codable, Hashable, Sendable {
    /// low | intermediate | high | incomplete
    var level: String
    var step: Int
    var missing: [String]
    var reasons: [String]
}

struct SarcopeniaResult: Codable, Hashable, Sendable {
    var framework: String
    /// incomplete | not_indicated | needs_strength | screen_positive_strength_ok | possible (AWGS) | probable (EWGSOP2);
    /// AWGS 2025 also at_risk | at_risk_strength_ok | not_applicable_age
    var status: String
    var findings: [String]
    var severity: [String]
}

/// Where a score lies in its age-and-sex group of a Senior Fitness Test norm set.
struct FitnessBand: Codable, Hashable, Sendable {
    /// The norm set (standards.json fitness_norms), e.g. "SFT_US" or "CN_URBAN".
    var normSet: String
    var source: String
    /// below (< 25th percentile) | within (25th–75th, ends included) | above (> 75th)
    var band: String
    var p25: Double
    var p75: Double
    /// "<p10" … "<p90" or ">p90" when the set has the 10th–90th percentiles; nil otherwise.
    var position: String?

    enum CodingKeys: String, CodingKey {
        case normSet = "set", source, band, p25, p75, position
    }
}

/// Mean sit-to-stand muscle power (Alcazar 2018, 2020).
struct STSPower: Codable, Hashable, Sendable {
    var force_n: Double
    var velocity_mps: Double
    var absolute_w: Double
    var relative_wkg: Double
}

struct ChangeResult: Codable, Hashable, Sendable {
    var delta: Double
    /// within_error | small | substantial | beyond_mdc
    var magnitude: String
    /// none | better | worse
    var direction: String
}

enum Scoring {
    // MARK: SPPB

    private static func tablePoints(_ rows: [PointRow], _ value: Double) -> Int {
        for row in rows where row.op == "any" || AssessmentStandards.compare(value, row.op, row.value) {
            return row.points
        }
        return 0
    }

    /// 0–4. A position not held for 10 s ends the balance test (the later ones count 0).
    static func sppbBalancePoints(_ std: AssessmentStandards, sideBySide: Double?, semiTandem: Double?, tandem: Double?) -> Int {
        guard let sideBySide, sideBySide >= 10 else { return 0 }
        guard let semiTandem, semiTandem >= 10 else { return 1 }
        var points = 2
        if let tandem {
            for row in std.sppb.tandem_points where tandem >= row.min_s {
                points += row.points
                break
            }
        }
        return points
    }

    /// 0 if unable (nil), else 1–4 by the faster of two 4 m walks.
    static func sppbGaitPoints(_ std: AssessmentStandards, time4m: Double?) -> Int {
        guard let t = time4m, t > 0 else { return 0 }
        return tablePoints(std.sppb.gait4m_points, t)
    }

    /// 0 if unable, arms needed (nil) or over 60 s; else 1–4.
    static func sppbChairPoints(_ std: AssessmentStandards, time5: Double?) -> Int {
        guard let t = time5, t > 0 else { return 0 }
        return tablePoints(std.sppb.chair5_points, t)
    }

    static func sppb(_ std: AssessmentStandards, sideBySide: Double?, semiTandem: Double?, tandem: Double?,
                     gait4m: Double?, chair5: Double?) -> SPPBResult {
        let b = sppbBalancePoints(std, sideBySide: sideBySide, semiTandem: semiTandem, tandem: tandem)
        let g = sppbGaitPoints(std, time4m: gait4m)
        let c = sppbChairPoints(std, time5: chair5)
        let total = b + g + c
        let category = std.sppb.categories_wst888.first { total >= $0.min }?.label ?? "poor"
        return SPPBResult(balance: b, gait: g, chair: c, total: total, category_wst888: category,
                          low_ewgsop2: std.hits("sppb.ewgsop2", Double(total)), low_awgs: std.hits("sppb.awgs", Double(total)))
    }

    // MARK: questionnaires

    /// FRAIL: `illnesses` counts the 11 listed conditions; 5 or more scores 1.
    static func frail(_ std: AssessmentStandards, fatigue: Bool, resistance: Bool, ambulation: Bool,
                      illnesses: Int, weightLoss: Bool) -> FrailResult {
        let pts = [fatigue, resistance, ambulation, illnesses >= 5, weightLoss].filter { $0 }.count
        let cat = std.hits("frail.frail", Double(pts)) ? "frail" : (std.hits("frail.prefrail", Double(pts)) ? "prefrail" : "robust")
        return FrailResult(points: pts, category: cat)
    }

    /// Items 0–2 each. SARC-CalF adds 10 points when the calf circumference is under the AWGS cut-off.
    static func sarcF(_ std: AssessmentStandards, strength: Int, walking: Int, chair: Int, stairs: Int, falls: Int,
                      calfCm: Double? = nil, sex: Sex? = nil) -> SarcFResult {
        let items = [strength, walking, chair, stairs, falls].map { min(2, max(0, $0)) }
        let pts = items.reduce(0, +)
        var out = SarcFResult(points: pts, positive: std.hits("sarcf", Double(pts)))
        if let calfCm, let sex {
            let low = std.hits("calf.awgs.\(sex.rawValue)", calfCm)
            let calfPts = pts + (low ? 10 : 0)
            out.calf_low = low
            out.sarccalf_points = calfPts
            out.sarccalf_positive = std.hits("sarccalf", Double(calfPts))
        }
        return out
    }

    /// SARC-F falls item: none 0, 1–3 falls 1, 4 or more 2.
    static func sarcFFallsItem(fallsPastYear n: Int) -> Int { n <= 0 ? 0 : (n <= 3 ? 1 : 2) }

    // MARK: falls (WFG 2022 = WS/T 887—2026)

    static let keyQuestions = ["fell", "unsteady", "worried"]
    static let severityQuestions = ["injury", "two_or_more", "could_not_get_up", "syncope"]

    /// Risk level low | intermediate | high, or incomplete with what is still needed. Mobility values must be
    /// standard timed measurements (a helper's timer), never video estimates.
    static func fallRisk(_ std: AssessmentStandards, answers a: FallAnswers, frailPoints: Int?,
                         gaitSpeed: Double?, tug: Double?) -> FallRisk {
        let key: [(String, Bool?)] = [("fell", a.fell), ("unsteady", a.unsteady), ("worried", a.worried)]
        let missingKey = key.filter { $0.1 == nil }.map { $0.0 }
        if !missingKey.isEmpty { return FallRisk(level: "incomplete", step: 1, missing: missingKey, reasons: []) }
        if !key.contains(where: { $0.1 == true }) {
            return FallRisk(level: "low", step: 1, missing: [], reasons: ["no_key_findings"])
        }
        var reasons = key.filter { $0.1 == true }.map { $0.0 }
        let sev: [(String, Bool?)] = [("injury", a.injury), ("two_or_more", a.two_or_more),
                                       ("could_not_get_up", a.could_not_get_up), ("syncope", a.syncope)]
        var missing = sev.filter { $0.1 == nil }.map { $0.0 }
        if frailPoints == nil { missing.append("frail") }
        var severe = sev.filter { $0.1 == true }.map { $0.0 }
        if let frailPoints, std.hits("frail.frail", Double(frailPoints)) { severe.append("frail") }
        if !severe.isEmpty { return FallRisk(level: "high", step: 2, missing: [], reasons: reasons + severe) }
        if !missing.isEmpty { return FallRisk(level: "incomplete", step: 2, missing: missing, reasons: reasons) }
        var impaired: [String] = []
        if let gaitSpeed, std.hits("gait.wfg", gaitSpeed) { impaired.append("gait.wfg") }
        if let tug, std.hits("tug.wfg", tug) { impaired.append("tug.wfg") }
        if gaitSpeed == nil && tug == nil {
            return FallRisk(level: "incomplete", step: 3, missing: ["gait_or_tug"], reasons: reasons)
        }
        if !impaired.isEmpty { return FallRisk(level: "intermediate", step: 3, missing: [], reasons: reasons + impaired) }
        reasons.append("mobility_ok")
        return FallRisk(level: "low", step: 3, missing: [], reasons: reasons)
    }

    // MARK: sarcopenia case finding

    /// framework "AWGS" (AWGS 2019 community pathway), "AWGS2025" or "EWGSOP2" (Find–Assess). Never a diagnosis:
    /// the strongest outcome is "possible" (AWGS) or "probable" (EWGSOP2) sarcopenia, for a clinician to confirm.
    /// AWGS 2025 (needs the age): possible sarcopenia is low grip alone, by age group (50–64, 65 and over); a
    /// positive screen (SARC-F, calf, SARC-CalF, finger-ring "smaller") without it is at_risk (grip not measured)
    /// or at_risk_strength_ok; gait speed, five chair stands and the SPPB are outcomes listed in `severity` that
    /// never change the status; under 50, not_applicable_age.
    static func sarcopenia(_ std: AssessmentStandards, framework: String, sex: Sex?, sarcF: Int? = nil,
                           calfCm: Double? = nil, gripKg: Double? = nil, chair5: Double? = nil,
                           gaitSpeed: Double? = nil, sppb: Int? = nil, tug: Double? = nil,
                           age: Double? = nil, fingerRing: String? = nil) -> SarcopeniaResult {
        var out = SarcopeniaResult(framework: framework, status: "incomplete", findings: [], severity: [])
        if framework == "AWGS2025" {
            guard let age else { return out }
            if age < 50 {
                out.status = "not_applicable_age"
                return out
            }
            let mid = age < 65 ? ".mid" : ""
            var find: [String] = []
            if let sarcF, std.hits("sarcf", Double(sarcF)) { find.append("sarcf") }
            if let calfCm, let sex, std.hits("calf.awgs.\(sex.rawValue)", calfCm) { find.append("calf") }
            if let sarcF, let calfCm, let sex {
                let pts = sarcF + (std.hits("calf.awgs.\(sex.rawValue)", calfCm) ? 10 : 0)
                if std.hits("sarccalf", Double(pts)) { find.append("sarccalf") }
            }
            if fingerRing == "smaller" { find.append("finger_ring") }
            var low = false
            if let gripKg, let sex { low = std.hits("grip.awgs2025\(mid).\(sex.rawValue)", gripKg) }
            out.findings = find + (low ? ["grip.awgs2025\(mid)"] : [])
            let screened = sarcF != nil || calfCm != nil || fingerRing != nil
            if low { out.status = "possible" }
            else if !find.isEmpty { out.status = gripKg == nil ? "at_risk" : "at_risk_strength_ok" }
            else if !screened && gripKg == nil { out.status = "incomplete" }
            else { out.status = "not_indicated" }
            var outcomes: [(String, Double?)] = [("gait.awgs2025\(mid)", gaitSpeed), ("chair5.awgs2025\(mid)", chair5)]
            if mid.isEmpty { outcomes.append(("sppb.awgs2025", sppb.map(Double.init))) }
            for (id, v) in outcomes {
                if let v, std.hits(id, v) { out.severity.append(id) }
            }
            return out
        }
        if framework == "AWGS" {
            var find: [String] = []
            if let sarcF, std.hits("sarcf", Double(sarcF)) { find.append("sarcf") }
            if let calfCm, let sex, std.hits("calf.awgs.\(sex.rawValue)", calfCm) { find.append("calf") }
            if let sarcF, let calfCm, let sex {
                let pts = sarcF + (std.hits("calf.awgs.\(sex.rawValue)", calfCm) ? 10 : 0)
                if std.hits("sarccalf", Double(pts)) { find.append("sarccalf") }
            }
            if sarcF == nil && calfCm == nil { return out }
            out.findings = find
            if find.isEmpty {
                out.status = "not_indicated"
                return out
            }
            var low: [String] = []
            if let gripKg, let sex, std.hits("grip.awgs.\(sex.rawValue)", gripKg) { low.append("grip.awgs") }
            if let chair5, std.hits("chair5.awgs", chair5) { low.append("chair5.awgs") }
            out.findings += low
            if !low.isEmpty { out.status = "possible" }
            else if gripKg == nil && chair5 == nil { out.status = "needs_strength" }
            else { out.status = "screen_positive_strength_ok" }
            if let gaitSpeed, std.hits("gait.awgs", gaitSpeed) { out.severity.append("gait.awgs") }
            if let sppb, std.hits("sppb.awgs", Double(sppb)) { out.severity.append("sppb.awgs") }
            return out
        }
        // EWGSOP2
        guard let sarcF else { return out }
        if !std.hits("sarcf", Double(sarcF)) {
            out.status = "not_indicated"
            return out
        }
        out.findings.append("sarcf")
        var low: [String] = []
        if let gripKg, let sex, std.hits("grip.ewgsop2.\(sex.rawValue)", gripKg) { low.append("grip.ewgsop2") }
        if let chair5, std.hits("chair5.ewgsop2", chair5) { low.append("chair5.ewgsop2") }
        out.findings += low
        if !low.isEmpty { out.status = "probable" }
        else if gripKg == nil && chair5 == nil { out.status = "needs_strength" }
        else { out.status = "screen_positive_strength_ok" }
        for (id, v) in [("gait.ewgsop2", gaitSpeed), ("sppb.ewgsop2", sppb.map(Double.init)), ("tug.ewgsop2", tug)] {
            if let v, std.hits(id, v) { out.severity.append(id) }
        }
        return out
    }

    /// WHO ICOPE step 1: five chair rises without the arms within 14 s? nil = could not do it.
    static func icopeLocomotionPositive(_ std: AssessmentStandards, chair5: Double?) -> Bool {
        guard let chair5 else { return true }
        return std.hits("chair5.icope", chair5)
    }

    // MARK: reference values

    static func tugReference(_ std: AssessmentStandards, age: Double) -> NormRow? { std.norms.tug_mean_s.row(age: age) }

    static func gaitReference(_ std: AssessmentStandards, age: Double, sex: Sex?) -> Double? {
        guard let sex else { return nil }
        return std.norms.gait_speed_mean_mps.row(age: age)?.value(sex)
    }

    /// nil outside 60–94 years or without a sex.
    static func chair30BelowAverage(_ std: AssessmentStandards, age: Double, sex: Sex?, count: Int) -> Bool? {
        guard let sex, let limit = std.norms.chair30_below_average.row(age: age)?.value(sex) else { return nil }
        return Double(count) < limit
    }

    static func chair30Limit(_ std: AssessmentStandards, age: Double, sex: Sex?) -> Int? {
        guard let sex, let limit = std.norms.chair30_below_average.row(age: age)?.value(sex) else { return nil }
        return Int(limit)
    }

    // MARK: Senior Fitness Test norms

    static let percentileKeys = ["p10", "p25", "p50", "p75", "p90"]

    /// The norm sets for a measure, sorted by name (as the Python reference lists them).
    static func fitnessSets(_ std: AssessmentStandards, measure: String) -> [String] {
        guard let m = std.fitness_norms?.measures[measure] else { return [] }
        return m.sets.keys.sorted()
    }

    /// The region's preferred set, or nil when it does not cover the measure (the 30-s chair stand uses the STEADI
    /// table in `norms` for the international region).
    static func preferredFitnessSet(_ std: AssessmentStandards, measure: String, region: String) -> String? {
        guard let want = std.fitness_norms?.preferred[region], fitnessSets(std, measure: measure).contains(want) else { return nil }
        return want
    }

    /// Below / within / above the published normal range (25th–75th percentile, both ends included) of the
    /// person's age-and-sex group; nil outside the table's ages or without a sex.
    static func fitnessBand(_ std: AssessmentStandards, measure: String, set name: String, age: Double, sex: Sex?,
                            value: Double) -> FitnessBand? {
        guard let sex, let normSet = std.fitness_norms?.measures[measure]?.sets[name],
              let row = normSet.row(age: age) else { return nil }
        let pct = row.value(sex)
        let band = value < pct.p25 ? "below" : (value > pct.p75 ? "above" : "within")
        var position: String?
        if let p10 = pct.p10, let p50 = pct.p50, let p90 = pct.p90 {
            position = ">p90"
            for (key, limit) in zip(percentileKeys, [p10, pct.p25, p50, pct.p75, p90]) where value < limit {
                position = "<" + key
                break
            }
        }
        return FitnessBand(normSet: name, source: normSet.source, band: band, p25: pct.p25, p75: pct.p75, position: position)
    }

    // MARK: sit-to-stand muscle power (Alcazar)

    static let g = 9.81

    /// Force 0.9 × body mass × g over the rise from chair height to half the body height, covered in half of each
    /// repetition. nil when an input is missing or not positive, or the chair is at or above half the body height.
    static func stsPower(bodyMassKg: Double?, heightM: Double?, chairHeightM: Double?, repDuration: Double?) -> STSPower? {
        guard let m = bodyMassKg, let h = heightM, let c = chairHeightM, let t = repDuration,
              m > 0, h > 0, c > 0, t > 0 else { return nil }
        let rise = h * 0.5 - c
        guard rise > 0 else { return nil }
        let force = 0.9 * m * g
        let velocity = rise / (t * 0.5)
        let power = force * velocity
        return STSPower(force_n: force, velocity_mps: velocity, absolute_w: power, relative_wkg: power / m)
    }

    /// From the five-repetition chair stand time (Alcazar 2018).
    static func sts5Power(time5: Double?, bodyMassKg: Double?, heightM: Double?, chairHeightM: Double?) -> STSPower? {
        guard let time5, time5 > 0 else { return nil }
        return stsPower(bodyMassKg: bodyMassKg, heightM: heightM, chairHeightM: chairHeightM, repDuration: time5 / 5)
    }

    /// From the 30-s chair stand count (Alcazar 2020).
    static func sts30Power(count: Int?, bodyMassKg: Double?, heightM: Double?, chairHeightM: Double?) -> STSPower? {
        guard let count, count >= 1 else { return nil }
        return stsPower(bodyMassKg: bodyMassKg, heightM: heightM, chairHeightM: chairHeightM, repDuration: 30.0 / Double(count))
    }

    // MARK: change between two sessions

    static let lowerIsBetter: Set<String> = ["tug_s", "chair5_s"]

    /// nil when no published threshold exists for the measure (or, for sex-specific MCIDs, without a sex).
    static func change(_ std: AssessmentStandards, measure: String, before: Double, after: Double,
                       sex: Sex? = nil) -> ChangeResult? {
        guard let rule = std.change[measure] else { return nil }
        let delta = after - before
        let better = lowerIsBetter.contains(measure) ? delta < 0 : delta > 0
        let size = abs(delta), eps = 1e-9
        let magnitude: String
        if rule.kind == "mcid_by_sex" {
            guard let sex, let mcid = sex == .male ? rule.mcid_male : rule.mcid_female else { return nil }
            magnitude = size + eps >= mcid ? "small" : "within_error"
        } else if let mdc = rule.mdc, rule.kind != "meaningful" {
            magnitude = size + eps >= mdc ? "beyond_mdc" : "within_error"
        } else if let substantial = rule.substantial, size + eps >= substantial {
            magnitude = "substantial"
        } else if let small = rule.small, size + eps >= small {
            magnitude = "small"
        } else {
            magnitude = "within_error"
        }
        let direction = magnitude == "within_error" ? "none" : (better ? "better" : "worse")
        return ChangeResult(delta: delta, magnitude: magnitude, direction: direction)
    }
}
