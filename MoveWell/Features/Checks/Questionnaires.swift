// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's questionnaires and entered measurements:
//   falls  – the three key questions of the World Falls Guidelines 2022 / WS/T 887—2026 and, when any is yes,
//            how serious the falls were (frailty comes from the FRAIL scale);
//   FRAIL  – Morley 2012 (as used by WS/T 887 appendix B and WS/T 888);
//   SARC-F – Malmstrom & Morley (AWGS 2019 and EWGSOP2 case finding);
//   grip, calf circumference – measured elsewhere, entered here.
// Release note: the Chinese and Spanish wording here are working translations. Before release they must be
// replaced by the validated published versions (e.g. the SARC-F Chinese version approved by its authors, 2023).

import SwiftUI

/// Yes / No as a segmented control, nil until answered.
struct YesNoRow: View {
    let question: String
    var help: String?
    @Binding var value: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).font(.body)
            if let help { Text(help).font(.subheadline).foregroundStyle(.secondary) }
            Picker(question, selection: $value) {
                Text(tr("No")).tag(Bool?.some(false))
                Text(tr("Yes")).tag(Bool?.some(true))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 4)
    }
}

/// Three answers scored 0, 1, 2 (SARC-F).
struct ThreeChoiceRow: View {
    let question: String
    let choices: [String]
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).font(.body)
            Picker(question, selection: $value) {
                ForEach(Array(choices.enumerated()), id: \.offset) { i, c in Text(c).tag(Int?.some(i)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

// MARK: - falls

struct FallsQuestionsView: View {
    var onFinish: (CheckRecord?) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var a = FallAnswers()
    @State private var fallCount = 1

    private var anyKey: Bool { a.anyKey == true }
    private var complete: Bool {
        guard a.anyKey != nil else { return false }
        guard anyKey else { return true }
        if a.fell == true { return a.injury != nil && a.could_not_get_up != nil && a.syncope != nil }
        return true
    }

    var body: some View {
        Form {
            Section {
                YesNoRow(question: tr("Have you fallen in the past 12 months?"),
                         help: tr("A fall means ending up on the floor or a lower level without meaning to, even without injury."),
                         value: $a.fell)
                if a.fell == true {
                    Stepper(value: $fallCount, in: 1...20) {
                        LabeledContent(tr("How many times?"), value: "\(fallCount)")
                    }
                }
                YesNoRow(question: tr("Do you feel unsteady when you stand or walk?"), value: $a.unsteady)
                YesNoRow(question: tr("Do you worry about falling?"), value: $a.worried)
            } header: {
                Text(tr("Three questions"))
            } footer: {
                Text(tr("From the World Falls Guidelines (2022) and WS/T 887—2026."))
            }
            if anyKey && a.fell == true {
                Section(tr("About the falls")) {
                    YesNoRow(question: tr("Were you injured in a fall so that you needed medical care?"), value: $a.injury)
                    YesNoRow(question: tr("After a fall, did you need someone’s help to get up, or were you unable to get up?"), value: $a.could_not_get_up)
                    YesNoRow(question: tr("When you fell, did you faint or black out, or are you unsure how it happened?"), value: $a.syncope)
                }
            }
            Section {
                Button { save() } label: {
                    Text(tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(!complete)
            }
        }
        .navigationTitle(tr("Falls questions"))
    }

    private func save() {
        var answers = a
        if answers.fell == true {
            answers.two_or_more = fallCount >= 2
        } else {
            answers.injury = false
            answers.two_or_more = false
            answers.could_not_get_up = false
            answers.syncope = false
        }
        var r = CheckRecord(date: Date(), kind: .falls)
        r.answers = QuestionnaireAnswers(falls: answers)
        r.note = answers.fell == true ? tr("%lld falls in the past 12 months", fallCount) : ""
        store.saveCheck(r)
        onFinish(r)
    }
}

// MARK: - FRAIL

struct FrailView: View {
    var onFinish: (CheckRecord?) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var fatigue: Int?
    @State private var resistance: Bool?
    @State private var ambulation: Bool?
    @State private var illnesses: Set<Int> = []
    @State private var weightLoss: Bool?
    @State private var illnessesAnswered = false

    private var illnessNames: [String] {
        [tr("High blood pressure"), tr("Diabetes"), tr("Cancer (other than a minor skin cancer)"), tr("Chronic lung disease"),
         tr("Heart attack"), tr("Heart failure"), tr("Angina"), tr("Asthma"), tr("Arthritis"), tr("Stroke"), tr("Kidney disease")]
    }

    var body: some View {
        Form {
            Section {
                ThreeChoiceRow(question: tr("In the past four weeks, how much of the time did you feel tired?"),
                               choices: [tr("All or most of the time"), tr("Some of the time"), tr("A little or none of the time")],
                               value: $fatigue)
            }
            Section {
                YesNoRow(question: tr("On your own and without aids, do you have difficulty walking up 10 steps without resting?"), value: $resistance)
                YesNoRow(question: tr("On your own and without aids, do you have difficulty walking 100 metres (about one block)?"), value: $ambulation)
            }
            Section {
                ForEach(Array(illnessNames.enumerated()), id: \.offset) { i, name in
                    Toggle(name, isOn: Binding(get: { illnesses.contains(i) }, set: {
                        illnessesAnswered = true
                        if $0 { illnesses.insert(i) } else { illnesses.remove(i) }
                    }))
                }
                Toggle(tr("None of these"), isOn: Binding(get: { illnessesAnswered && illnesses.isEmpty }, set: {
                    illnessesAnswered = $0
                    if $0 { illnesses = [] }
                }))
            } header: {
                Text(tr("Has a doctor ever told you that you have any of these?"))
            }
            Section {
                YesNoRow(question: tr("Have you lost more than 5% of your weight in the past year without trying?"),
                         help: tr("For example, more than 3.5 kg for someone who weighed 70 kg."), value: $weightLoss)
            } footer: {
                Text(tr("FRAIL scale (Morley 2012), as used in WS/T 887 and WS/T 888."))
            }
            Section {
                Button { save() } label: {
                    Text(tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(fatigue == nil || resistance == nil || ambulation == nil || weightLoss == nil || !illnessesAnswered)
            }
        }
        .navigationTitle(tr("FRAIL scale"))
    }

    private func save() {
        var r = CheckRecord(date: Date(), kind: .frail)
        r.answers = QuestionnaireAnswers(frail: FrailAnswers(fatigue: fatigue == 0, resistance: resistance, ambulation: ambulation,
                                                              illnesses: illnesses.count, weightLoss: weightLoss))
        store.saveCheck(r)
        onFinish(r)
    }
}

// MARK: - SARC-F

struct SarcFView: View {
    var onFinish: (CheckRecord?) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var a = SarcFAnswers()

    var body: some View {
        Form {
            Section {
                ThreeChoiceRow(question: tr("How much difficulty do you have lifting and carrying 4.5 kg (about a 5 kg bag of rice)?"),
                               choices: [tr("None"), tr("Some"), tr("A lot, or unable")], value: $a.strength)
            }
            Section {
                ThreeChoiceRow(question: tr("How much difficulty do you have walking across a room?"),
                               choices: [tr("None"), tr("Some"), tr("A lot, use aids, or unable")], value: $a.walking)
            }
            Section {
                ThreeChoiceRow(question: tr("How much difficulty do you have getting up from a chair or out of bed?"),
                               choices: [tr("None"), tr("Some"), tr("A lot, or unable without help")], value: $a.chair)
            }
            Section {
                ThreeChoiceRow(question: tr("How much difficulty do you have climbing a flight of 10 stairs?"),
                               choices: [tr("None"), tr("Some"), tr("A lot, or unable")], value: $a.stairs)
            }
            Section {
                ThreeChoiceRow(question: tr("How many times have you fallen in the past year?"),
                               choices: [tr("None"), tr("1 to 3 times"), tr("4 times or more")], value: $a.falls)
            } footer: {
                Text(tr("SARC-F (Malmstrom and Morley), the screening step of AWGS 2019 and EWGSOP2."))
            }
            Section {
                Button { save() } label: {
                    Text(tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(!a.complete)
            }
        }
        .navigationTitle(tr("SARC-F"))
    }

    private func save() {
        var r = CheckRecord(date: Date(), kind: .sarcF)
        r.answers = QuestionnaireAnswers(sarcF: a)
        store.saveCheck(r)
        onFinish(r)
    }
}

// MARK: - entered measurements

struct MeasurementEntryView: View {
    let kind: CheckKind
    var onFinish: (CheckRecord?) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var text = ""
    @State private var date = Date()
    /// Calf, AWGS 2025: the finger-ring (Yubi-wakka) self-test instead of the tape.
    @State private var useRing = false
    @State private var ring: String?

    /// The finger-ring test counts only in AWGS 2025, so it is offered only then.
    private var ringOffered: Bool { kind == .calf && store.album.person?.sarcopeniaFramework == "AWGS2025" }
    private var canSave: Bool { useRing ? ring != nil : value != nil }

    private var value: Double? {
        let v = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        guard let v else { return nil }
        let range: ClosedRange<Double> = kind == .grip ? 1...90 : 15...60
        return range.contains(v) ? v : nil
    }

    var body: some View {
        let info = CheckCatalog.info(kind)
        Form {
            Section {
                Text(info.shows).font(.body)
                if kind == .grip {
                    Text(tr("Squeeze as hard as you can, twice with each hand, sitting with the elbow bent at a right angle. Enter the highest reading.")).font(.body).foregroundStyle(.secondary)
                }
            }
            if ringOffered {
                Section {
                    Picker(tr("How it was measured"), selection: $useRing) {
                        Text(tr("Tape measure")).tag(false)
                        Text(tr("Finger ring (no tape)")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            }
            if useRing {
                Section {
                    Text(tr("Sit with the knee bent at a right angle. Make a ring with the thumbs and index fingers of both hands and gently put it around the thickest part of the calf on the non-dominant side (the left for most right-handed people)."))
                        .font(.body)
                    Picker(tr("The calf is"), selection: $ring) {
                        Text(tr("Bigger than the ring")).tag(String?.some("bigger"))
                        Text(tr("Just fits the ring")).tag(String?.some("fits"))
                        Text(tr("Smaller: there is a gap")).tag(String?.some("smaller"))
                    }
                    .pickerStyle(.inline)
                    DatePicker(tr("Measured on"), selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text(tr("Finger-ring (Yubi-wakka) test, Tanaka 2018; a gap is a positive screen in AWGS 2025. The tape measurement is more precise and counts in every standard."))
                }
            } else {
                Section {
                    HStack {
                        TextField(kind == .grip ? tr("kg") : tr("cm"), text: $text)
                            .keyboardType(.decimalPad)
                            .font(.title2)
                        Text(kind == .grip ? tr("kg") : tr("cm")).foregroundStyle(.secondary)
                    }
                    DatePicker(tr("Measured on"), selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text(info.source)
                }
            }
            Section {
                Button {
                    var r = CheckRecord(date: date, kind: kind)
                    r.timed = useRing ? TimedResult(fingerRing: ring) : TimedResult(value: value)
                    store.saveCheck(r)
                    onFinish(r)
                } label: {
                    Text(tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .disabled(!canSave)
            }
        }
        .navigationTitle(info.title)
    }
}
