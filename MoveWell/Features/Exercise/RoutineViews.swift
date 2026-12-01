// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A routine's screen (beside the list on iPad, pushed on iPhone): Follow along, what it takes (movement and rest
// apart), the pace and the rest between exercises, and its exercises — each with how many demonstrations to play —
// in the person's order. Add, remove and reorder exercises; rename, duplicate or delete the routine. Everything is
// saved as it is changed (ExerciseRoutines). The person chooses what goes in; nothing is suggested.

import SwiftUI

struct RoutineDetailView: View {
    let routineID: UUID
    @ObservedObject var routines: ExerciseRoutines
    @ObservedObject var library: ExerciseLibrary
    @ObservedObject var notes: ExerciseNotes
    /// Opens Follow Along's setup; the scene presents it (ExerciseWorkspaceState), so a redraw never ends a session.
    let follow: (FollowAlongPlan) -> Void
    /// The routine was deleted (the list clears its selection).
    var onDeleted: () -> Void = {}
    @State private var adding = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @AppStorage(ExerciseLandingMarks.pinnedKey) private var pinnedRaw = ""

    var body: some View {
        if let r = routines.routine(routineID) {
            content(r)
        } else {
            ContentUnavailableView(tr("Choose an exercise"), systemImage: "list.bullet")
                .background(Color.mgPaper)
        }
    }

