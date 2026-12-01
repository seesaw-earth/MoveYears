// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI
import UIKit
import PhotosUI

struct RootView: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var importer = BatchImporter()
    /// The root's one sheet at a time and Photos (App/UX/PresentationCoordinator.swift): no sheet races, no timers.
    @StateObject private var presentation = PresentationCoordinator()
    /// The Exercise tab's context and its Follow Along session, above the language boundary below (`.id(language)`):
    /// a language change or a tab switch keeps the search, the selection and a running session.
    @StateObject private var exerciseWorkspace = ExerciseWorkspaceState()
    /// What was asked for by voice and is waiting for its screen (App/UX/VoiceCommand.swift).
    @ObservedObject private var voice = VoiceCommands.shared
    /// Changing the language rebuilds the screens below (open sheets stay open).
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    @State private var selectedVideos: [PhotosPickerItem] = []
    /// Getting started (OnboardingView.swift): the welcome pages come before the profile, and the
    /// recording tips before the first import.
    @AppStorage(Onboarding.welcomeSeenKey) private var welcomeSeen = false
    @AppStorage(Onboarding.importTipsSeenKey) private var importTipsSeen = false
    /// The tab last used comes back on the next launch; the first time, and for a tag an earlier version kept that no
    /// longer exists, RootTabs says where to land (Exercise: today's one thing to start).
    @SceneStorage("rootTab") private var tab = RootTabs.exercise
    /// Exercise before a profile: chosen on the first profile screen. The checks, recordings and progress then ask for
    /// the profile when opened; the Exercise tab never needs one (it reads nothing of the person).
    @AppStorage(Onboarding.exerciseFirstKey) private var exerciseFirst = false
    var body: some View {
        Group {
            if store.recoveryRequired {
                // First, always: an album that could not be opened is never mistaken for no profile.
                ContentUnavailableView(tr("Your files are safe"),systemImage:"externaldrive.badge.exclamationmark",description:Text(tr("The album couldn’t be opened. Existing recordings have been kept. Keep the app installed while this is resolved.")))
            } else if store.album.person == nil && !exerciseFirst {
                if welcomeSeen {
                    // Not rebuilt on a language change (that would clear what was typed); it redraws itself.
                    NavigationStack {
                        PersonProfileView(firstRun:true, exerciseFirst:{ tab = "exercise"; exerciseFirst = true })
                    }
                    // The profile is what the checks need: Checks' indigo.
                    .uxArea(.checks)
                } else {
                    // Four short pages first (or Skip); they redraw themselves on a language change too.
                    WelcomeFlow(firstRun:true, finish:{ withAnimation(.easeInOut(duration:0.3)) { welcomeSeen = true } })
                }
            } else {
                // Rebuilt on a language change so every screen redraws in the new language.
                // Three tabs (RootTabs, 2026-11-28): Exercise first — it opens on today's one thing to start — then
                // Checks (the motor tests), then Records (the videos and the trends, which were two tabs). Checks
                // measure; Exercise is for moving every day; the two stay apart.
                // Each tab is one of the app's functions and wears its pigment (UXArea, 2026-11-29): vermilion,
                // indigo, teal — its buttons, its links, its rows' chips and, below, the selected tab itself.
                TabView(selection: Binding(get: { RootTabs.current(tab) }, set: { tab = $0 })) {
                    ExerciseTab(workspace: exerciseWorkspace, openSettings: { presentation.present(.settings) },
                                openTrends: { presentation.present(.exerciseTrends) })
                        .uxArea(.exercise)
                        .tabItem { Label(tr("Exercise"),systemImage:UXArea.exercise.symbol) }.tag("exercise")
                    NavigationStack {
                        if store.album.person == nil {
                            ProfileNeededView(kind: .checks) { presentation.present(.profile) }
                                .toolbar {
                                    ToolbarItem(placement:.topBarLeading) { Button { presentation.present(.settings) } label: { Image(systemName:"gearshape") }.accessibilityLabel(tr("Settings")) }
                                    ToolbarItem(placement:.topBarTrailing) { LanguageMenuButton() }
                                }
                        } else {
                            ChecksHomeView(openProcessing: { presentation.present(.processing) })
                                .safeAreaInset(edge: .bottom) {
                                    ProcessingPill(monitor: store.monitor, importer: importer) { presentation.present(.processing) }
                                }
                                .toolbar {
                                    ToolbarItem(placement:.topBarLeading) { Button { presentation.present(.settings) } label: { Image(systemName:"gearshape") }.accessibilityLabel(tr("Settings")) }
                                    ToolbarItem(placement:.topBarTrailing) { LanguageMenuButton() }
                                }
                        }
                    }
                    .uxArea(.checks)
                    .tabItem { Label(tr("Checks"),systemImage:UXArea.checks.symbol) }.tag("checks")
                    NavigationStack {
                        if store.album.person == nil {
                            ProfileNeededView(kind: .records) { presentation.present(.profile) }
                                .toolbar {
                                    ToolbarItem(placement:.topBarLeading) { Button { presentation.present(.settings) } label: { Image(systemName:"gearshape") }.accessibilityLabel(tr("Settings")) }
                                    ToolbarItem(placement:.topBarTrailing) { LanguageMenuButton() }
                                }
                        } else {
                            // The videos and the trends, one switch apart (RecordsTab); adding a video is in its + menu.
                            RecordsTab(record:{ presentation.present(.recording) }, choose:{ chooseVideos() }, choosing:importer.isImporting,
                                       openSettings:{ presentation.present(.settings) })
                                .safeAreaInset(edge: .bottom) {
                                    ProcessingPill(monitor: store.monitor, importer: importer) { presentation.present(.processing) }
                                }
                        }
                    }
                    .uxArea(.records)
                    .tabItem { Label(tr("Records"),systemImage:UXArea.records.symbol) }.tag("records")
                }
                // The selected tab takes its own function's pigment.
                .tint(UXArea(tab: tab).ink)
                .id(language)
            }
        }
        // One sheet at a time (PresentationCoordinator): a tap while another is up is dropped, never opened later.
        .sheet(item: Binding(get: { presentation.modal }, set: { presentation.setModal($0) }),
               onDismiss: { presentation.sheetDismissed() }) { modal in
            modalContent(modal).uxArea(area(of: modal))
        }
            // Up to 10 videos, 20 minutes in total (checked while copying; longer ones are skipped).
            .photosPicker(isPresented: Binding(get: { presentation.state.photos }, set: { presentation.setPhotos($0) }),
                          selection:$selectedVideos, maxSelectionCount:BatchImporter.maxVideos,
                          selectionBehavior:.ordered, matching:.videos, preferredItemEncoding:.current)
            .onChange(of:selectedVideos) { _,items in
                guard !items.isEmpty else { return }
                selectedVideos = []
                // The import starts and the processing pill shows it; no sheet is put over the closing picker. The
                // processing panel opens when the person taps the pill.
                importer.start(items, store: store)
                Perf.event("UX import presented")
            }
            // Follow Along (setup, then the session), presented by the scene so neither a tab switch nor a language
            // change can end a session that is running.
            .fullScreenCover(item: $exerciseWorkspace.followAlong) { plan in
                FollowAlongCover(plan: plan, notes: exerciseWorkspace.notes, plans: exerciseWorkspace.plans) { exerciseWorkspace.followAlong = nil }
                    .uxArea(.exercise)
            }
            .task { await store.recoverRecordings();store.resumePending() }
            // A part of the app asked for by voice: the tab first, then what the root itself opens. `initial`: a
            // command that launched the app is already waiting when this screen first appears.
            .onChange(of: voice.pending, initial: true) { _, request in carryOut(request) }
            // Outermost, so sheets get the app's language for dates and numbers too.
            .environment(\.locale, L10n.locale)
    }

    /// The three tabs are on screen (not the album's recovery page, the welcome pages or the first profile).
    private var tabsShown: Bool {
        !store.recoveryRequired && (store.album.person != nil || exerciseFirst)
    }

    /// Carries out a voice request as far as the root goes: shows its tab, and opens what the root owns — the trends,
    /// the report for the doctor, when to get help. A test, a guided check, today's exercise and the library are taken
    /// by the Checks home and the Exercise tab, which see the same request once their tab is showing. The App Intent
    /// has already refused a command that came while something was up; if something came up since, it is dropped.
    private func carryOut(_ request: VoiceRequest?) {
        guard let request else { return }
        guard tabsShown, presentation.state.idle, exerciseWorkspace.followAlong == nil else {
            voice.drop(request)
            return
        }
        if let landing = request.landing.tab { tab = landing }
        switch voice.take(request, as: .root) {
        case .showTrends: UserDefaults.standard.set(RecordsSection.trends.rawValue, forKey: RecordsSection.key)
        case .doctorReport: presentation.present(.report)
        case .getHelp: presentation.present(.help)
        default: break
        }
    }

    /// Opens Photos; the first time, the recording tips come first and Photos opens once their sheet has gone.
    private func chooseVideos() {
        if importTipsSeen { presentation.presentPhotos() } else { presentation.present(.importTips) }
    }

    /// The function a root sheet belongs to. The recorder, the processing panel, the tips before an import and the
    /// movement trends are about the videos: Records. The profile and the settings belong to the app as a whole, so
    /// they keep the pigment of the tab they were opened from — the person has not gone anywhere else.
    private func area(of modal: RootModal) -> UXArea {
        switch modal {
        case .recording, .processing, .importTips, .exerciseTrends: return .records
        case .help, .report: return .checks
        case .profile, .settings: return UXArea(tab: tab)
        }
    }

    @ViewBuilder private func modalContent(_ modal: RootModal) -> some View {
        switch modal {
        case .profile:
            NavigationStack {
                PersonProfileView()
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button(tr("Cancel")) { presentation.close() } } }
            }
            .environmentObject(store)
        case .recording:
            RecordView()
        case .settings:
            NavigationStack { SettingsView() }
        case .processing:
            ProcessingSheet(monitor: store.monitor, importer: importer)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .importTips:
            // Before the first import: which videos work. "Choose videos" opens Photos once the sheet has closed.
            NavigationStack {
                RecordingTipsView(purpose:.choose, proceed:{ importTipsSeen = true; presentation.chainPhotosAfterTips() })
            }
        case .exerciseTrends:
            // From the Exercise tab: the recorded exercises' measures day by day (the Exercise tab itself reads no
            // recordings; this screen is the album's).
            NavigationStack { ExerciseTrendsScreen(done: { presentation.close() }) }
                .environmentObject(store)
        case .help:
            // By voice, from any tab and without a profile: the page reads no result.
            GetHelpView().environmentObject(store)
        case .report:
            NavigationStack { ClinicianReportView() }.environmentObject(store)
        }
    }
}

