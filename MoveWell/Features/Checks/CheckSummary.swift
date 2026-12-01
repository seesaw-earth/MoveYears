// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What the records add up to, by the published rules (Assessment/Scoring.swift): the falls risk level
// (WFG 2022 = WS/T 887—2026), the SPPB, WHO ICOPE's locomotion screen, sarcopenia case finding (AWGS 2019,
// AWGS 2025 or EWGSOP2), sit-to-stand muscle power (Alcazar), and how each measure changed against its
// measurement error. Only standard values are used (DisplayPolicy.videoEstimatesScore is false in the public
// build).

import Foundation

struct CheckSummary {
    let std: AssessmentStandards
    let person: Person?
    let records: [CheckRecord]

    /// Results combine when they are this close to each other (one assessment, not a mix of seasons).
    static let combineWindow: TimeInterval = 90 * 86_400
    /// Falls risk: reassess at least once a year (WS/T 887 5.3).
    static let fallsDue: TimeInterval = 365 * 86_400

    /// Reads the store, which lives on the main actor (every caller is a view).
    @MainActor init?(store: LocalStore) {
        guard let std = AssessmentStandards.bundled else { return nil }
        self.std = std
        person = store.album.person
        records = (store.album.checks ?? []).sorted { $0.date < $1.date }
    }

    init(std: AssessmentStandards, person: Person?, records: [CheckRecord]) {
        self.std = std
        self.person = person
        self.records = records.sorted { $0.date < $1.date }
    }

    var sex: Sex? { person?.sex }
    var region: StandardsRegion { person?.effectiveRegion ?? .automatic }
    /// "AWGS", "AWGS2025" or "EWGSOP2".
    var sarcopeniaFramework: String { person?.sarcopeniaFramework ?? region.sarcopeniaFramework }

    /// The reference lines shown for a measure on a date: for this sex and age; AWGS 2025's only when it is the
    /// chosen standard (its 65-and-over grip line repeats AWGS 2019's with another meaning).
    func cutoffs(_ measure: String, on date: Date) -> [Cutoff] {
        std.cutoffs(measure: measure, sex: sex, age: age(on: date))
            .filter { $0.framework != "AWGS 2025" || sarcopeniaFramework == "AWGS2025" }
    }

    // MARK: values

    /// The formal result gate: a trial counts — as a value, or as "not able" — only if it ended the protocol's way.
    /// Not: an interrupted trial (the app left the screen, an unattended session stopped while it ran), or one stopped
    /// without a tester's judgement that the person could not do it (stopped, not marked unable). Those are missing,
    /// never 0 points and never a value (plan R-04).
    func eligible(_ r: CheckRecord) -> Bool {
        r.interrupted != true && !(r.stopped == true && r.timed?.unable != true)
    }

    /// The standard (scorable) value of a record: timer, count, entry. In a research build the video estimate
    /// stands in when there is no standard value. nil for a trial that is not eligible.
    func scored(_ r: CheckRecord) -> Double? {
        guard eligible(r) else { return nil }
        if r.timed?.unable == true { return nil }
        // Chair-stand standards (SPPB, STEADI, AWGS, EWGSOP2) assume no help from the arms: a result with the arms
        // is kept and shown, but compared with nothing (the SPPB scores it as unable).
        if [.chair5, .chair30].contains(r.kind), r.conditions?.usedArms == true { return nil }
        switch r.kind {
        case .tug, .chair5, .tugDual:
            if let s = r.timed?.seconds { return s }
        case .walk4m:
            if let s = r.timed?.seconds, s > 0 { return 4 / s }
        case .chair30, .armCurl, .step2min:
            if let c = r.timed?.count { return Double(c) }
        case .grip, .calf, .sitReach, .backScratch:
            return r.timed?.value
        case .frail: return frail(r).map { Double($0.points) }
        case .sarcF: return sarcF(r).map { Double($0.points) }
        case .balance: return balancePoints(r).map(Double.init)
        // A turn each way has no single value: its steps and seconds are shown and exported as they are.
        case .falls, .tremor, .turn180: return nil
        // The neurological tests are recorded for the doctor and never scored.
        case .armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk, .screenTap, .spiral: return nil
        }
        guard DisplayPolicy.videoEstimatesScore, let v = r.video else { return nil }
        switch r.kind {
        case .walk4m: return v.walk?.speed_mps
        case .chair30: return v.chair?.count.map(Double.init)
        default: return v.primary
        }
    }

