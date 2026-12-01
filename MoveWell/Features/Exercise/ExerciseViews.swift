// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The Exercise tab, beside Checks: Checks measure (the motor tests), Exercise is for moving every day. Kept apart on
// purpose — nothing here reads a result, and no result picks an exercise.
//
// It opens on today (ExerciseToday.swift, 2026-11-28): one thing to start, chosen from what is on this iPhone — the next
// session of the weekly plan in use, else the pinned routine, else the last routine followed, else the way to choose
// a plan — then this week's days with exercise (marked by the person, no streaks) and two rows that lead one level
// down: the library (the search, seated or standing, the body area, My exercises (starred), then every exercise by body
// area) and the person's own plans and routines (the weekly plans' sheet, My routines). With the recorded exercise
// turned on, a third row asks the scene for the movement trends (this tab reads no recordings). What these animations
// are is said once, then in a line at the foot. An exercise opens the 3D viewer (ExerciseViewer.swift) full
// screen on iPhone, beside the list on iPad; below it, Follow along, the reminder that it is a teaching animation
// and "Done today". A routine opens its own screen (RoutineViews.swift). Follow Along (FollowAlongViews.swift) plays
// one exercise or a routine as a guided session; it records nothing, and can show the person beside the figure with the
// front camera (Features/ExerciseMirror: shown only, never kept).
//
// None of this needs a profile: the tab works before one is made (RootView).

import SwiftUI

struct ExerciseTab: View {
    /// The selection, search, filters, library, marks, routines and the Follow Along cover live in the scene's
    /// workspace (ExerciseWorkspaceState), so a tab switch or a language change keeps them.
    @ObservedObject var workspace: ExerciseWorkspaceState
    var openSettings: () -> Void = {}
    /// Opens the recorded exercises' trends (the scene presents them: this tab reads no recordings or results).
    var openTrends: () -> Void = {}
    @ObservedObject private var library: ExerciseLibrary
    @ObservedObject private var notes: ExerciseNotes
    @ObservedObject private var routines: ExerciseRoutines
    @ObservedObject private var plans: ExercisePlans
    /// The weekly plans (PlansSheet), and a session chosen in it: its setup opens once the sheet has really gone.
    @State private var plansOpen = false
    @State private var pendingPlan: FollowAlongPlan?
    /// Settings › Recorded exercise: the trends are offered only then.
    @AppStorage("exercise.recorded.experimental") private var recordedOffered = false
    /// "About these exercises" opens by itself the first time the tab is opened.
    @AppStorage("exercise.aboutSeen") private var aboutSeen = false
    @State private var about = false
    /// The month's stamp card, from This week.
    @State private var stampCard = false
    @State private var naming = false
    @State private var newName = ""
    @State private var deleting: ExerciseRoutine?
    @AppStorage(ExerciseLandingMarks.pinnedKey) private var pinnedRaw = ""
    @AppStorage(ExerciseLandingMarks.lastKey) private var lastRaw = ""
    /// What was asked for by voice (App/UX/VoiceCommand.swift): this tab carries out today's exercise and the library.
    @ObservedObject private var voice = VoiceCommands.shared

    init(workspace: ExerciseWorkspaceState, openSettings: @escaping () -> Void = {}, openTrends: @escaping () -> Void = {}) {
        _workspace = ObservedObject(wrappedValue: workspace)
        self.openSettings = openSettings
        self.openTrends = openTrends
        _library = ObservedObject(wrappedValue: workspace.library)
        _notes = ObservedObject(wrappedValue: workspace.notes)
        _routines = ObservedObject(wrappedValue: workspace.routines)
        _plans = ObservedObject(wrappedValue: workspace.plans)
    }

    private var selection: String? {
        get { workspace.selection }
        nonmutating set { workspace.selection = newValue }
    }
    private var query: String { workspace.query }
    private var position: ExercisePosition? { workspace.position }
    private var area: ExerciseArea? {
        get { workspace.area }
        nonmutating set { workspace.area = newValue }
    }

