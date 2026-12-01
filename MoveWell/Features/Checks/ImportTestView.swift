// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Tests filmed earlier — with the camera app, by a family member, at a clinic — chosen in Photos (one or several
// videos of the same test) and analysed like a test recorded in MoveWell. The conditions are asked once, as for a
// test done in the app. With one video a stopwatch value can be added if someone timed it: only that value is
// compared with the guidelines; the video gives its experimental estimate either way. Several videos are saved as
// one result each, dated when each was filmed and numbered as trials within a day, and analysed one after another
// in the background. There is no "Go" in such a video, so the analysis finds where the test starts.

import SwiftUI
import PhotosUI
import AVFoundation

struct ImportTestView: View {
    let kind: CheckKind
    var onFinish: (CheckRecord?) -> Void
    @EnvironmentObject private var store: LocalStore
    @State private var items: [PhotosPickerItem] = []
    /// The chosen videos, copied into the app's temporary folder (moved into the album on Save), in the order chosen.
    @State private var videos: [StagedTestVideo] = []
    @State private var loading = false
    @State private var problems: [String] = []
    @State private var tester: Tester = .family
    @State private var conditions = TestConditions()
    @State private var secondsText = ""
    @State private var counted = false
    @State private var count = 0
    @State private var measured = false
    @State private var reachCm = 0.0
    @State private var turnSteps = [0, 0]
    @State private var animalsCounted = false
    @State private var animals = 0
    @State private var note = ""
    @State private var saving = false

    /// The longest video taken for one test (a test with its setup takes a few minutes).
    static let maxSeconds = 10.0 * 60
    /// Videos of one test chosen at once.
    static let maxVideos = 10

    private var info: CheckInfo { CheckCatalog.info(kind) }
    /// Tests timed with a stopwatch.
    private var stopwatch: Bool { [.tug, .tugDual, .chair5, .walk4m].contains(kind) }
    /// A stopwatch value, count or ruler reading belongs to one video: asked only when one was chosen.
    private var asksValue: Bool { videos.count <= 1 }

    /// The stopwatch value typed in: nil when empty, NaN when it is not a plausible time.
    private var seconds: Double? {
        let text = secondsText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !text.isEmpty else { return nil }
        guard let v = Double(text), v > 0, v < 600 else { return .nan }
        return v
    }

