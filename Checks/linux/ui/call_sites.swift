// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// The lines added to RootView.swift and RecordView.swift, as written there, around stand-ins for the
// rest of those screens (which need Photos, the camera and the store and cannot be type-checked here).
import SwiftUI

final class FakeCamera {
    var running = false, recording = false, preparing = false, denied = false
    var checks = EnvironmentChecks.empty
    func start() {}
}
final class FakeImporter { var isImporting = false }
struct NavigationLink<Destination: View>: View {
    init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination) {}
    var body: some View { EmptyView() }
}
struct Section<Content: View>: View {
    init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {}
    var body: some View { EmptyView() }
}

struct RootCallSites: View {
    @StateObject private var presentation = PresentationCoordinator()
    @AppStorage(Onboarding.welcomeSeenKey) private var welcomeSeen = false
    @AppStorage(Onboarding.importTipsSeenKey) private var importTipsSeen = false
    let importer = FakeImporter()
    var hasPerson = false

    var body: some View {
        Group {
            if !hasPerson {
                if welcomeSeen {
                    NavigationStack { Text(verbatim: "profile") }
                } else {
                    // Three short pages first (or Skip); they redraw themselves on a language change too.
                    WelcomeFlow(firstRun:true, finish:{ withAnimation(.easeInOut(duration:0.3)) { welcomeSeen = true } })
                }
            } else {
                MemoriesStandIn(record:{ presentation.present(.recording) }, choose:{ chooseVideos() }, choosing:importer.isImporting)
                Button(tr("Choose from Photos (up to %lld)", BatchImporter.maxVideos)) { chooseVideos() }
                    .disabled(importer.isImporting)
            }
        }
        // One sheet at a time (PresentationCoordinator): a tap while another is up is dropped, never opened later.
        .sheet(item: Binding(get: { presentation.modal }, set: { presentation.setModal($0) }),
               onDismiss: { presentation.sheetDismissed() }) { modal in
            modalContent(modal)
        }
    }

    /// Opens Photos; the first time, the recording tips come first and Photos opens once their sheet has gone.
    private func chooseVideos() {
        if importTipsSeen { presentation.presentPhotos() } else { presentation.present(.importTips) }
    }

    @ViewBuilder private func modalContent(_ modal: RootModal) -> some View {
        switch modal {
        case .importTips:
            // Before the first import: which videos work. "Choose videos" opens Photos once the sheet has closed.
            NavigationStack {
                RecordingTipsView(purpose:.choose, proceed:{ importTipsSeen = true; presentation.chainPhotosAfterTips() })
            }
        default:
            Text(verbatim: "another sheet")
        }
    }
}

struct SettingsCallSites: View {
    var body: some View {
        VStack {
            Section(tr("Getting started")) {
                NavigationLink(tr("How MoveYears works")) { WelcomeFlow() }
                NavigationLink(tr("Recording tips")) { RecordingTipsView(modal:false) }
            }
        }
    }
}

struct MemoriesStandIn: View {
    /// The empty album's two buttons (RootView presents the recorder and Photos).
    var record: () -> Void = {}
    var choose: () -> Void = {}
    /// An import is running (Photos cannot be opened again yet).
    var choosing = false
    @State private var selecting = false
    var isEmpty = true
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                if isEmpty { FirstVideoCard(record:record, choose:choose, choosing:choosing) }
            }
        }
    }
}

struct RecordCallSites: View {
    @Environment(\.dismiss) private var dismiss
    let camera = FakeCamera()
    @State private var saving = false
    @State private var savedID: UUID?
    @AppStorage(Onboarding.recordTipsSeenKey) private var tipsSeen = false
    @State private var introducing = !UserDefaults.standard.bool(forKey: Onboarding.recordTipsSeenKey)
    @State private var showTips = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    ZStack {
                        Color.black
                        RoundedRectangle(cornerRadius:24)
                            .strokeBorder(Color.white.opacity(0.7), style:StrokeStyle(lineWidth:2,dash:[8,7]))
                            .padding(.horizontal,30)
                            .padding(.vertical,42)
                    }
                    // What is already right, word by word, in the band under the guide (the line of
                    // guidance below the picture says what to do next).
                    .overlay(alignment:.bottom) {
                        if camera.running && !camera.denied {
                            FramingChecklist(checks:camera.checks)
                                .padding(.horizontal,8)
                                .padding(.bottom,8)
                        }
                    }
                    .frame(maxWidth:310)
                    .clipShape(RoundedRectangle(cornerRadius:24))
                    Text(verbatim: "guidance")