    private var filtered: [Exercise] {
        library.exercises.filter { ex in
            (position == nil || ex.position == position) && (area == nil || ex.area == area) && ex.matches(query)
        }
    }

    private var filtering: Bool { workspace.filtering }

    private var landingAction: ExerciseLandingAction {
        ExerciseLandingAction.choose(
            pinned: UUID(uuidString: pinnedRaw), lastUsed: UUID(uuidString: lastRaw),
            routines: routines.routines.map { ExerciseLandingRoutine(id: $0.id, name: $0.name, playable: library.session(for: $0).items.count) },
            library: library.failed ? .failed : (library.exercises.isEmpty ? .loading : .ready))
    }

    var body: some View {
        NavigationSplitView {
            pageList
                .navigationTitle(pageTitle)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if workspace.page == .today {
                            Button(action: openSettings) { Image(systemName: "gearshape") }.accessibilityLabel(tr("Settings"))
                        } else {
                            // One level down: back to today, where a back button is expected.
                            Button { workspace.show(.today) } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.backward").fontWeight(.semibold).accessibilityHidden(true)
                                    Text(tr("Exercise"))
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityLabel(tr("Back to Exercise"))
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { LanguageMenuButton() }
                }
        } detail: {
            if let id = ExerciseRoutine.id(fromTag: selection) {
                RoutineDetailView(routineID: id, routines: routines, library: library, notes: notes, follow: workspace.startFollowAlong) { selection = nil }
            } else if let ex = library.exercise(selection) {
                ExerciseDetailView(exercise: ex, notes: notes, follow: workspace.startFollowAlong)
            } else {
                ContentUnavailableView(tr("Choose an exercise"), systemImage: "figure.flexibility",
                                       description: Text(tr("It plays as a 3D figure you can turn, slow down and zoom.")))
                    .background(Color.mgPaper)
            }
        }
        .tint(Color.uxExercise)
        .task { @MainActor in
            await library.load()
            workspace.validate()
            // A voice request for today's exercise that came before the library was open.
            carryOutVoice()
        }
        .onChange(of: voice.pending, initial: true) { _, _ in carryOutVoice() }
        .onAppear {
            Perf.event("UX destination visible")
            workspace.validate()
            if !aboutSeen { about = true }
        }
        .sheet(isPresented: $about, onDismiss: { aboutSeen = true }) { ExerciseAboutSheet() }
        .sheet(isPresented: $stampCard) {
            ExerciseStampCardView(notes: notes,
                                  names: Dictionary(library.exercises.map { ($0.id, $0.name.current) }, uniquingKeysWith: { a, _ in a })) {
                stampCard = false
            }
        }
        // The weekly plans. A session chosen there opens its setup only once this sheet has really gone (its onDismiss):
        // the scene's cover is never asked for while a sheet is still on its way out.
        .sheet(isPresented: $plansOpen, onDismiss: {
            if let plan = pendingPlan {
                pendingPlan = nil
                workspace.startFollowAlong(plan)
            }
        }) {
            PlansSheet(plans: plans, library: library, routines: routines,
                       follow: { plan in pendingPlan = plan; plansOpen = false },
                       close: { plansOpen = false })
        }
        .alert(tr("New routine"), isPresented: $naming) {
            TextField(tr("Name"), text: $newName)
            Button(tr("Create")) { selection = routines.create(name: newName).tag }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("Choose exercises for your own list, then follow along."))
        }
        .confirmationDialog(tr("Delete this routine?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { r in
            Button(tr("Delete routine"), role: .destructive) {
                if selection == r.tag { selection = nil }
                routines.delete(r.id)
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(tr("Only the list is deleted; the exercises stay in the library."))
        }
    }

    /// Carries out what was asked for by voice and is this tab's: the library, or today's exercise. Today's exercise
    /// is what a tap on the card's button does — it opens Follow Along's setup, where nothing moves until the person is
    /// ready — and only when the card has something to start; otherwise the page itself is the answer (a stamped week,
    /// the way to choose a plan). The first time, "About these exercises" comes first, as it does for a tap.
    private func carryOutVoice() {
        guard let request = voice.pending else { return }
        switch request.landing.step {
        case .exerciseLibrary:
            guard voice.take(request, as: .exercise) != nil else { return }
            workspace.show(.library)
        case .todayExercise:
            // What today offers is known once the library is open; `.task` calls again then.
            guard library.failed || !library.exercises.isEmpty else { return }
            guard voice.take(request, as: .exercise) != nil else { return }
            workspace.show(.today)
            guard aboutSeen, !about, !stampCard, !plansOpen else { return }
            switch todayAction {
            case .planSession(let index):
                if let plan = plans.active { workspace.startFollowAlong(.session(index, of: plan, library: library)) }
            case .routine(let r, _):
                openRoutine(r.id)
            case .none, .plan, .choosePlan:
                break
            }
        default:
            break
        }
    }

    /// The page's own title: the tab's name on today, then what the page holds.
    private var pageTitle: String {
        switch workspace.page {
        case .today: return tr("Exercise")
        case .library: return tr("Exercise library")
        case .mine: return tr("My plans and routines")
        }
    }

    /// Today, or one of the two pages one level down. The search belongs to the library only.
    @ViewBuilder private var pageList: some View {
        switch workspace.page {
        case .today:
            todayList
        case .library:
            libraryList.searchable(text: $workspace.query, prompt: Text(tr("Search exercises")))
        case .mine:
            mineList
        }
    }

    /// What today's card offers (ExerciseTodayAction): the plan's next session, a routine, or the way to a plan.
    private var todayAction: ExerciseTodayAction {
        let plan = plans.active.map { p -> ExerciseTodayPlan in
            let next = plans.week(of: p).next
            let playable = next.map { i in p.items(i) { library.exercise($0)?.durationSeconds }.count } ?? 0
            return ExerciseTodayPlan(next: next, playable: playable)
        }
        return ExerciseTodayAction.choose(plan: plan, landing: landingAction)
    }

    // MARK: Today

    /// One thing to start, this week, and the rows that lead one level down. Nothing else.
    private var todayList: some View {
        List {
            if library.failed {
                Text(tr("The exercise library could not be opened."))
                    .foregroundStyle(.secondary)
            } else if library.exercises.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Section {
                    todayCard
                } header: {
                    Text(tr("Today"))
                }
                Section {
                    ExerciseWeekStrip(days: notes.week()) { stampCard = true }
                }
                Section {
                    pageRow(tr("Exercise library"), tr("%lld exercises, seated or standing", library.exercises.count),
                            symbol: "figure.flexibility") { workspace.show(.library) }
                    pageRow(tr("My plans and routines"), tr("Weekly plans, and your own lists of exercises"),
                            symbol: "calendar") { workspace.show(.mine) }
                    if recordedOffered {
                        // The recorded exercises' measures, day by day (the scene's own screen, on the album). It
                        // leads to Records, so its chip is Records' teal: the colour says where the tap goes.
                        pageRow(tr("Movement trends"), tr("How far you moved in your recorded exercises, day by day."),
                                symbol: UXArea.records.symbol, area: .records, action: openTrends)
                    }
                }
            }
            Section {
                Button { about = true } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle").foregroundStyle(Color.uxExercise).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Teaching animations: not clinically validated, not a prescription."))
                                .foregroundStyle(Color.mgInk)
                            Text(tr("About these exercises"))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.uxExercise)
                        }
                        .font(.footnote)
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .listStyle(.insetGrouped)
        .mgListBackground()
    }

    /// Today's one card: the plan in use (PlanWeekCard — its next session to start, or its stamped week), a routine to
    /// start, or the way to choose a plan.
    @ViewBuilder private var todayCard: some View {
        switch todayAction {
        case .none:
            EmptyView()
        case .planSession, .plan:
            PlanWeekCard(plans: plans, library: library, follow: workspace.startFollowAlong) { plansOpen = true }
        case .choosePlan(let note):
            PlanWeekCard(plans: plans, library: library, follow: workspace.startFollowAlong, browse: { plansOpen = true },
                         note: note.map(landingNote))
        case .routine(let r, let pinned):
            VStack(alignment: .leading, spacing: UXSpace.m) {
                VStack(alignment: .leading, spacing: UXSpace.xs) {
                    Text(pinned ? tr("My routine") : tr("Last routine"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    Text(r.name).font(.title3.weight(.semibold)).foregroundStyle(Color.uxText)
                        .fixedSize(horizontal: false, vertical: true)
                    if let routine = routines.routine(r.id) {
                        Text(ExerciseTime.estimate(library.session(for: routine).items, pace: routine.pace))
                            .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                PrimaryActionButton(title: pinned ? tr("Start my routine") : tr("Open last routine"), systemImage: "play.fill") {
                    openRoutine(r.id)
                }
                .accessibilityHint(tr("Opens the Follow Along setup. Nothing starts until you are ready."))
            }
            .padding(.vertical, UXSpace.xs)
        }
    }

    /// A row that leads one level down (or, for the trends, to the scene's own screen). Its symbol sits on a chip in
    /// the pigment of the function it leads to (Exercise's own unless `area` says otherwise).
    private func pageRow(_ title: String, _ supporting: String, symbol: String, area: UXArea? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                UXSymbolChip(systemImage: symbol, area: area)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold).foregroundStyle(Color.uxText)
                    Text(supporting).font(.footnote).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: The library

    /// Every exercise: seated or standing, the body area, My exercises (starred), then all of them by body area.
    private var libraryList: some View {
        List(selection: $workspace.selection) {
            Section { filters }
            if library.failed {
                Text(tr("The exercise library could not be opened."))
                    .foregroundStyle(.secondary)
            } else if library.exercises.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                let mine = library.exercises.filter { notes.isFavourite($0.id) }
                if !filtering {
                    Section {
                        if mine.isEmpty {
                            Text(tr("Tap the star on an exercise to keep it here."))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ForEach(mine) { row($0, showArea: true) }
                        }
                    } header: { Text(tr("My exercises")) }
                }
                let shown = filtered
                if shown.isEmpty {
                    Text(tr("No exercises match.")).foregroundStyle(.secondary)
                }
                ForEach(ExerciseArea.allCases) { a in
                    let items = shown.filter { $0.area == a }
                    if !items.isEmpty {
                        Section { ForEach(items) { row($0, showArea: false) } } header: { Text(a.title) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .mgListBackground()
    }

    // MARK: My plans and routines

    /// The weekly plans (their own sheet) and My routines.
    private var mineList: some View {
        List(selection: $workspace.selection) {
            Section {
                Button { plansOpen = true } label: {
                    HStack(spacing: 12) {
                        UXSymbolChip(systemImage: plans.active == nil ? "calendar" : "checkmark.circle.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            if let plan = plans.active {
                                let week = plans.week(of: plan)
                                Text(plan.name).foregroundStyle(Color.uxText)
                                Text(tr("Stamped this week: %1$lld of %2$lld sessions.", week.done.count, week.total))
                                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
                            } else {
                                Text(tr("Choose a plan")).foregroundStyle(Color.uxText)
                                Text(tr("A few sessions a week, in a set order. Start from a sample plan, or put your own together."))
                                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                Text(tr("Weekly plans"))
            } footer: {
                if plans.active != nil { Text(tr("The plan in use. Every plan, and the way to change it, is one tap away.")) }
            }
            routineSection
        }
        .listStyle(.insetGrouped)
        .mgListBackground()
    }

    private func landingNote(_ note: ExerciseLandingNote) -> String {
        switch note {
        case .pinnedGone: return tr("Your pinned routine is no longer on this iPhone.")
        case .pinnedEmpty(let name): return tr("“%@” has no exercises that can play. Add some to it in My routines.", name)
        }
    }

    private func openRoutine(_ id: UUID) {
        guard let r = routines.routine(id), !library.session(for: r).items.isEmpty else { return }
        workspace.startFollowAlong(.routine(r, library: library))
    }

    /// My routines: the person's playlists, and a button to make one.
    private var routineSection: some View {
        Section {
            ForEach(routines.routines) { r in
                NavigationLink(value: r.tag) { routineRow(r) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { deleting = r } label: { Label(tr("Delete routine"), systemImage: "trash") }
                        Button { routines.duplicate(r.id) } label: { Label(tr("Duplicate"), systemImage: "plus.square.on.square") }
                    }
                    .contextMenu {
                        Button { routines.duplicate(r.id) } label: { Label(tr("Duplicate"), systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { deleting = r } label: { Label(tr("Delete routine"), systemImage: "trash") }
                    }
            }
            Button {
                newName = routines.suggestedName()
                naming = true
            } label: {
                Label(tr("New routine"), systemImage: "plus.circle").frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
        } header: {
            Text(tr("My routines"))
        } footer: {
            if routines.routines.isEmpty {
                Text(tr("Put exercises you choose in your own order and follow along. A routine is your list, not a prescription."))
            }
        }
    }

    private func routineRow(_ r: ExerciseRoutine) -> some View {
        let items = library.session(for: r).items
        return HStack(spacing: 12) {
            UXSymbolChip(systemImage: "list.bullet.rectangle")
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name)
                Text(items.isEmpty ? tr("No exercises yet.")
                                   : tr("%1$lld exercises · %2$@", items.count, ExerciseTime.estimate(items, pace: r.pace)))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// Seated or standing, then the body area. Visible, not hidden in a menu.
    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(tr("Position"), selection: $workspace.position) {
                Text(tr("All")).tag(ExercisePosition?.none)
                ForEach(ExercisePosition.allCases) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(tr("All areas"), on: area == nil) { area = nil }
                    ForEach(ExerciseArea.allCases) { a in chip(a.title, on: area == a) { area = (area == a ? nil : a) } }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(on ? Color.uxExercise : Color.mgCard))
                .foregroundStyle(on ? Color.mgPaper : Color.mgInk)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ ex: Exercise, showArea: Bool) -> some View {
        NavigationLink(value: ex.id) {
            HStack(spacing: 12) {
                Image(systemName: ex.position?.symbol ?? "figure.stand")
                    .font(.title3)
                    .foregroundStyle(Color.uxExercise)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name.current)
                    Text(showArea ? ex.subtitle : (ex.position?.title ?? ""))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if notes.isDone(ex.id) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.uxExercise)
                        .accessibilityLabel(tr("Done today"))
                }
                if notes.isFavourite(ex.id) {
                    Image(systemName: "star.fill").foregroundStyle(Color.uxCautionMark)
                        .accessibilityLabel(tr("In My exercises"))
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// This week, Monday to Sunday (or as the region starts its week): a stamp on each day with an exercise marked done,
/// today ringed. Tapping it opens the stamp card (ExerciseStampCardView). Only for the person's own overview: no
/// streaks, no goals, nothing lost by a day off.
struct ExerciseWeekStrip: View {
    let days: [ExerciseDay]
    var open: (() -> Void)? = nil

    var body: some View {
        let count = days.filter { $0.done }.count
        Button { open?() } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("This week")).font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(Color.uxText)
                    Spacer()
                    if open != nil {
                        Label(tr("Stamp card"), systemImage: "chevron.right")
                            .labelStyle(TrailingIconLabelStyle())
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxExercise)
                    }
                }
                ExerciseWeekStamps(days: days, size: 34)
                Text(tr("Days with exercise this week: %lld", count))
                    .font(.footnote).foregroundStyle(Color.uxSupportingText)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Days with exercise this week: %lld", count))
        .accessibilityHint(open == nil ? "" : tr("Opens the stamp card"))
        .accessibilityAddTraits(open == nil ? [] : .isButton)
    }
}

/// The title, then the icon.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

struct ExerciseDetailView: View {
    let exercise: Exercise
    @ObservedObject var notes: ExerciseNotes
    /// Opens Follow Along's setup; the scene presents it (ExerciseWorkspaceState), so a redraw never ends a session.
    let follow: (FollowAlongPlan) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var about = false

    var body: some View {
        // The shared figure, with its placeholder until the page has drawn this exercise (another one may still be
        // on it after a switch on iPad).
        ExerciseFigure(config: ExerciseViewerConfig(exercise: exercise.id, lang: TestGuide.language,
                                                    theme: colorScheme == .dark ? "dark" : "light",
                                                    ts: TestGuide.textScale(typeSize)),
                       name: exercise.name.current)
            .background(Color.mgPaper)
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .navigationTitle(exercise.name.current)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    let starred = notes.isFavourite(exercise.id)
                    Button { notes.toggleFavourite(exercise.id) } label: {
                        Image(systemName: starred ? "star.fill" : "star")
                    }
                    .tint(starred ? Color.uxCautionMark : Color.uxExercise)
                    .accessibilityLabel(starred ? tr("Remove from My exercises") : tr("Add to My exercises"))
                }
            }
            .sheet(isPresented: $about) { ExerciseAboutSheet() }
    }

    /// Follow along, the reminder (opens "About these exercises") and the person's own mark for today.
    private var bottomBar: some View {
        let done = notes.isDone(exercise.id)
        let notice = Button { about = true } label: {
            Label(tr("Teaching animation · not a prescription"), systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        }
        .buttonStyle(.borderless)
        let mark = Button { notes.toggleDone(exercise.id) } label: {
            Label(done ? tr("Done today") : tr("Mark as done today"), systemImage: done ? "checkmark.circle.fill" : "circle")
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Color.uxExercise)
        let followButton = Button { follow(.single(exercise)) } label: {
            Label(tr("Follow along"), systemImage: "play.fill")
                .fontWeight(.semibold)
                .frame(minHeight: 44)
        }
        .buttonStyle(.uxFilled)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { notice; Spacer(minLength: 0); followButton; mark }
            VStack(alignment: .leading, spacing: 8) { notice; HStack(spacing: 12) { followButton; mark } }
            VStack(alignment: .leading, spacing: 8) { notice; followButton; mark }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// What the animations are and are not. Shown the first time the Exercise tab opens, and from the notice lines.
struct ExerciseAboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    point("cube.transparent", tr("These are teaching animations, made by a computer from an open collection of desk exercises (Desk Break). They have not been checked by clinicians or measured on real people."))
                    point("list.clipboard", tr("They are not a prescription and are not chosen for you. Your check results do not change which exercises you see."))
                    point("stethoscope", tr("Ask your doctor or physiotherapist which movements suit you, especially after a fall or an operation, or if you have pain."))
                    point("hand.raised", tr("Stop if you feel chest pain, dizziness, unusual breathlessness or new pain."))
                    point("figure.stand", tr("For standing exercises, keep something sturdy within reach. If you feel unsteady, choose the seated ones."))
                    Text(tr("Nothing is recorded or measured here. In Follow Along the front camera can show you beside the figure; that picture is not kept. Only the recorded exercise — off unless you turn it on in Settings and choose it each time — keeps videos and estimates how far you moved."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(Color.mgPaper)
            .navigationTitle(tr("About these exercises"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("I understand")) { dismiss() } }
            }
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.uxExercise)
                .frame(width: 30)
                .accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