    var body: some View {
        Form {
            Section {
                Text(info.shows).font(.body)
            }
            videoSection
            Section {
                Picker(tr("Who was there"), selection: $tester) {
                    ForEach(Tester.allCases) { Text(CheckCatalog.testerTitle($0)).tag($0) }
                }
                if [.tug, .tugDual, .walk4m].contains(kind) {
                    Picker(tr("Walking aid used"), selection: $conditions.walkingAid) {
                        ForEach(WalkingAid.allCases) { Text($0.title).tag($0) }
                    }
                }
                if [.chair5, .chair30, .tug, .tugDual].contains(kind) {
                    Toggle(tr("The chair has armrests"), isOn: Binding(get: { conditions.chairHasArms ?? false },
                                                                      set: { conditions.chairHasArms = $0 }))
                }
                if [.chair5, .chair30].contains(kind) {
                    Toggle(tr("Needed the arms to stand up"), isOn: Binding(get: { conditions.usedArms ?? false },
                                                                           set: { conditions.usedArms = $0 }))
                    Toggle(tr("The seat height was measured"), isOn: Binding(get: { conditions.chairHeightCm != nil },
                                                                            set: { conditions.chairHeightCm = $0 ? (conditions.chairHeightCm ?? 43) : nil }))
                    if conditions.chairHeightCm != nil {
                        Stepper(value: Binding(get: { conditions.chairHeightCm ?? 43 }, set: { conditions.chairHeightCm = $0 }), in: 35...60, step: 1) {
                            LabeledContent(tr("Seat height"), value: tr("%@ cm", L10n.number(conditions.chairHeightCm ?? 43, digits: 0)))
                        }
                    }
                }
                if kind == .armCurl {
                    Picker(tr("Arm with the weight"), selection: $conditions.side) {
                        Text(tr("Not sure")).tag(String?.none)
                        Text(tr("Right arm")).tag(String?.some("right"))
                        Text(tr("Left arm")).tag(String?.some("left"))
                    }
                }
                if kind == .sitReach {
                    Picker(tr("Straight leg"), selection: $conditions.side) {
                        Text(tr("Not sure")).tag(String?.none)
                        Text(tr("Right leg")).tag(String?.some("right"))
                        Text(tr("Left leg")).tag(String?.some("left"))
                    }
                }
                if kind == .backScratch {
                    Picker(tr("Hand over the shoulder"), selection: $conditions.side) {
                        Text(tr("Not sure")).tag(String?.none)
                        Text(tr("Right hand")).tag(String?.some("right"))
                        Text(tr("Left hand")).tag(String?.some("left"))
                    }
                }
            } header: {
                Text(tr("How the test was done"))
            }
            if asksValue, stopwatch || [.chair30, .armCurl, .step2min, .sitReach, .backScratch, .turn180].contains(kind) {
                Section {
                    if stopwatch {
                        TextField(tr("Seconds on the stopwatch"), text: $secondsText)
                            .keyboardType(.decimalPad)
                        if seconds?.isNaN == true {
                            Text(tr("Enter the time in seconds, for example 12.4.")).font(.subheadline).foregroundStyle(Color.uxCautionText)
                        }
                        if kind == .tugDual {
                            Toggle(tr("Someone counted the animals named"), isOn: $animalsCounted)
                            if animalsCounted {
                                Stepper(value: $animals, in: 0...60) {
                                    LabeledContent(tr("Different animals named"), value: "\(animals)")
                                }
                            }
                        }
                    } else if kind == .sitReach || kind == .backScratch {
                        Toggle(tr("Someone measured it with a ruler"), isOn: $measured)
                        if measured {
                            Stepper(value: $reachCm, in: kind == .sitReach ? -40...40 : -45...25, step: 0.5) {
                                LabeledContent(tr("Better trial"), value: CheckCatalog.signedCm(reachCm))
                            }
                        }
                    } else if kind == .turn180 {
                        Toggle(tr("Someone counted the steps"), isOn: $counted)
                        if counted {
                            ForEach(0..<2, id: \.self) { i in
                                Stepper(value: $turnSteps[i], in: 0...30) {
                                    LabeledContent(i == 0 ? tr("Steps turning right") : tr("Steps turning left"), value: "\(turnSteps[i])")
                                }
                            }
                        }
                    } else {
                        Toggle(kind == .chair30 ? tr("Someone counted the stands") : tr("Someone counted"), isOn: $counted)
                        if counted {
                            Stepper(value: $count, in: 0...(kind == .step2min ? 250 : 40)) {
                                LabeledContent(countTitle, value: "\(count)")
                            }
                        }
                    }
                } header: {
                    Text(tr("If someone timed it (optional)"))
                } footer: {
                    Text(tr("Only a stopwatch result is compared with the guidelines. Without one, you get the video’s experimental estimate."))
                }
            }
            Section(tr("Note")) {
                TextField(tr("Anything worth telling the doctor (optional)"), text: $note, axis: .vertical)
            }
            Section {
                Button { save() } label: {
                    if saving { ProgressView().frame(maxWidth: .infinity, minHeight: 48) } else {
                        Text(AnalysisWords.importButton(videos.count))
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }
                }
                .disabled(videos.isEmpty || loading || saving || (asksValue && seconds?.isNaN == true))
            } footer: {
                Text(videos.count > 1
                     ? AnalysisWords.importedSeveral
                     : tr("The video is copied into MoveYears on this iPhone; the original stays in Photos."))
            }
        }
        .navigationTitle(info.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { close() } } }
        .onChange(of: items) { _, picked in
            if !picked.isEmpty { load(picked) }
        }
        .interactiveDismissDisabled(saving)
    }

    private var videoSection: some View {
        Section {
            PhotosPicker(selection: $items, maxSelectionCount: Self.maxVideos, selectionBehavior: .ordered,
                         matching: .videos, preferredItemEncoding: .current) {
                Label(videos.isEmpty ? tr("Choose videos") : tr("Choose other videos"), systemImage: "photo.on.rectangle")
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .disabled(loading || saving)
            if loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(tr("Copying the videos…"))
                }
            }
            ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in
                LabeledContent {
                    Text(Duration.seconds(v.duration).formatted(.time(pattern: .minuteSecond))).monospacedDigit()
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        if videos.count > 1 { Text(tr("Video %lld", i + 1)).font(.subheadline.weight(.semibold)) }
                        Text(v.recorded.map { tr("Filmed %@", L10n.date($0, .long, time: .shortened)) } ?? tr("No date in the file"))
                            .font(.subheadline).foregroundStyle(v.recorded == nil ? Color.uxCautionText : Color.uxSupportingText)
                    }
                }
            }
            if videos.count > 1 {
                Text(tr("Each video is saved as its own result, dated when it was filmed. The answers below apply to all of them."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(problems, id: \.self) { problem in
                Text(problem).font(.subheadline).foregroundStyle(Color.uxCautionText)
            }
        } header: {
            Text(tr("The videos"))
        } footer: {
            Text(tr("Works best with the whole test from start to finish, one person in view from head to feet, and the phone held still. %@", info.camera))
        }
    }

    /// Copies the chosen videos into the app (one at a time), keeping those that can be used.
    private func load(_ picked: [PhotosPickerItem]) {
        loading = true
        problems = []
        for v in videos { try? FileManager.default.removeItem(at: v.url) }
        videos = []
        Task {
            defer { loading = false }
            var tooLong = 0, unreadable = 0
            for item in picked {
                do {
                    guard let video = try await item.loadTransferable(type: ImportedPhotoVideo.self) else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    let asset = AVURLAsset(url: video.url)
                    let length = try await asset.load(.duration).seconds
                    guard length.isFinite, length > 0 else {
                        try? FileManager.default.removeItem(at: video.url)
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    guard length <= Self.maxSeconds + 0.5 else {
                        try? FileManager.default.removeItem(at: video.url)
                        tooLong += 1
                        continue
                    }
                    let recorded = await BatchImporter.recordingDate(asset)
                    videos.append(StagedTestVideo(url: video.url, duration: length, recorded: recorded))
                } catch {
                    unreadable += 1
                }
            }
            if tooLong > 0 {
                problems.append(tooLong == 1
                    ? tr("This video is longer than %lld minutes. Trim it to the test in Photos, then choose it again.", Int(Self.maxSeconds / 60))
                    : tr("%1$lld videos are longer than %2$lld minutes and were left out. Trim them to the test in Photos.", tooLong, Int(Self.maxSeconds / 60)))
            }
            if unreadable > 0 {
                problems.append(unreadable == 1 ? tr("1 video could not be opened.") : tr("%lld videos could not be opened.", unreadable))
            }
        }
    }

    private func save() {
        guard !videos.isEmpty else { return }
        saving = true
        problems = []
        conditions.tester = tester
        if kind == .chair5 || kind == .chair30 { conditions.bodyMassKg = store.album.person?.weightKg }
        // The value someone measured belongs to the one video chosen.
        var timed: TimedResult?
        if asksValue {
            if stopwatch, let s = seconds, !s.isNaN { timed = TimedResult(seconds: s) }
            if [.chair30, .armCurl, .step2min].contains(kind), counted { timed = TimedResult(count: count) }
            if kind == .sitReach || kind == .backScratch, measured { timed = TimedResult(trials: [reachCm], value: reachCm) }
            if kind == .turn180, counted {
                timed = TimedResult(turns: [TurnTrial(direction: "right", steps: turnSteps[0] > 0 ? turnSteps[0] : nil),
                                            TurnTrial(direction: "left", steps: turnSteps[1] > 0 ? turnSteps[1] : nil)])
            }
            if kind == .tugDual, animalsCounted, timed != nil { timed?.animals = animals }
        }
        // Oldest first, so that trials within a day are numbered in the order they were filmed.
        let queue = videos.sorted { ($0.recorded ?? .distantFuture) < ($1.recorded ?? .distantFuture) }
        Task {
            var last: CheckRecord?
            for v in queue {
                let day = v.recorded ?? Date()
                var c = conditions
                c.trial = store.checks(of: kind).filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.count + 1
                if kind == .tugDual {
                    // The ordinary TUG of the same day, for the difference (as in a test done in the app).
                    c.singleTaskSeconds = store.checks(of: .tug)
                        .first { Calendar.current.isDate($0.date, inSameDayAs: day) && $0.timed?.unable != true && $0.timed?.seconds != nil }?
                        .timed?.seconds
                }
                // As in a test done in the app: five chair stands with the arms count as not possible (SPPB).
                var t = timed
                if kind == .chair5, c.usedArms == true {
                    if t == nil { t = TimedResult() }
                    t?.unable = true
                }
                let record = CheckRecord(date: day, kind: kind, conditions: c, timed: t, note: note)
                do {
                    _ = try await store.importTestVideo(from: v.url, recordedDate: v.recorded, record: record)
                    videos.removeAll { $0.id == v.id }
                    last = store.check(record.id) ?? record
                } catch {
                    saving = false
                    problems = [tr("The video could not be added. %@", error.localizedDescription)]
                    return                                  // the rest stay chosen; Save tries them again
                }
            }
            onFinish(last)
        }
    }

    private var countTitle: String {
        switch kind {
        case .armCurl: return tr("Full curls in 30 seconds")
        case .step2min: return tr("Right-knee lifts to the tape")
        default: return tr("Full stands in 30 seconds")
        }
    }

    private func close() {
        for v in videos { try? FileManager.default.removeItem(at: v.url) }
        onFinish(nil)
    }
}

/// A video chosen in Photos, copied into the app's temporary folder until Save.
struct StagedTestVideo: Identifiable {
    let id = UUID()
    let url: URL
    let duration: Double
    let recorded: Date?
}