                    if camera.denied {
                        Button(tr("Open Camera Settings")) {}
                    }
                }
                .padding()
            }
            .overlay {
                if introducing {
                    RecordingTips(purpose:.record, proceed:{
                        tipsSeen = true
                        withAnimation(.easeOut(duration:0.25)) { introducing = false }
                        camera.start()
                    })
                    .transition(.opacity)
                }
            }
            .navigationTitle(introducing ? tr("Recording tips") : tr("Record"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(tr("Close")) { dismiss() }
                        .disabled(camera.recording || camera.preparing || saving)
                }
                ToolbarItem(placement:.primaryAction) {
                    if !introducing {
                        Button(tr("Tips")) { showTips = true }
                            .disabled(camera.recording || camera.preparing || saving)
                    }
                }
            }
            .sheet(isPresented:$showTips) {
                NavigationStack { RecordingTipsView() }
            }
        }
    }
}

/// The Checks home's folded groups, in the shape they are written there (Features/Checks/ChecksHomeView.swift itself
/// stands on the store and is left to Xcode): a title, one line on what is inside, a symbol, a remembered binding, and
/// a content with several views and a condition.
struct FoldedGroupCallSites: View {
    @AppStorage("checks.home.videoTestsOpen") private var videoTestsOpen = false
    @AppStorage("checks.home.neuroOpen") private var neuroOpen = false
    var hasRecordings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FoldedGroup(title: tr("Video tests"), supporting: tr("%lld tests filmed with this iPhone", 12),
                        systemImage: "video", isOpen: $videoTestsOpen) {
                Text(verbatim: "tiles")
            }
            FoldedGroup(title: tr("Neurological movements"), supporting: tr("Recorded for the doctor and never scored."),
                        systemImage: "hand.raised", isOpen: $neuroOpen) {
                Text(verbatim: "tiles")
                // Every recording of these tests by date, with what it measured on each side.
                if hasRecordings {
                    Label(tr("Movement record: every recording by date"), systemImage: "list.bullet.rectangle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.uxText)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        }
    }
}

// MARK: - 2026-11-29: colour by function and voice (RootView.swift, ChecksHomeView.swift, ProgressTab.swift)

/// The Exercise workspace as far as the root's voice code reads it.
final class FakeWorkspace: ObservableObject { var followAlong: Int? }

/// RootView's tabs — each wearing its function's pigment and symbol, the selected tab taking its own — its one sheet
/// with the pigment of what it is about, and the voice request carried out as far as the root goes. The lines are
/// RootView's own (Checks/static-check.py keeps the two in step); the tabs' contents are stand-ins.
struct TabCallSites: View {
    @StateObject private var presentation = PresentationCoordinator()
    @StateObject private var exerciseWorkspace = FakeWorkspace()
    @ObservedObject private var voice = VoiceCommands.shared
    @State private var tab = RootTabs.exercise
    var recoveryRequired = false
    var hasPerson = true
    var exerciseFirst = false

    var body: some View {
        TabView(selection: Binding(get: { RootTabs.current(tab) }, set: { tab = $0 })) {
            Text(verbatim: "exercise")
                .uxArea(.exercise)
                .tabItem { Label(tr("Exercise"),systemImage:UXArea.exercise.symbol) }.tag("exercise")
            NavigationStack {
                Text(verbatim: "checks")
            }
            .uxArea(.checks)
            .tabItem { Label(tr("Checks"),systemImage:UXArea.checks.symbol) }.tag("checks")
            NavigationStack {
                Text(verbatim: "records")
            }
            .uxArea(.records)
            .tabItem { Label(tr("Records"),systemImage:UXArea.records.symbol) }.tag("records")
        }
        // The selected tab takes its own function's pigment.
        .tint(UXArea(tab: tab).ink)
        .sheet(item: Binding(get: { presentation.modal }, set: { presentation.setModal($0) }),
               onDismiss: { presentation.sheetDismissed() }) { modal in
            modalContent(modal).uxArea(area(of: modal))
        }
            .onChange(of: voice.pending, initial: true) { _, request in carryOut(request) }
    }

    private var tabsShown: Bool {
        !recoveryRequired && (hasPerson || exerciseFirst)
    }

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

    private func area(of modal: RootModal) -> UXArea {
        switch modal {
        case .recording, .processing, .importTips, .exerciseTrends: return .records
        case .help, .report: return .checks
        case .profile, .settings: return UXArea(tab: tab)
        }
    }

    @ViewBuilder private func modalContent(_ modal: RootModal) -> some View {
        Text(verbatim: modal.rawValue)
    }
}

/// The Checks home's rows and its two buttons as they are written there, and the voice request it carries out.
struct ChecksHomeCallSites: View {
    struct Start: Identifiable { let kind: String; var trial = 1; var id: String { kind } }
    enum Program: String, Identifiable, CaseIterable { case falls, sppb, muscle; var id: String { rawValue } }
    @State private var start: Start?
    @State private var single: String?
    @State private var program: Program?
    @State private var report = false
    @State private var help = false
    @State private var unattended = false
    @ObservedObject private var voice = VoiceCommands.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                ForEach(Array(Program.allCases.enumerated()), id: \.element) { i, p in
                    if i > 0 { Divider().padding(.leading, 66) }
                    programRow(p)
                }
            }
            .uxRowCard()
            AdaptiveActionLayout(spacing: 10, fillsWidth: true) {
                Button { report = true } label: {
                    Label(tr("Report for the doctor"), systemImage: "doc.richtext")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .tint(Color.uxChecks)
                Button { help = true } label: {
                    Label(tr("When to get help"), systemImage: "cross.case")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .tint(Color.uxAlertText)
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
            Button { unattended = true } label: {
                HStack(spacing: 12) {
                    UXSymbolChip(systemImage: "tv")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("On your own, on the TV")).font(.headline).foregroundStyle(Color.uxText)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                        .accessibilityHidden(true)
                }
                .mgCard()
            }
            .buttonStyle(.plain)
        }
        .onChange(of: voice.pending, initial: true) { _, request in carryOutVoice(request) }
    }

    private func carryOutVoice(_ request: VoiceRequest?) {
        guard let request else { return }
        switch request.landing.step {
        case .test, .guidedCheck: break
        default: return
        }
        guard start == nil, single == nil, program == nil, !report, !help, !unattended else {
            voice.drop(request)
            return
        }
        switch voice.take(request, as: .checks) {
        case .test(let test):
            start = Start(kind: test.rawValue, trial: 1)
        case .guidedCheck(let check):
            program = Program(rawValue: check.rawValue)
        default:
            break
        }
    }

    private func programRow(_ p: Program) -> some View {
        Button { program = p } label: {
            HStack(spacing: 12) {
                UXSymbolChip(systemImage: "figure.fall")
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.rawValue).font(.headline).foregroundStyle(Color.uxText)
                    Text(p.rawValue)
                        .font(.subheadline)
                        .foregroundStyle(Color.uxSupportingText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The trends page's rows and its report button (ProgressTab.swift), and Settings' lines about the product.
struct RecordsCallSites: View {
    @State private var report = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            row(tr("Movement in each video"), tr("Speeds, joint ranges and left–right balance measured in every recording (descriptive)."),
                symbol: "figure.walk.motion")
            row(tr("Recorded exercises"), tr("How far you moved in each recorded exercise, day by day (video estimates)."),
                symbol: UXArea.exercise.symbol)
            // (SwiftUI's own link: this file's NavigationLink above is the stand-in for the title-and-destination form.)
            SwiftUI.NavigationLink { Text(verbatim: "export") } label: {
                    row(tr("Export for the Mac"), tr("Several days of your training diary and their videos, as one folder."),
                        symbol: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
            Button { report = true } label: {
                Label(tr("Report for the doctor"), systemImage: "doc.richtext").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.uxFilled)
            .uxArea(.checks)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: Brand.fullName).font(.headline).foregroundStyle(Color.uxText)
                Text(Brand.category).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                Text(Brand.tagline).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func row(_ title: String, _ supporting: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            UXSymbolChip(systemImage: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.uxText)
                Text(supporting).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.uxSupportingText)
                .accessibilityHidden(true)
        }
        .mgCard(padding: 14)
    }
}