    /// A value, or an eligible "not able" (which the SPPB scores as 0).
    func counts(_ r: CheckRecord) -> Bool { scored(r) != nil || (r.timed?.unable == true && eligible(r)) }

    func latest(_ kind: CheckKind, before: Date = .distantFuture, scoredOnly: Bool = true, session: UUID? = nil) -> CheckRecord? {
        records.last { $0.kind == kind && $0.date <= before && (session == nil || $0.conditions?.sessionID == session)
            && (!scoredOnly || counts($0)) }
    }

    /// The faster of the 4 m walks (SPPB: better of two) of the latest walking session: its trials only. Records from
    /// before sessions existed have no session; theirs are the walks of the same day that have none either (a
    /// retrospective grouping). `session`: only that session's walks.
    func bestWalk(near date: Date? = nil, session: UUID? = nil) -> CheckRecord? {
        guard let last = latest(.walk4m, before: date ?? .distantFuture, session: session) else { return nil }
        let trials: [CheckRecord]
        if let id = last.conditions?.sessionID {
            trials = records.filter { $0.kind == .walk4m && $0.conditions?.sessionID == id && scored($0) != nil }
        } else {
            trials = records.filter { $0.kind == .walk4m && $0.conditions?.sessionID == nil
                && Calendar.current.isDate($0.date, inSameDayAs: last.date) && scored($0) != nil }
        }
        return trials.max { (scored($0) ?? 0) < (scored($1) ?? 0) } ?? last
    }

    func frail(_ r: CheckRecord) -> FrailResult? {
        guard let a = r.answers?.frail, a.complete else { return nil }
        return Scoring.frail(std, fatigue: a.fatigue!, resistance: a.resistance!, ambulation: a.ambulation!,
                             illnesses: a.illnesses!, weightLoss: a.weightLoss!)
    }

    func sarcF(_ r: CheckRecord) -> SarcFResult? {
        guard let a = r.answers?.sarcF, a.complete else { return nil }
        let calf = latest(.calf).flatMap { abs($0.date.timeIntervalSince(r.date)) < Self.combineWindow ? $0.timed?.value : nil }
        return Scoring.sarcF(std, strength: a.strength!, walking: a.walking!, chair: a.chair!, stairs: a.stairs!, falls: a.falls!,
                             calfCm: calf, sex: sex)
    }

    func balancePoints(_ r: CheckRecord) -> Int? {
        guard let st = r.timed?.stances, !st.isEmpty else { return nil }
        func held(_ s: Stance) -> Double? { st.first { $0.stance == s.rawValue }?.seconds }
        return Scoring.sppbBalancePoints(std, sideBySide: held(.sideBySide), semiTandem: held(.semiTandem), tandem: held(.tandem))
    }

    func stanceSeconds(_ r: CheckRecord, _ s: Stance) -> Double? { r.timed?.stances?.first { $0.stance == s.rawValue }?.seconds }

    /// The dual-task TUG follows an ordinary TUG done the same day, timed by a helper, in 15 seconds or less without a
    /// walking aid (MoveWell's conservative rule: the harder version only when the easier one went well).
    static let dualTaskTUGLimit = 15.0

