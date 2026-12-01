// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Weekly plans on the Exercise tab (ExercisePlans.swift has the rules):
//
//   PlanWeekCard    — today's card on the Exercise tab: the plan in use and its week as numbered stamps (stamped,
//                     next, to come), what the next session is, and one button — start it — or, with no plan in
//                     use, the way to choose one.
//   PlansSheet      — every plan: the samples that come with the app and the person's own; use one, look inside,
//                     copy a sample, or make one.
//   PlanDetailView  — a plan's sessions in order, each with its exercises: follow any of them; for the person's own
//                     plan, change it (add sessions from a routine or exercise by exercise, reorder, remove).
//
// A session is followed with Follow Along, like a routine; it counts for the week only when the person stamps it at
// the end. The samples say what they are — lists put together by body area, the same for everyone, not chosen for the
// person and not a prescription — and nothing here is a target: a week left unfinished is simply over.

import SwiftUI

// MARK: - The Exercise tab's card

struct PlanWeekCard: View {
    @ObservedObject var plans: ExercisePlans
    @ObservedObject var library: ExerciseLibrary
    /// Opens Follow Along's setup (the scene presents it).
    let follow: (FollowAlongPlan) -> Void
    /// Opens the plans (PlansSheet).
    let browse: () -> Void
    /// With no plan in use: a line about the pinned routine that is gone or empty, if there is one.
    var note: String? = nil

