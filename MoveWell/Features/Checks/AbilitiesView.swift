// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The ability ladder — MoveWell's "milestones". A baby's milestones are gained; an older person's are kept, and
// noticing early when one becomes hard is what matters. Twelve everyday abilities in the order in which they
// usually become difficult (Wloch 2016, Bendayan 2017: stairs, stooping and longer walks first; self-care last,
// Katz 1963). Each is noted as easy, some difficulty, with help or an aid, or not able, with the date; the
// history shows when something changed. Losing a lower rung before the ones above it, or several at once, is a
// reason to see the doctor soon. "Not able to walk 400 m or climb 10 steps" is WS/T 888's motor screen.

import SwiftUI

extension AbilityItem {
    var title: String {
        switch self {
        case .severalFlights: return tr("Climb several flights of stairs without resting")
        case .stoopKneel: return tr("Stoop, kneel or crouch, and get up again")
        case .upFromFloor: return tr("Get up from the floor without help")
        case .walk400m: return tr("Walk 400 metres without resting (about a bus stop or two)")
        case .tenSteps: return tr("Climb 10 steps without help")
        case .carry4kg: return tr("Carry a 4–5 kg bag for a short distance")
        case .chairNoArms: return tr("Stand up from a chair without using the arms")
        case .oneLeg10s: return tr("Stand on one leg for 10 seconds")
        case .walkRoomNoAid: return tr("Walk across a room without holding on or an aid")
        case .bedTransfer: return tr("Get in and out of bed on your own")
        case .dressing: return tr("Get dressed on your own")
        case .bathing: return tr("Bathe or shower on your own")
        }
    }

    /// Items to report without trying them alone.
    var reportOnly: Bool { self == .upFromFloor || self == .oneLeg10s || self == .severalFlights }
}

extension AbilityLevel {
    var title: String {
        switch self {
        case .easily: return tr("Easily")
        case .someDifficulty: return tr("With some difficulty")
        case .withHelp: return tr("Only with help or an aid")
        case .notAble: return tr("Not able")
        }
    }
}

struct AbilitiesView: View {
    @EnvironmentObject private var store: LocalStore
    @State private var editing: AbilityItem?

    var body: some View {
        List {
            Section {
                Text(tr("These usually become difficult in this order, from the top. Note how each one goes now, and again when something changes. Answer from experience: there is no need to try anything risky."))
                    .font(.body)
                if let warning = orderWarning { Label(warning, systemImage: "exclamationmark.circle").font(.body.weight(.semibold)) }
            }
            Section {
                ForEach(AbilityItem.allCases) { item in
                    Button { editing = item } label: { row(item) }
                        .buttonStyle(.plain)
                }
            } footer: {
                Text(tr("Order from studies of how everyday abilities are lost with age (Wloch 2016; Bendayan 2017; Katz 1963). Difficulty walking 400 m or climbing 10 steps is the screening question of WS/T 888—2026: if so, do the Strength and mobility check."))
            }
            if screenPositive {
                Section {
                    Text(tr("Walking 400 metres or climbing 10 steps is difficult: WS/T 888 recommends the short physical performance battery (Strength and mobility in Checks).")).font(.body)
                    SourceChip(id: "WST888")
                }
            }
        }
        .navigationTitle(tr("Abilities"))
        .sheet(item: $editing) { item in
            NavigationStack { AbilityEditor(item: item) }.environmentObject(store)
                .presentationDetents([.medium, .large])
        }
    }

    private var screenPositive: Bool {
        [AbilityItem.walk400m, .tenSteps].contains { (store.latestAbility($0)?.level.rawValue ?? 3) < AbilityLevel.easily.rawValue }
    }

    /// A rung lost (help needed or not able) while a harder one above is still easy: not the usual order.
    private var orderWarning: String? {
        let items = AbilityItem.allCases
        for (i, item) in items.enumerated() {
            guard let e = store.latestAbility(item), e.level.rawValue <= AbilityLevel.withHelp.rawValue else { continue }
            if items.prefix(i).contains(where: { store.latestAbility($0)?.level == .easily }) {
                return tr("“%@” has become hard while harder things are still easy. This is not the usual pattern; please mention it to your doctor.", item.title)
            }
        }
        let recent = store.abilityEntries.filter { Date().timeIntervalSince($0.date) < 90 * 86_400 }
        let worse = Set(recent.compactMap { e -> AbilityItem? in
            let earlier = store.abilityEntries.filter { $0.item == e.item && $0.date < e.date }.max { $0.date < $1.date }
            return earlier.map { $0.level.rawValue > e.level.rawValue } == true ? e.item : nil
        })
        if worse.count >= 3 {
            return tr("Several abilities became harder within three months. Please talk to your doctor soon.")
        }
        return nil
    }

    private func row(_ item: AbilityItem) -> some View {
        let last = store.latestAbility(item)
        return HStack(alignment: .top, spacing: 12) {
            levelMark(last?.level)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.body).foregroundStyle(Color.mgInk)
                if let last {
                    Text(tr("%1$@ · %2$@", last.level.title, L10n.date(last.date))).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text(tr("Not noted yet")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Filled bars for the level (no colours carry meaning).
    private func levelMark(_ level: AbilityLevel?) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(level.map { i < $0.rawValue } == true ? Color.uxChecks : Color.uxChecks.opacity(0.18))
                    .frame(width: 6, height: 22)
            }
        }
        .accessibilityHidden(true)
    }
}

struct AbilityEditor: View {
    let item: AbilityItem
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var level: AbilityLevel = .easily
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        let history = store.abilityEntries.filter { $0.item == item }.sorted { $0.date > $1.date }
        Form {
            Section {
                Text(item.title).font(.title3.weight(.semibold))
                if item.reportOnly {
                    Text(tr("Answer from experience; please don’t try this alone just for the app.")).font(.subheadline).foregroundStyle(.secondary)
                }
                Picker(tr("Now"), selection: $level) {
                    ForEach(AbilityLevel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                DatePicker(tr("Date"), selection: $date, in: ...Date(), displayedComponents: .date)
                TextField(tr("Note (optional)"), text: $note, axis: .vertical)
            }
            Section {
                Button {
                    store.saveAbility(AbilityEntry(date: date, item: item, level: level, note: note))
                    dismiss()
                } label: {
                    Text(tr("Save")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            if !history.isEmpty {
                Section(tr("Earlier")) {
                    ForEach(history) { e in
                        LabeledContent(L10n.date(e.date), value: e.level.title)
                            .swipeActions { Button(tr("Delete"), role: .destructive) { store.deleteAbility(e.id) } }
                    }
                }
            }
        }
        .navigationTitle(tr("Ability"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
        .onAppear { if let last = store.latestAbility(item) { level = last.level } }
    }
}