    /// The record is the dual-task TUG's prerequisite (its ID is kept with the dual-task record).
    func singleTaskTUG(on date: Date = Date()) -> CheckRecord? {
        records.last { r in
            r.kind == .tug && Calendar.current.isDate(r.date, inSameDayAs: date) && scored(r) != nil
                && r.conditions?.tester != .selfAlone && r.conditions?.walkingAid == WalkingAid.none
                && (r.timed?.seconds ?? .infinity) <= Self.dualTaskTUGLimit
        }
    }

    // MARK: falls

    struct FallsResult {
        var risk: FallRisk
        var date: Date?
        var due: Bool
    }

    func falls() -> FallsResult {
        guard let q = latest(.falls, scoredOnly: false), let answers = q.answers?.falls else {
            return FallsResult(risk: FallRisk(level: "incomplete", step: 1, missing: Scoring.keyQuestions, reasons: []), date: nil, due: true)
        }
        let near: (CheckRecord) -> Bool = { abs($0.date.timeIntervalSince(q.date)) <= Self.combineWindow }
        let frailPoints = latest(.frail).flatMap { near($0) ? frail($0)?.points : nil }
        let walk = bestWalk().flatMap { near($0) ? scored($0) : nil }
        let tug = latest(.tug).flatMap { near($0) ? scored($0) : nil }
        let risk = Scoring.fallRisk(std, answers: answers, frailPoints: frailPoints, gaitSpeed: walk, tug: tug)
        return FallsResult(risk: risk, date: q.date, due: Date().timeIntervalSince(q.date) > Self.fallsDue)
    }

    // MARK: SPPB, ICOPE

    struct SPPBParts {
        var balance: CheckRecord?
        var walk: CheckRecord?
        var chair: CheckRecord?
        var result: SPPBResult?
        var missing: [CheckKind]
        /// The three parts come from one session (one battery), not put together from separate sittings.
        var oneSession: Bool {
            guard let s = balance?.conditions?.sessionID else { return false }
            return walk?.conditions?.sessionID == s && chair?.conditions?.sessionID == s
        }
    }

    /// The SPPB from the latest balance, 4 m walk and five chair stands taken within the combine window — a
    /// retrospective summary, which may combine separate sittings (`oneSession` says). `session`: that battery's own
    /// trials only (a guided check's result); a part it lacks is missing, not filled in from another day.
    func sppb(session: UUID? = nil) -> SPPBParts {
        let bal = latest(.balance, session: session), walk = bestWalk(session: session), chair = latest(.chair5, session: session)
        var missing: [CheckKind] = []
        if bal == nil { missing.append(.balance) }
        if walk == nil { missing.append(.walk4m) }
        if chair == nil { missing.append(.chair5) }
        var parts = SPPBParts(balance: bal, walk: walk, chair: chair, result: nil, missing: missing)
        guard missing.isEmpty, let bal, let walk, let chair else { return parts }
        let dates = [bal.date, walk.date, chair.date]
        guard let lo = dates.min(), let hi = dates.max(), hi.timeIntervalSince(lo) <= Self.combineWindow else { return parts }
        let chairTime: Double? = chair.conditions?.usedArms == true || chair.timed?.unable == true ? nil : scored(chair)
        let walkTime: Double? = walk.timed?.unable == true ? nil : walk.timed?.seconds
        parts.result = Scoring.sppb(std, sideBySide: stanceSeconds(bal, .sideBySide), semiTandem: stanceSeconds(bal, .semiTandem),
                                    tandem: stanceSeconds(bal, .tandem), gait4m: walkTime, chair5: chairTime)
        return parts
    }

    /// WHO ICOPE locomotion screen from the latest five chair stands (nil when there is none).
    func icopePositive() -> Bool? {
        guard let r = latest(.chair5) else { return nil }
        let unable = r.timed?.unable == true || r.conditions?.usedArms == true
        return Scoring.icopeLocomotionPositive(std, chair5: unable ? nil : scored(r))
    }

    // MARK: sarcopenia

