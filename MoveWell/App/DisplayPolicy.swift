// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What the public app does with results that have not been validated.
//
// MoveWell measures the standard way first: a helper's timer, a count, a confirmed ten-second hold, exactly as
// CDC STEADI, the SPPB and WS/T 887 describe. Only those values are compared with published cut-offs and
// combined into the falls risk level, the SPPB or the sarcopenia screen (Features/Checks/CheckSummary.swift).
//
// The video's own estimates (Assessment/Measures.swift: chair-stand times and counts, TUG phases, balance holds
// and sway, walking speed, cadence, arm swing, tremor frequency) are shown, labelled "video estimate
// (experimental)", next to the standard value, and compared with it. They are never scored in the public build:
// their thresholds are engineering priors tested only on synthetic tracks (Research/elder-assessment), and a risk
// level from an unvalidated estimate could mislead (App Store guideline 1.4.1). MOVEWELL_SPEC.md §7 sets the
// validation they must pass first.
//
// A research build for a consented validation study can let video estimates score by adding MOVEWELL_RESEARCH to
// SWIFT_ACTIVE_COMPILATION_CONDITIONS. Checks/static-check.py fails if the shared project does.
//
// MoveGrow's infant movement checks (Motor/, rules.json) describe infants and do not run in the public MoveWell
// build (LocalStore.ruleBook is nil there); a research build runs and shows them (`showsMovementChecks`).

enum DisplayPolicy {
    #if MOVEWELL_RESEARCH
    static let showsMovementChecks = true
    static let videoEstimatesScore = true
    #else
    static let showsMovementChecks = false
    static let videoEstimatesScore = false
    #endif
}