    var body: some View {
        if let plan = plans.active {
            let week = plans.week(of: plan)
            VStack(alignment: .leading, spacing: UXSpace.m) {
                VStack(alignment: .leading, spacing: UXSpace.xs) {
                    Text(tr("This week's plan")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    Text(plan.name).font(.title3.weight(.semibold)).foregroundStyle(Color.uxText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PlanWeekStamps(plan: plan, week: week)
                // The stamps say how far the week is; the sentence is kept for its first and its last state.
                if week.done.isEmpty || week.complete {
                    Text(status(plan, week)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let next = week.next {
                    let count = playable(plan, next)
                    if count > 0 {
                        // What the next session is: how many exercises and about how long (from what can play).
                        Text(length(plan, next)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // The card's one action. Every session and the other plans are one level down (My plans and routines).
                    PrimaryActionButton(title: tr("Start session %lld", next + 1), systemImage: "play.fill") {
                        start(plan, next)
                    }
                    .disabled(count == 0)
                    .accessibilityHint(tr("Opens the Follow Along setup. Nothing starts until you are ready."))
                } else {
                    Button(action: browse) {
                        Label(tr("Sessions and other plans"), systemImage: "list.bullet")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.vertical, UXSpace.xs)
        } else {
            VStack(alignment: .leading, spacing: UXSpace.m) {
                ActionSummaryRow(heading: tr("Choose a plan to start"),
                                 supporting: tr("A few sessions a week, in a set order. Start from a sample plan, or put your own together."))
                if let note {
                    Label(note, systemImage: "exclamationmark.circle")
                        .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PrimaryActionButton(title: tr("Choose a plan"), systemImage: "calendar", action: browse)
            }
            .padding(.vertical, UXSpace.xs)
        }
    }

    private func playable(_ plan: ExercisePlan, _ index: Int) -> Int {
        plan.items(index) { library.exercise($0)?.durationSeconds }.count
    }

    private func start(_ plan: ExercisePlan, _ index: Int) {
        guard playable(plan, index) > 0 else { return }
        follow(.session(index, of: plan, library: library))
    }

    /// "6 exercises · About 3 min of movement · 1 min of rest": the session as Follow Along would play it.
    private func length(_ plan: ExercisePlan, _ index: Int) -> String {
        let session = FollowAlongPlan.session(index, of: plan, library: library)
        return tr("%1$lld exercises · %2$@", session.items.count, ExerciseTime.estimate(session.items, pace: session.pace))
    }

    /// The week in words (the stamps say it in pictures).
    private func status(_ plan: ExercisePlan, _ week: PlanWeek) -> String {
        if week.complete { return tr("All %lld sessions stamped this week. A new week starts again at session 1.", week.total) }
        if week.done.isEmpty { return tr("%lld sessions this week, in order. You stamp each one when you have done it.", week.total) }
        return tr("Stamped this week: %1$lld of %2$lld sessions.", week.done.count, week.total)
    }
}

/// A plan's sessions as numbered stamps: stamped this week, the next one, to come.
struct PlanWeekStamps: View {
    let plan: ExercisePlan
    let week: PlanWeek
    var size: CGFloat = 40

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<week.total, id: \.self) { i in
                let done = week.done.contains(i)
                VStack(spacing: 3) {
                    ExerciseStamp(day: i + 1, stamped: done, size: size, tilt: ExerciseStampMonth.tilt("\(plan.id)-\(i)"), check: false)
                        .overlay {
                            // The next session: a solid ring around its dashed one (not colour alone).
                            if week.next == i { Circle().strokeBorder(Color.uxText, lineWidth: 2).padding(-4) }
                        }
                    Text(done ? tr("Done") : (week.next == i ? tr("Next") : " "))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(week.next == i ? Color.uxText : Color.uxSupportingText)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(minWidth: size)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Stamped this week: %1$lld of %2$lld sessions.", week.done.count, week.total))
    }
}

// MARK: - Every plan

struct PlansSheet: View {
    @ObservedObject var plans: ExercisePlans
    @ObservedObject var library: ExerciseLibrary
    @ObservedObject var routines: ExerciseRoutines
    /// Opens Follow Along's setup, after this sheet has closed.
    let follow: (FollowAlongPlan) -> Void
    let close: () -> Void
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label {
                        Text(tr("A plan is a few sessions to do in a week, in order. You stamp a session yourself when you have done it; a week left unfinished is simply over, and nothing is lost."))
                            .font(.footnote).foregroundStyle(Color.uxSupportingText)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "info.circle").foregroundStyle(Color.uxExercise)
                    }
                }
                Section {
                    ForEach(ExercisePlanCatalog.samples) { row($0) }
                } header: {
                    Text(tr("Sample plans"))
                } footer: {
                    Text(tr("Put together from the library by body area, the same for everyone: not chosen for you, and not a prescription. Ask your doctor or physiotherapist which movements suit you."))
                }
                Section {
                    ForEach(plans.own) { row($0) }
                    Button {
                        newName = plans.suggestedName()
                        naming = true
                    } label: {
                        Label(tr("New plan"), systemImage: "plus.circle").frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text(tr("My plans"))
                }
                if plans.active != nil {
                    Section {
                        Button(tr("Stop using a plan")) { plans.use(nil) }.frame(minHeight: 44)
                    } footer: {
                        Text(tr("The Exercise screen then shows no plan. Your stamps are kept."))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .mgListBackground()
            .navigationTitle(tr("Weekly plans"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), action: close) }
            }
            .alert(tr("New plan"), isPresented: $naming) {
                TextField(tr("Name"), text: $newName)
                Button(tr("Create")) { plans.create(name: newName) }
                Button(tr("Cancel"), role: .cancel) {}
            } message: {
                Text(tr("Add its sessions next: from your routines, or exercise by exercise."))
            }
            .task { @MainActor in await library.load() }
        }
        .tint(Color.uxExercise)
    }

    private func row(_ plan: ExercisePlan) -> some View {
        let inUse = plans.activeID == plan.id
        return NavigationLink {
            PlanDetailView(planID: plan.id, plans: plans, library: library, routines: routines, follow: { p in
                close()
                follow(p)
            })
        } label: {
            HStack(spacing: 12) {
                Image(systemName: inUse ? "checkmark.circle.fill" : "calendar")
                    .font(.title3).foregroundStyle(Color.uxExercise).frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.name).foregroundStyle(Color.uxText)
                    Text(inUse ? tr("In use · %lld sessions a week", plan.sessions.count) : tr("%lld sessions a week", plan.sessions.count))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - One plan

struct PlanDetailView: View {
    let planID: String
    @ObservedObject var plans: ExercisePlans
    @ObservedObject var library: ExerciseLibrary
    @ObservedObject var routines: ExerciseRoutines
    let follow: (FollowAlongPlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    /// The session exercises are being added to (nil: a new session).
    @State private var addingTo: UUID?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    var body: some View {
        if let plan = plans.plan(planID) {
            content(plan)
        } else {
            ContentUnavailableView(tr("This plan is no longer on this iPhone."), systemImage: "calendar")
                .background(Color.mgPaper)
        }
    }

    private func content(_ plan: ExercisePlan) -> some View {
        let week = plans.week(of: plan)
        let inUse = plans.activeID == plan.id
        return List {
            Section {
                if inUse {
                    PlanWeekStamps(plan: plan, week: week)
                    Text(week.lastWeek > 0 ? tr("Last week: %lld sessions stamped.", week.lastWeek) : tr("This week's stamps. A new week starts again at session 1."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                } else {
                    // The plan just chosen is what the Exercise screen shows: a pinned routine gives up the top (ExerciseToday).
                    Button { plans.use(plan.id); ExerciseLandingMarks.pin(nil) } label: {
                        Label(tr("Use this plan"), systemImage: "checkmark.circle")
                            .font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.uxFilled)
                    .disabled(plan.sessions.isEmpty)
                    Text(tr("It then shows at the top of the Exercise screen, with this week's sessions."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                }
                if plan.sample {
                    Label(tr("A sample plan: the same for everyone, not chosen for you and not a prescription."), systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                    // The copy goes to My plans; if this sample is the plan in use, the copy takes its place.
                    Button { if let copy = plans.copy(plan.id), inUse { plans.use(copy.id) } } label: {
                        Label(tr("Make my own copy to change"), systemImage: "plus.square.on.square").frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                }
            }
            if !plan.sample {
                Section(tr("How to play")) {
                    Picker(tr("Pace"), selection: Binding(get: { plan.pace }, set: { v in change { $0.pace = v } })) {
                        Text(tr("Slower")).tag(FollowAlongPace.slower)
                        Text(tr("Normal")).tag(FollowAlongPace.normal)
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    Stepper(value: Binding(get: { plan.restSeconds }, set: { v in change { $0.restSeconds = v } }), in: 0...120, step: FollowAlong.restStep) {
                        Text(plan.restSeconds == 0 ? tr("Rest between exercises: none")
                                                   : tr("Rest between exercises: %@", ExerciseTime.text(Double(plan.restSeconds))))
                    }
                    .frame(minHeight: 44)
                }
            }
            ForEach(Array(plan.sessions.enumerated()), id: \.element.id) { i, session in
                sessionSection(plan, i, session, week: week, inUse: inUse)
            }
            if !plan.sample {
                Section {
                    if plan.sessions.count < ExercisePlan.maxSessions {
                        Button { addingTo = nil; adding = true } label: {
                            Label(tr("Add a session"), systemImage: "plus.circle").frame(minHeight: 44)
                        }
                        ForEach(routines.routines) { r in
                            Button {
                                change { $0.sessions.append(PlanSession(name: r.name, steps: r.steps.map { RoutineStep(exerciseID: $0.exerciseID, cycles: $0.cycles) })) }
                            } label: {
                                Label(tr("Add “%@” as a session", r.name), systemImage: "list.bullet.rectangle").frame(minHeight: 44)
                            }
                            .disabled(r.steps.isEmpty)
                        }
                    } else {
                        Text(tr("Seven sessions a week at most.")).font(.footnote).foregroundStyle(Color.uxSupportingText)
                    }
                } footer: {
                    Text(tr("Your own plan, in your order. It is not a prescription: ask your doctor or physiotherapist which movements suit you."))
                }
            }
        }
        .listStyle(.insetGrouped)
        .mgListBackground()
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !plan.sample {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { newName = plan.name; renaming = true } label: { Label(tr("Rename"), systemImage: "pencil") }
                        Button { plans.copy(plan.id) } label: { Label(tr("Duplicate"), systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label(tr("Delete plan"), systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(tr("More"))
                }
            }
        }
        .sheet(isPresented: $adding) {
            AddExercisesSheet(library: library) { ids in
                let steps = ids.map { RoutineStep(exerciseID: $0) }
                change { p in
                    if let into = addingTo, let i = p.sessions.firstIndex(where: { $0.id == into }) {
                        p.sessions[i].steps += steps
                    } else if !steps.isEmpty {
                        p.sessions.append(PlanSession(steps: steps))
                    }
                }
            }
        }
        .alert(tr("Rename the plan"), isPresented: $renaming) {
            TextField(tr("Name"), text: $newName)
            Button(tr("Save")) { change { $0.name = newName } }
            Button(tr("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(tr("Delete this plan?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete plan"), role: .destructive) {
                plans.delete(plan.id)
                dismiss()
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("Only the plan and its stamps are deleted; the exercises stay in the library."))
        }
    }

    /// One session: follow it, its exercises, and — for the person's own plan — changing it.
    private func sessionSection(_ plan: ExercisePlan, _ index: Int, _ session: PlanSession, week: PlanWeek, inUse: Bool) -> some View {
        let items = plan.items(index) { library.exercise($0)?.durationSeconds }
        let stamped = inUse && week.done.contains(index)
        // Only the person's own plan can be changed.
        let move: ((IndexSet, Int) -> Void)? = plan.sample ? nil : { from, to in
            change { p in if let i = p.sessions.firstIndex(where: { $0.id == session.id }) { p.sessions[i].steps.move(fromOffsets: from, toOffset: to) } }
        }
        let remove: ((IndexSet) -> Void)? = plan.sample ? nil : { at in
            change { p in if let i = p.sessions.firstIndex(where: { $0.id == session.id }) { p.sessions[i].steps.remove(atOffsets: at) } }
        }
        return Section {
            Button { follow(.session(index, of: plan, library: library)) } label: {
                Label(tr("Follow along"), systemImage: "play.fill").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(Color.uxExercise)
            .disabled(items.isEmpty)
            if stamped {
                Button { plans.unmark(PlanSessionRef(planID: plan.id, session: index)) } label: {
                    Label(tr("Stamped this week · take the stamp back"), systemImage: "seal.fill").font(.footnote).frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
            ForEach(session.steps) { step in
                stepRow(plan, session, step)
            }
            .onMove(perform: move)
            .onDelete(perform: remove)
            if !plan.sample {
                Button { addingTo = session.id; adding = true } label: {
                    Label(tr("Add exercises"), systemImage: "plus.circle").frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                Button(role: .destructive) {
                    change { p in p.sessions.removeAll { $0.id == session.id } }
                } label: {
                    Label(tr("Remove this session"), systemImage: "minus.circle").frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                if index > 0 {
                    Button { change { $0.sessions.swapAt(index, index - 1) } } label: {
                        Label(tr("Move this session earlier"), systemImage: "arrow.up").frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text(ExercisePlans.sessionTitle(plan, index))
        } footer: {
            Text(items.isEmpty ? tr("No exercises yet.") : ExerciseTime.estimate(items, pace: plan.pace))
        }
    }

    private func stepRow(_ plan: ExercisePlan, _ session: PlanSession, _ step: RoutineStep) -> some View {
        let ex = library.exercise(step.exerciseID)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: ex?.position?.symbol ?? "questionmark.circle")
                    .font(.title3).foregroundStyle(Color.uxExercise).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex?.name.current ?? tr("No longer in the library"))
                        .foregroundStyle(ex == nil ? Color.uxSupportingText : Color.uxText)
                    if let ex {
                        Text(plan.sample ? tr("%1$@ · demonstrations: %2$lld", ex.subtitle, step.cycles) : ex.subtitle)
                            .font(.footnote).foregroundStyle(Color.uxSupportingText)
                    }
                }
            }
            if ex != nil, !plan.sample {
                Stepper(value: Binding(get: { step.cycles }, set: { n in change { p in
                    if let i = p.sessions.firstIndex(where: { $0.id == session.id }),
                       let k = p.sessions[i].steps.firstIndex(where: { $0.id == step.id }) {
                        p.sessions[i].steps[k].cycles = min(FollowAlong.maxCycles, max(1, n))
                    }
                } }), in: 1...FollowAlong.maxCycles) {
                    Text(tr("Demonstrations: %lld", step.cycles)).font(.subheadline)
                }
                .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func change(_ edit: (inout ExercisePlan) -> Void) {
        guard var p = plans.plan(planID), !p.sample else { return }
        edit(&p)
        plans.update(p)
    }
}