    func sarcopenia() -> SarcopeniaResult {
        let sf = latest(.sarcF)
        let calfRecord = latest(.calf, scoredOnly: false)
        let anchor = sf?.date ?? calfRecord?.date ?? Date()
        let near: (CheckRecord) -> Bool = { abs($0.date.timeIntervalSince(anchor)) <= Self.combineWindow }
        let chair = latest(.chair5).flatMap { r -> Double? in
            guard near(r) else { return nil }
            // Needing the arms (or not managing) means low strength for the chair-stand criterion.
            if r.timed?.unable == true || r.conditions?.usedArms == true { return 60.01 }
            return scored(r)
        }
        return Scoring.sarcopenia(std, framework: sarcopeniaFramework, sex: sex,
                                  sarcF: sf.flatMap { sarcF($0)?.points },
                                  calfCm: calfRecord.flatMap { near($0) ? $0.timed?.value : nil },
                                  gripKg: latest(.grip).flatMap { near($0) ? $0.timed?.value : nil },
                                  chair5: chair,
                                  gaitSpeed: bestWalk().flatMap { near($0) ? scored($0) : nil },
                                  sppb: sppb().result?.total,
                                  tug: latest(.tug).flatMap { near($0) ? scored($0) : nil },
                                  age: age(on: anchor),
                                  fingerRing: calfRecord.flatMap { near($0) ? $0.timed?.fingerRing : nil })
    }

    // MARK: sit-to-stand muscle power

    /// Relative sit-to-stand power (W/kg) of a chair-stand record (Alcazar 2018 for five stands, 2020 for 30 s),
    /// from the standard result, the body weight on the day (else the profile's), the height and the measured seat
    /// height. nil when any is missing, or the arms were needed.
    func stsPower(_ r: CheckRecord) -> STSPower? {
        guard [.chair5, .chair30].contains(r.kind), eligible(r), r.conditions?.usedArms != true, r.timed?.unable != true,
              let chair = r.conditions?.chairHeightCm else { return nil }
        let mass = r.conditions?.bodyMassKg ?? person?.weightKg
        let height = person?.heightM
        if r.kind == .chair5 {
            return Scoring.sts5Power(time5: r.timed?.seconds, bodyMassKg: mass, heightM: height, chairHeightM: chair / 100)
        }
        return Scoring.sts30Power(count: r.timed?.count, bodyMassKg: mass, heightM: height, chairHeightM: chair / 100)
    }

    /// standards.json measure of a record's sit-to-stand power.
    static func powerMeasure(_ kind: CheckKind) -> String { kind == .chair5 ? "sts5_rel_power_wkg" : "sts30_rel_power_wkg" }

    /// Power change since the previous record of the same test that has a power (only the 30 s test has a published
    /// minimal important difference, by sex: Alcazar 2021).
    func powerChange(_ r: CheckRecord) -> (previous: CheckRecord, result: ChangeResult)? {
        guard let now = stsPower(r)?.relative_wkg,
              let prev = records.last(where: { $0.kind == r.kind && $0.date < r.date && stsPower($0) != nil }),
              let before = stsPower(prev)?.relative_wkg,
              let result = Scoring.change(std, measure: Self.powerMeasure(r.kind), before: before, after: now, sex: sex) else { return nil }
        return (prev, result)
    }

    // MARK: change

    /// Change from the previous scorable record of the same kind, judged against measurement error.
    func change(for r: CheckRecord) -> (previous: CheckRecord, result: ChangeResult)? {
        guard let measure = r.kind.measure, let now = scored(r) else { return nil }
        guard let prev = records.last(where: { $0.kind == r.kind && $0.date < r.date && scored($0) != nil }),
              let before = scored(prev) else { return nil }
        guard let result = Scoring.change(std, measure: measure, before: before, after: now) else { return nil }
        return (prev, result)
    }

    // MARK: references

    /// The age used for reference tables, on the record's date.
    func age(on date: Date) -> Double? { person.map { $0.ageValue(on: date) } }
}