    private func content(_ r: ExerciseRoutine) -> some View {
        let session = library.session(for: r)
        let missing = r.steps.count - session.items.count
        return List {
            Section {
                Button { follow(.routine(r, library: library)) } label: {
                    Label(tr("Follow along"), systemImage: "play.fill")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.uxFilled)
                .disabled(session.items.isEmpty)
                Text(session.items.isEmpty ? tr("Add exercises to follow along.") : ExerciseTime.estimate(session.items, pace: r.pace))
                    .foregroundStyle(.secondary)
                if missing > 0 {
                    Label(tr("%lld exercises are no longer in the library and are left out.", missing), systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // One routine at most is pinned: it becomes the Exercise screen's "Start my routine".
                Toggle(tr("Show first on the Exercise screen"), isOn: Binding(
                    get: { pinnedRaw == r.id.uuidString },
                    set: { pinnedRaw = $0 ? r.id.uuidString : "" }))
                    .frame(minHeight: 44)
            }
            Section(tr("How to play")) {
                Picker(tr("Pace"), selection: value(\.pace, r)) {
                    Text(tr("Slower")).tag(FollowAlongPace.slower)
                    Text(tr("Normal")).tag(FollowAlongPace.normal)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                Stepper(value: value(\.restSeconds, r), in: 0...120, step: FollowAlong.restStep) {
                    Text(r.restSeconds == 0 ? tr("Rest between exercises: none")
                                            : tr("Rest between exercises: %@", ExerciseTime.text(Double(r.restSeconds))))
                }
                .frame(minHeight: 44)
            }
            Section {
                if r.steps.isEmpty {
                    Text(tr("No exercises yet.")).foregroundStyle(.secondary)
                }
                ForEach(Array(r.steps.enumerated()), id: \.element.id) { i, step in
                    stepRow(step, index: i, count: r.steps.count)
                }
                .onMove { from, to in change { $0.steps.move(fromOffsets: from, toOffset: to) } }
                .onDelete { at in change { $0.steps.remove(atOffsets: at) } }
                Button { adding = true } label: {
                    Label(tr("Add exercises"), systemImage: "plus.circle").frame(minHeight: 44)
                }
            } header: {
                Text(tr("Exercises"))
            } footer: {
                Text(tr("Your own list, in your order. It is not a prescription: ask your doctor or physiotherapist which movements suit you."))
            }
        }
        .listStyle(.insetGrouped)
        .mgListBackground()
        .navigationTitle(r.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !r.steps.isEmpty { EditButton() }
                Menu {
                    Button { newName = r.name; renaming = true } label: { Label(tr("Rename"), systemImage: "pencil") }
                    Button { routines.duplicate(r.id) } label: { Label(tr("Duplicate"), systemImage: "plus.square.on.square") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label(tr("Delete routine"), systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(tr("More"))
            }
        }
        .sheet(isPresented: $adding) {
            AddExercisesSheet(library: library) { ids in change { $0.steps += ids.map { RoutineStep(exerciseID: $0) } } }
        }
        .alert(tr("Rename the routine"), isPresented: $renaming) {
            TextField(tr("Name"), text: $newName)
            Button(tr("Save")) { change { $0.name = newName } }
            Button(tr("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(tr("Delete this routine?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete routine"), role: .destructive) {
                routines.delete(r.id)
                onDeleted()
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("Only the list is deleted; the exercises stay in the library."))
        }
    }

    private func stepRow(_ step: RoutineStep, index: Int, count: Int) -> some View {
        let ex = library.exercise(step.exerciseID)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: ex?.position?.symbol ?? "questionmark.circle")
                    .font(.title3).foregroundStyle(Color.uxExercise).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex?.name.current ?? tr("No longer in the library"))
                        .foregroundStyle(ex == nil ? .secondary : .primary)
                    if let ex { Text(ex.subtitle).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            if let ex {
                Stepper(value: Binding(get: { step.cycles }, set: { n in change { r in
                    if let i = r.steps.firstIndex(where: { $0.id == step.id }) { r.steps[i].cycles = n }
                } }), in: 1...FollowAlong.maxCycles) {
                    Text(tr("Demonstrations: %1$lld · about %2$@", step.cycles,
                            ExerciseTime.text(Double(step.cycles) * ex.durationSeconds)))
                        .font(.subheadline)
                }
                .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 2)
        // Reordering without dragging (VoiceOver, Switch Control).
        .accessibilityAction(named: Text(tr("Move up"))) { if index > 0 { change { $0.steps.swapAt(index, index - 1) } } }
        .accessibilityAction(named: Text(tr("Move down"))) { if index < count - 1 { change { $0.steps.swapAt(index, index + 1) } } }
    }

    // MARK: saving

    private func change(_ edit: (inout ExerciseRoutine) -> Void) {
        guard var r = routines.routine(routineID) else { return }
        edit(&r)
        routines.update(r)
    }

    private func value<T>(_ key: WritableKeyPath<ExerciseRoutine, T>, _ r: ExerciseRoutine) -> Binding<T> {
        Binding(get: { routines.routine(routineID)?[keyPath: key] ?? r[keyPath: key] },
                set: { v in change { $0[keyPath: key] = v } })
    }
}

/// Choose exercises to add, in the order tapped (the number shows the order).
struct AddExercisesSheet: View {
    @ObservedObject var library: ExerciseLibrary
    let add: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [String] = []
    @State private var query = ""
    @State private var position: ExercisePosition?

    private var shown: [Exercise] {
        library.exercises.filter { (position == nil || $0.position == position) && $0.matches(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(tr("Position"), selection: $position) {
                        Text(tr("All")).tag(ExercisePosition?.none)
                        ForEach(ExercisePosition.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                }
                let items = shown
                if items.isEmpty { Text(tr("No exercises match.")).foregroundStyle(.secondary) }
                ForEach(ExerciseArea.allCases) { area in
                    let inArea = items.filter { $0.area == area }
                    if !inArea.isEmpty {
                        Section(area.title) {
                            ForEach(inArea) { row($0) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: Text(tr("Search exercises")))
            .navigationTitle(tr("Add exercises"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chosen.isEmpty ? tr("Add") : tr("Add (%lld)", chosen.count)) {
                        add(chosen)
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .task { await library.load() }
        }
    }

    private func row(_ ex: Exercise) -> some View {
        let order = chosen.firstIndex(of: ex.id)
        return Button {
            if let order { chosen.remove(at: order) } else { chosen.append(ex.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: ex.position?.symbol ?? "figure.stand")
                    .font(.title3).foregroundStyle(Color.uxExercise).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name.current).foregroundStyle(Color.mgInk)
                    Text(ex.subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let order {
                    Text(order + 1, format: .number)
                        .font(.subheadline.weight(.bold)).foregroundStyle(Color.mgPaper)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.uxExercise))
                } else {
                    Image(systemName: "circle").font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(order != nil ? .isSelected : [])
        .accessibilityValue(order.map { tr("Number %lld", $0 + 1) } ?? "")
    }
}
