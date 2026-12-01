// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's profile: name, date of birth, sex, height, weight, usual walking aid, the reference standards and
// whether the neurological movement tests are offered (off unless turned on). Age and sex select reference values,
// height scales the walk's video estimate, height and weight give sit-to-stand muscle power, the aid is recorded
// with each test.

import SwiftUI

struct PersonProfileView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    var firstRun = false
    /// First run: go to the exercises without a profile (nil: not offered).
    var exerciseFirst: (() -> Void)? = nil
    @State private var name = ""
    @State private var birthday = Calendar.current.date(byAdding: .year, value: -70, to: Date()) ?? Date()
    @State private var sex: Sex?
    @State private var heightText = ""
    @State private var aid: WalkingAid = .none
    @State private var region: StandardsRegion?
    @State private var weightText = ""
    @State private var muscleStandard: SarcopeniaStandard = .awgs2019
    @State private var neuro = false

    private var height: Double? {
        let t = heightText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), (100...230).contains(v) else { return nil }
        return v
    }
    private var weight: Double? {
        let t = weightText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), (25...250).contains(v) else { return nil }
        return v
    }
    private var asia: Bool { (region ?? .automatic) == .asia }

    var body: some View {
        Form {
            if firstRun {
                Section {
                    Text(verbatim: Brand.fullName).font(.mgDisplay).foregroundStyle(Color.mgInk)
                    Text(Brand.tagline).font(.body)
                    LanguageRow()
                }
            }
            Section {
                TextField(tr("Name or nickname"), text: $name).textContentType(.givenName).font(.title3)
                DatePicker(tr("Date of birth"), selection: $birthday, in: ...Date(), displayedComponents: .date)
                Picker(tr("Sex"), selection: $sex) {
                    Text(tr("Not set")).tag(Sex?.none)
                    Text(tr("Female")).tag(Sex?.some(.female))
                    Text(tr("Male")).tag(Sex?.some(.male))
                }
                HStack {
                    Text(tr("Height"))
                    Spacer()
                    TextField(tr("cm"), text: $heightText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                    Text(tr("cm")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(tr("Weight"))
                    Spacer()
                    TextField(tr("kg"), text: $weightText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                    Text(tr("kg")).foregroundStyle(.secondary)
                }
            } header: {
                Text(tr("The person doing the checks"))
            } footer: {
                Text(tr("Age and sex choose the reference values for comparison; height helps the video estimate walking speed; height and weight give the muscle power of the chair stands. Everything stays on this iPhone."))
            }
            Section {
                Picker(tr("Usual walking aid"), selection: $aid) {
                    ForEach(WalkingAid.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text(tr("Walking tests are done with the usual aid, and the report says so. The balance test is done without one."))
            }
            Section {
                Picker(tr("Reference standards"), selection: $region) {
                    Text(tr("Automatic (from the app’s language)")).tag(StandardsRegion?.none)
                    ForEach(StandardsRegion.allCases) { Text($0.title).tag(StandardsRegion?.some($0)) }
                }
                if asia {
                    Picker(tr("Muscle health in Asia"), selection: $muscleStandard) {
                        ForEach(SarcopeniaStandard.allCases) { Text($0.title).tag($0) }
                    }
                }
            } footer: {
                Text(asia
                     ? tr("Falls risk follows the World Falls Guidelines, which WS/T 887 shares. For muscle health, AWGS 2019 is the default (WS/T 888 follows it); AWGS 2025 decides possible sarcopenia by grip strength alone and has thresholds from age 50. Reports always list every reference with its source.")
                     : tr("Falls risk follows the World Falls Guidelines, which WS/T 887 shares. For muscle health, Asia uses AWGS 2019 and elsewhere EWGSOP2. Reports always list every reference with its source."))
            }
            if !firstRun {
                Section {
                    Toggle(tr("Neurological movement tests"), isOn: $neuro)
                } footer: {
                    Text(tr("Seven extra tests of the arms, hands, feet and walking, for people with Parkinson’s disease, after a stroke, with multiple sclerosis or with nerve damage in the feet, or when a doctor asks. They are recorded for the doctor and never scored: MoveYears does not say what causes a difference."))
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    Text(firstRun ? tr("Start") : tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!heightText.isEmpty && height == nil)
                          || (!weightText.isEmpty && weight == nil))
            } footer: {
                Text(tr("No account. No automatic uploads. Videos and results stay in this app on this device. Export what you want to keep before changing phones."))
            }
            if firstRun, let exerciseFirst {
                Section {
                    Button(action: exerciseFirst) {
                        Label(tr("Not now: go to the exercises"), systemImage: "figure.flexibility").frame(minHeight: 44)
                    }
                } footer: {
                    Text(tr("The exercises need no profile. The checks ask for it when you first open them."))
                }
            }
        }
        .id(language)
        .navigationTitle(firstRun ? tr("Welcome") : tr("Profile"))
        .onAppear {
            if let p = store.album.person {
                name = p.name
                birthday = p.birthday
                sex = p.sex
                heightText = p.heightCm.map { L10n.number($0, digits: 0) } ?? ""
                aid = p.walkingAid
                region = p.region
                weightText = p.weightKg.map { L10n.number($0, digits: 1) } ?? ""
                muscleStandard = p.sarcopeniaStandard ?? .awgs2019
                neuro = p.neuroTests ?? false
            }
        }
    }

    private func save() {
        let p = Person(name: name.trimmingCharacters(in: .whitespacesAndNewlines), birthday: birthday, sex: sex,
                       heightCm: height, walkingAid: aid, region: region, weightKg: weight,
                       sarcopeniaStandard: asia && muscleStandard == .awgs2025 ? .awgs2025 : nil,
                       neuroTests: neuro ? true : nil)
        do {
            try store.setPerson(p)
            if !firstRun { dismiss() }
        } catch {
            store.error = error.localizedDescription
        }
    }
}