/// Checks and records need the profile (age and sex choose the reference values); exercise does not.
struct ProfileNeededView: View {
    enum Kind { case checks, records }
    let kind: Kind
    let makeProfile: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(tr("The checks compare your results with values for your age and sex, so they need a short profile first. It stays on this iPhone. Exercise works without one."))
        } actions: {
            Button(action: makeProfile) {
                Text(tr("Set up a profile")).font(.headline).frame(minHeight: 44).padding(.horizontal, 8)
            }
            .buttonStyle(.uxFilled)
        }
        .background(Color.mgPaper)
        .navigationTitle(navigationTitle)
    }

    private var title: String {
        switch kind {
        case .checks: return tr("Checks need a profile")
        case .records: return tr("Records need a profile")
        }
    }

    private var navigationTitle: String {
        switch kind {
        case .checks: return tr("Checks")
        case .records: return tr("Records")
        }
    }

    private var symbol: String {
        switch kind {
        case .checks: return UXArea.checks.symbol
        case .records: return UXArea.records.symbol
        }
    }
}

/// The in-app language: English, 简体中文, Español, or the same as the iPhone. Takes effect at once.
struct LanguageRow: View {
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    var body: some View {
        Picker(tr("Language"), selection: Binding(get: { AppLanguage(rawValue: language) ?? .system }, set: { AppLanguage.set($0) })) {
            ForEach(AppLanguage.allCases) { l in Text(l.nativeName).tag(l) }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    // Read so the Analysis section refreshes after the pose engine settings change.
    @AppStorage(PoseEngine.storageKey) private var engineRaw = PoseEngine.instantHMR.rawValue
    @AppStorage(HMRConfig.fpsKey) private var hmrFPS = HMRConfig.defaultFPS
    @AppStorage(VoiceGuide.enabledKey) private var voiceOn = true
    @AppStorage("tvMode") private var tvMode = true
    /// Offers the filmed Follow Along (Features/RecordedExercise). Off unless turned on here.
    @AppStorage("exercise.recorded.experimental") private var recordedExercise = false
    /// Choosing with a hand (HandControlPreferences): which hand, how long to hold, and the practice.
    @AppStorage(HandControlPreferences.handKey) private var controlHand = InteractionHand.either.rawValue
    @AppStorage(HandControlPreferences.dwellKey) private var controlDwell = 1.2
    @AppStorage(HandControlPreferences.practiceDoneKey) private var practiceDone = false
    @State private var storage: Int64?
    @State private var help = false
    var body: some View {
        List {
            Section { LanguageRow() } footer: {
                Text(tr("Also at the top of every tab: the globe."))
            }
            Section {
                NavigationLink(tr("Profile")) { PersonProfileView() }
                Toggle(tr("Spoken instructions"), isOn: $voiceOn)
            } footer: {
                Text(tr("Instructions and “Ready… Go” are spoken even when the phone is on silent. Larger text: iPhone Settings → Accessibility → Display & Text Size."))
            }
            Section {
                Toggle(tr("Own screen on the TV"), isOn: $tvMode)
            } footer: {
                Text(tr("With a TV connected (Screen Mirroring or a cable), MoveYears shows its own big screen there for the tests done on your own and for Follow Along; everywhere else the TV shows a copy of the phone. Off: always a copy of the phone."))
            }
            Section {
                Toggle(tr("Recorded exercise (experimental)"), isOn: $recordedExercise)
                if recordedExercise {
                    Picker(tr("Choose with"), selection: $controlHand) {
                        Text(tr("Either hand")).tag(InteractionHand.either.rawValue)
                        Text(tr("Left hand")).tag(InteractionHand.left.rawValue)
                        Text(tr("Right hand")).tag(InteractionHand.right.rawValue)
                    }
                    Picker(tr("Hold on a choice"), selection: $controlDwell) {
                        ForEach(HandControlPreferences.dwellChoices, id: \.self) { s in
                            Text(tr("%@ s", L10n.number(s, digits: 1))).tag(s)
                        }
                    }
                    Toggle(tr("Practise choosing with a hand next time"), isOn: Binding(get: { !practiceDone }, set: { practiceDone = !$0 }))
                }
            } footer: {
                Text(recordedExercise
                     ? tr("Offers, in Follow Along, to film you while you follow and to choose with a hand instead of the phone. The videos stay on this iPhone; their 3D movement analysis estimates how far you moved in each exercise, without scoring it. Experimental: not yet tested with real users, and the estimates are not validated.") + " " + tr("If choosing with a hand is not comfortable, use the phone's buttons or ask someone to help.")
                     : tr("Offers, in Follow Along, to film you while you follow and to choose with a hand instead of the phone. The videos stay on this iPhone; their 3D movement analysis estimates how far you moved in each exercise, without scoring it. Experimental: not yet tested with real users, and the estimates are not validated."))
            }
            Section {
                NavigationLink(tr("Siri")) { SiriPhrasesView() }
            } footer: {
                Text(tr("Open today’s exercise, a test, your trends or “When to get help” by voice."))
            }
            Section(tr("Getting started")) {
                NavigationLink(tr("How MoveYears works")) { WelcomeFlow() }
                NavigationLink(tr("Recording tips")) { RecordingTipsView(modal:false) }
            }
            Section(tr("On this device")) {
                Text(tr("No account and no cloud processing. Videos, movement data and results are stored on this iPhone and excluded from automatic backup. Export what you want to keep before switching phones or deleting the app."))
                    .font(.subheadline).foregroundStyle(.secondary)
                LabeledContent(tr("Recordings"), value: "\(store.album.memories.count)")
                LabeledContent(tr("Results"), value: "\(store.checks.count)")
                LabeledContent(tr("Storage used")) {
                    if let storage { Text(ByteCountFormatter.string(fromByteCount:storage, countStyle:.file)) } else { ProgressView() }
                }
                // Several days of the training diary and their videos, as one folder (Features/Exchange).
                NavigationLink(tr("Export for the Mac")) { ExchangeExportScreen() }
            }
            Section {
                NavigationLink {
                    PoseEngineSettingsView()
                } label: {
                    LabeledContent(tr("Pose engine"), value: PoseEngine.current.title)
                }
                if PoseEngine.current == .instantHMR {
                    Text(tr("Videos are analysed at up to %lld frames per second.", HMRConfig.current.maxFPS))
                } else {
                    Text(tr("Every video is analysed at its own frame rate."))
                }
                Toggle(tr("Analyse new videos automatically"), isOn: Binding(get: { store.analyseAutomatically },
                                                                            set: { store.setAnalyseAutomatically($0) }))
            } header: { Text(tr("Analysis")) } footer: {
                Text(AnalysisWords.switchFooter + " " + tr("Analysis pauses while the camera is open and keeps going in the background on iOS 26 (shown as a Live Activity you can stop)."))
            }
            Section(tr("About the results")) {
                Text(tr("MoveYears guides standard tests and compares the results with published guidelines (World Falls Guidelines 2022, WS/T 887 and 888, CDC STEADI, SPPB, AWGS 2019, EWGSOP2, WHO ICOPE). It does not diagnose and is not a medical device.")).font(.subheadline)
                Text(tr("Only values measured the standard way — a helper’s timer, a count, a confirmed hold, or a video’s timing checked frame by frame by a person — are compared with the guidelines. The video’s own estimates are experimental: they are shown for comparison and are not used for any result until they have been validated.")).font(.caption).foregroundStyle(.secondary)
                Button(tr("When to get help")) { help = true }
            }
            Section(tr("Privacy")) {
                NavigationLink(tr("Privacy overview")) { MoveWellPrivacyView() }
                Link(tr("Privacy policy"), destination: URL(string:"https://seesaw-earth.github.io/MoveYears/privacy.html")!)
                Link(tr("Support"), destination: URL(string:"https://seesaw-earth.github.io/MoveYears/support.html")!)
            }
            Section(tr("About MoveYears")) {
                // What the product is, in its own words: the name, the kind of product, the line it stands for.
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: Brand.fullName).font(.headline).foregroundStyle(Color.uxText)
                    Text(Brand.category).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    Text(Brand.tagline).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                LabeledContent(tr("Version"), value: Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "2.0")
                LabeledContent(tr("Developer"), value: "Ziqing Shi")
                Text(verbatim: "© 2026 Ziqing Shi").font(.caption).foregroundStyle(.secondary)
                NavigationLink(tr("Open source & licences")) { MoveWellOpenSourceView() }
                Link(tr("MoveYears source code"), destination: URL(string:"https://github.com/seesaw-earth/MoveYears")!)
            }
        }
        .id(language)
        .navigationTitle(tr("Settings")).toolbar { Button(tr("Done")) { dismiss() } }
            .task { storage = await store.storageUsed() }
            .sheet(isPresented:$help) { GetHelpView() }
    }
}

struct MoveWellPrivacyView: View {
    var body: some View {
        List {
            Section(tr("On-device by design")) {
                Text(tr("MoveYears does not require an account and does not upload videos, the profile, pose data, test results or questionnaires to any server."))
                Text(tr("Video analysis runs on your device. Recordings, pose data, the profile and results are stored locally in protected app storage and excluded from automatic backup."))
                Text(tr("The microphone is used only in the tests done on your own on a TV, if you allow it, to hear the start beep. Nothing is recorded or kept, and the videos have no sound."))
                Text(tr("In Exercise, your starred exercises, your routines, your weekly plans and the days and sessions you mark as done are kept with MoveYears’s settings, apart from your recordings and results; like other settings, they are part of the iPhone’s backups. Follow Along uses no microphone; with “Show me beside the figure” on, the front camera shows you on this phone’s screen and nothing of it is kept."))
            }
            Section(tr("Your control")) {
                Text(tr("Importing a video creates a private local copy. Exporting or sharing, including the report for the doctor, only happens when you choose it."))
                Text(tr("Deleting the app can remove locally stored recordings and results, so export anything you want to keep before deleting the app or changing devices."))
                Text(tr("Siri, Spotlight and the Shortcuts app can open a part of MoveYears when you ask, for example today’s exercise or a test. MoveYears is told only which page to open: it sends nothing to Siri, and no result, video or profile detail is shared with it. What you say to Siri is handled by Apple, as Apple’s privacy information describes."))
            }
            Section(tr("Important")) {
                Text(tr("MoveYears guides standard movement tests and compares results with published guidelines. It is not a diagnosis or a medical device."))
            }
        }.navigationTitle(tr("Privacy"))
    }
}

struct MoveWellOpenSourceView: View {
    var body: some View {
        List {
            Section {
                Text(tr("MoveYears is distributed as open-source software under the GNU Affero General Public License v3.0 (AGPL-3.0). It is built on MoveGrow."))
                Text(verbatim: "Copyright © 2026 Ziqing Shi.")
            } header: { Text(verbatim: Brand.fullName) }
            Section {
                Text(tr("Pose analysis uses UltralyticsYOLO 8.9.15 and the official YOLO26l-pose Core ML model; the live view of the tests done on your own uses YOLO26n-pose. These components are used under AGPL-3.0."))
                Link(tr("Ultralytics licence"), destination: URL(string:"https://www.ultralytics.com/license")!)
                Link(tr("Ultralytics iOS source"), destination: URL(string:"https://github.com/ultralytics/yolo-ios-app")!)
            } header: { Text(verbatim: "Ultralytics YOLO") }
            Section {
                Text(tr("3D pose analysis uses the InstantHMR Medium model, converted to Core ML. Its model weights are distributed under Meta’s SAM License; the InstantHMR code it is based on is under the Apache License 2.0. The MHR body model is © Meta Platforms, Inc. and affiliates, under the Apache License 2.0."))
                NavigationLink { LicenseTextView(title: "SAM License", resource: "SAM-License") } label: { Text(verbatim: "SAM License") }
                NavigationLink { LicenseTextView(title: "Apache License 2.0", resource: "Apache-2.0") } label: { Text(verbatim: "Apache License 2.0") }
                Link(tr("InstantHMR source"), destination: URL(string: "https://github.com/Naturalpad-studio/InstantHMR")!)
                Link(tr("MHR source"), destination: URL(string: "https://github.com/facebookresearch/MHR")!)
            } header: { Text(verbatim: "InstantHMR · MHR") }
            Section {
                Text(tr("The exercise animations come from OpenMotionLibrary v0.5, retargeted from Desk Break by Shlomy Reshef under the MIT License. They are teaching prototypes, not clinically validated."))
                NavigationLink { LicenseTextView(title: "MIT License (Desk Break)", resource: "MIT-DeskBreak") } label: { Text(verbatim: "MIT License (Desk Break)") }
                Link(tr("Desk Break source"), destination: URL(string: "https://github.com/shlomorsh/desk-break")!)
            } header: { Text(verbatim: "Desk Break · OpenMotionLibrary") }
            Section {
                Text(tr("Questionnaires: FRAIL (Morley 2012) and SARC-F (Malmstrom and Morley), free to use with citation. Test protocols follow CDC STEADI (public domain), the SPPB and WS/T 887—2026."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(tr("The complete corresponding source, AGPL-3.0 licence, build scripts and model provenance are published in the public repository."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle(tr("Open source"))
    }
}

/// A licence text bundled with the app (MoveWell/Licenses), shown in full. The SAM License asks that a
/// copy travel with the model weights; the Apache License 2.0 covers InstantHMR's code and MHR.
struct LicenseTextView: View {
    let title: String
    let resource: String

    var body: some View {
        ScrollView {
            Text(verbatim: Self.text(resource))
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(Text(verbatim: title))
        .navigationBarTitleDisplayMode(.inline)
    }

    static func text(_ resource: String) -> String {
        Bundle.main.url(forResource: resource, withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}

/// Album sections computed once per render pass (one sort, one grouping pass).
private struct MemorySection: Identifiable {
    var date: Date
    var memories: [Memory]
    var id: Date { date }
}

struct MemoriesView: View {
    /// The empty album's two buttons (RootView presents the recorder and Photos).
    var record: () -> Void = {}
    var choose: () -> Void = {}
    /// An import is running (Photos cannot be opened again yet).
    var choosing = false
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("compactGrid") private var compact = true
    @AppStorage("memoriesGrouping") private var grouping = "Months"
    /// By date alone, by training plan or by exercise (RecordingArrangement); inside each, the days or months.
    @AppStorage("memoriesArrangement") private var arrangement = RecordingArrangement.date.rawValue
    @StateObject private var library = ExerciseLibrary()
    /// Choosing videos to analyse again in one go.
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var confirmReanalyse = false
    /// The album arranged: by date alone, or under each training plan or exercise, in days or months.
    private var groups: [RecordingGroup] {
        let items = store.album.memories.map { m in
            RecordingItem(id: m.id, date: m.date, exerciseID: m.exercise?.exerciseID, planID: m.exercise?.plan?.planID, isCheck: m.checkID != nil)
        }
        return RecordingGroups.arrange(items, by: RecordingArrangement(rawValue: arrangement) ?? .date, byDay: grouping == "Days")
    }
    /// A group's heading: the plan's name (as it is now for a sample plan, as it was recorded otherwise), the
    /// exercise's name, or what the rest is.
    private func heading(_ group: RecordingGroup, _ byID: [UUID: Memory]) -> String? {
        let first = group.buckets.first?.ids.first.flatMap { byID[$0] }
        switch group.key {
        case .all: return nil
        case .plan(let id):
            return ExercisePlanCatalog.samples.first { $0.id == id }?.name ?? first?.exercise?.plan?.planName ?? tr("Training plan")
        case .exercise(let id): return library.exercise(id)?.name.current ?? first?.displayTitle ?? tr("Recorded exercise")
        case .noPlan: return tr("Recorded exercises outside a plan")
        case .checks: return tr("Videos of checks")
        case .other: return tr("Other videos")
        }
    }
    /// Selected videos that can be analysed again now (not the one being analysed this moment).
    private var eligible: [UUID] {
        store.album.memories.map(\.id).filter { selected.contains($0) && store.canReanalyze($0) }
    }
    var body: some View {
        let groups = groups
        let byID = Dictionary(store.album.memories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let withMoments = Set(store.album.moments.map(\.memoryID))
        let columns = Array(repeating:GridItem(.flexible(),spacing:4),count:typeSize.isAccessibilitySize ? 2 : (compact ? 3 : 2))
        let pixels = compact ? 300 : 460
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                if let person = store.album.person { Text(tr("%1$@ · %2$@", person.name, person.age(on:Date()))).font(.subheadline).foregroundStyle(.secondary) }
                RecordingArrangementMenu(arrangement: $arrangement)
                HStack {
                    Picker(tr("Group recordings"),selection:$grouping) { Text(tr("Days")).tag("Days");Text(tr("Months")).tag("Months") }.pickerStyle(.segmented)
                    Button {compact.toggle()} label:{Image(systemName:compact ? "square.grid.2x2" : "square.grid.3x3").frame(minWidth:44,minHeight:44)}.accessibilityLabel(compact ? tr("Larger thumbnails") : tr("Smaller thumbnails"))
                    if !groups.isEmpty {
                        Button(selecting ? tr("Done") : tr("Select")) {
                            withAnimation(.easeOut(duration:0.2)) { selecting.toggle(); selected = [] }
                        }
                        .fontWeight(selecting ? .semibold : .regular)
                        .frame(minHeight:44)
                    }
                }
                if groups.isEmpty { FirstVideoCard(record:record, choose:choose, choosing:choosing) }
                // Analysis when asked: the days that have videos to analyse, each with its button.
                if !selecting {
                    AnalysisDaysCard(days: store.analysisDays(), held: store.analysisHeld) { day in store.analyzeDay(containing: day) }
                }
                ArrangedRecordings(groups: groups, byDay: grouping == "Days", title: { heading($0, byID) }, columns: columns) { id in
                    Group {
                        if let memory = byID[id] {
                            if selecting {
                                let on = selected.contains(memory.id)
                                Button {
                                    if on { selected.remove(memory.id) } else { selected.insert(memory.id) }
                                } label: {
                                    tile(memory, pixels:pixels, moments:false)
                                        .overlay(alignment:.topLeading) {
                                            Image(systemName:on ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .symbolRenderingMode(on ? .palette : .monochrome)
                                                .foregroundStyle(.white, Color.uxRecords)
                                                .shadow(color:.black.opacity(0.35), radius:1.5)
                                                .padding(6)
                                        }
                                        .overlay { if on { RoundedRectangle(cornerRadius:10).stroke(Color.uxRecords, lineWidth:3) } }
                                        .opacity(store.canReanalyze(memory.id) ? 1 : 0.5)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(accessibilityText(memory))
                                .accessibilityAddTraits(on ? .isSelected : [])
                            } else {
                                NavigationLink {MemoryDetailView(memoryID:memory.id)} label: {
                                    tile(memory, pixels:pixels, moments:withMoments.contains(memory.id))
                                }.buttonStyle(.plain).accessibilityLabel(accessibilityText(memory))
                            }
                        }
                    }
                }
                Text(tr("Saved on this device")).font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(.top)
            }.padding(.horizontal).padding(.bottom,24)
        }
        // One half of the Records tab (RecordsTab): its title, except while choosing videos.
        .navigationTitle(selecting ? tr("%lld selected", selected.count) : tr("Records"))
        .safeAreaInset(edge:.bottom) {
            if selecting { selectionBar }
        }
        .confirmationDialog(tr("Analyse these videos again with %@? Their current analysis is replaced once the new one is saved, and kept if it fails.", PoseEngine.current.title),
                            isPresented:$confirmReanalyse, titleVisibility:.visible) {
            Button(tr("Analyse again")) {
                store.reanalyze(ids: eligible)
                withAnimation(.easeOut(duration:0.2)) { selecting = false; selected = [] }
            }
            Button(tr("Cancel"), role:.cancel) {}
        }
        .onChange(of:store.album.memories.count) { _, _ in
            selected = selected.filter { id in store.memory(id) != nil }     // a selected video was deleted
        }
        .task { await library.load() }
    }

    /// Select all / Deselect all, and one tap to analyse the selection again.
    private var selectionBar: some View {
        let all = Set(store.album.memories.map(\.id))
        let everything = !all.isEmpty && selected == all
        let count = eligible.count
        return HStack(spacing:12) {
            Button(everything ? tr("Deselect all") : tr("Select all")) { selected = everything ? [] : all }
                .frame(minHeight:44)
            Spacer()
            Button { confirmReanalyse = true } label: {
                Label(tr("Analyse again (%lld)", count), systemImage:"arrow.clockwise")
            }
            .buttonStyle(.uxFilled)
            .disabled(count == 0)
        }
        .padding(.horizontal)
        .padding(.vertical,8)
        .background(.bar)
    }

    private func accessibilityText(_ memory: Memory) -> String {
        [memory.displayTitle, memory.dateText, memory.ageText(store.album.person), memory.durationLabel].compactMap { $0 }.joined(separator: ", ")
    }

    /// A video's thumbnail with its duration, age, analysis ring and (optionally) the milestones dot.
    private func tile(_ memory: Memory, pixels: Int, moments: Bool) -> some View {
        Thumbnail(filename:memory.thumbnail, maxPixel:pixels).aspectRatio(1,contentMode:.fit)
            .overlay(alignment:.bottomTrailing) {Text(memory.durationLabel).font(.caption2.monospacedDigit()).foregroundStyle(.white).padding(4).background(.black.opacity(0.6)).clipShape(Capsule()).padding(5)}
            .overlay(alignment:.topLeading) {
                HStack(spacing:5) {
                    // Has saved milestones.
                    if moments {Circle().fill(Color.uxCautionMark).frame(width:8,height:8).overlay(Circle().stroke(.white,lineWidth:1.5))}
                    // A recorded exercise's video.
                    if memory.exercise != nil {
                        Image(systemName:"figure.flexibility").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal,5).padding(.vertical,3).background(Color.uxVideoBadgeExercise.opacity(0.9)).clipShape(Capsule())
                            .accessibilityLabel(tr("Recorded exercise"))
                    }
                    // A test's video: the test's short name.
                    if let kind = memory.checkID.flatMap({ store.check($0) })?.kind {
                        Text(CheckCatalog.info(kind).short).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal,5).padding(.vertical,3).background(Color.uxVideoBadgeChecks.opacity(0.9)).clipShape(Capsule())
                    }
                }
                .padding(5)
            }
            .overlay(alignment:.topTrailing) {
                if store.analyzing.contains(memory.id) { AnalysisBadge(memoryID:memory.id, monitor:store.monitor).padding(5) }
            }
            .overlay(alignment:.bottomLeading) {
                if memory.needsDate {
                    Text(tr("No date")).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal,5).padding(.vertical,3).background(Color.uxVideoBadgeCaution.opacity(0.9)).clipShape(Capsule()).padding(5)
                } else if let age = memory.shortAge(store.album.person) {
                    Text(age).font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal,5).padding(.vertical,3).background(.black.opacity(0.55)).clipShape(Capsule()).padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius:10))
    }
}

/// Small progress ring on a thumbnail. Only this view observes the 5 Hz progress updates.
struct AnalysisBadge: View {
    let memoryID: UUID
    @ObservedObject var monitor: AnalysisMonitor
    var body: some View {
        let p = monitor.progress[memoryID]
        ZStack {
            Circle().fill(.black.opacity(0.55))
            Circle().trim(from:0, to:max(0.04, p?.fraction ?? 0)).stroke(.white, style:StrokeStyle(lineWidth:2.5, lineCap:.round))
                .rotationEffect(.degrees(-90)).padding(4)
                .animation(.linear(duration:0.25), value:p?.fraction)
        }
        .frame(width:24,height:24)
        .opacity(p?.paused == true ? 0.5 : 1)
        .accessibilityLabel(p?.title ?? tr("Analysing"))
    }
}
