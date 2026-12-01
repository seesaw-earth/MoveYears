// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// "Export for the Mac": the person chooses days and what goes with them, and MoveYears makes one folder — the
// training diary of those days and their videos — in a documented format (EXCHANGE_FORMAT.md) for the Mac version
// in preparation. Nothing leaves the iPhone here: the folder is made in the app's own temporary place, and the
// person then sends it (AirDrop, a cable, Files) or does not.
//
// The screen is given a function that gathers what the device holds (ExchangeGather.swift, the only part that
// reaches the store), so the Linux type-check opens this file (Checks/linux/review-ui-typecheck.sh).

import SwiftUI

struct ExchangeExportView: View {
    /// What the device holds, gathered when the screen appears.
    let gather: () async -> ExchangeSource
    /// The app, for the manifest.
    let app: ExchangeManifest.App
    @StateObject private var model = ExchangeExportModel()
    @State private var movingToFiles = false

    var body: some View {
        List {
            switch model.phase {
            case .loading:
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 60) }
            case .choosing:
                if model.available.isEmpty { nothingYet } else { choosing }
            case .writing(let progress):
                writing(progress)
            case .ready(let url):
                ready(url)
            case .saved:
                saved
            case .failed(let why):
                failed(why)
            }
        }
        .navigationTitle(tr("Export for the Mac"))
        .task { await model.load(gather) }
        .onDisappear { model.close() }
    }

    // MARK: choosing

    private var nothingYet: some View {
        Section {
            Text(tr("Nothing to export yet. Days appear here once you have marked an exercise as done, recorded a session or made a video."))
                .font(.subheadline).foregroundStyle(Color.uxSupportingText)
        }
    }

    @ViewBuilder private var choosing: some View {
        Section {
            Text(tr("One folder with the days you choose: your training diary — what you marked as done, your recorded sessions — and their videos. It is made for the Mac version of MoveYears, which is in preparation; until then it is a copy of these records in a documented format."))
                .font(.subheadline).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section {
            HStack(spacing: 8) {
                quick(tr("Last 7 days")) { model.chooseLast(7) }
                quick(tr("Last 30 days")) { model.chooseLast(30) }
                quick(model.options.days.count == model.available.count ? tr("Deselect all") : tr("Select all")) {
                    if model.options.days.count == model.available.count { model.chooseNone() } else { model.chooseAll() }
                }
            }
            ForEach(model.available) { day in dayRow(day) }
        } header: {
            Text(tr("Which days"))
        } footer: {
            Text(tr("A day is listed when something was marked as done, recorded or tested on it. Stamps are kept for 60 days."))
        }
        Section {
            Toggle(isOn: $model.options.videos) { contentRow(tr("Videos"), tr("As recorded, each with its own name.")) }
            Toggle(isOn: $model.options.analysis) { contentRow(tr("Movement data already worked out"), tr("What MoveYears analysed on this iPhone, so the Mac need not do it again.")) }
            Toggle(isOn: $model.options.results) { contentRow(tr("Tests and questionnaires"), tr("The results of those days, and the tests' videos.")) }
            Toggle(isOn: $model.options.person) { contentRow(tr("Profile"), tr("Name, date of birth, height and the other entries.")) }
        } header: {
            Text(tr("Include"))
        }
        Section {
            Button { model.export(app: app) } label: {
                Label(tr("Make the folder"), systemImage: "folder.badge.plus").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.uxFilled)
            .disabled(!model.canExport)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            Text(Self.summary(days: model.options.days.count, estimate: model.estimate, videos: model.options.videos))
        } footer: {
            Text(tr("Nothing is sent anywhere: the folder is made on this iPhone, and you choose where it goes. It holds videos of you and records about your health."))
        }
    }

    private func quick(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }

    /// A day: chosen or not, its date, and what it holds.
    private func dayRow(_ day: ExchangeDaySummary) -> some View {
        let on = model.options.days.contains(day.day)
        return Button { model.toggle(day.day) } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? Color.uxRecords : Color.uxSupportingText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.date(day.date, .long)).font(.body).foregroundStyle(Color.uxText)
                    Text(Self.detail(day)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func contentRow(_ title: String, _ supporting: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Color.uxText)
            Text(supporting).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: making, ready, failed

    private func writing(_ progress: ExchangeProgress) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: progress.fraction)
                    .tint(Color.uxRecords)
                    .accessibilityLabel(tr("Making the folder"))
                Text(tr("Copying file %1$lld of %2$lld", min(progress.doneFiles + 1, max(progress.totalFiles, 1)), max(progress.totalFiles, 1)))
                    .font(.subheadline).monospacedDigit().foregroundStyle(Color.uxSupportingText)
            }
            .padding(.vertical, 6)
            Button(tr("Stop"), role: .cancel) { model.stop() }
                .frame(minHeight: 44)
        } header: {
            Text(tr("Making the folder"))
        } footer: {
            Text(tr("Each file is copied and checked. Stopping leaves nothing behind."))
        }
    }

    @ViewBuilder private func ready(_ url: URL) -> some View {
        Section {
            Label(url.lastPathComponent, systemImage: "folder.fill").font(.headline).foregroundStyle(Color.uxText)
            ShareLink(item: url) {
                Label(tr("Share the folder"), systemImage: "square.and.arrow.up").frame(minHeight: 44)
            }
            Button { movingToFiles = true } label: {
                Label(tr("Save to Files"), systemImage: "folder").frame(minHeight: 44)
            }
            .fileMover(isPresented: $movingToFiles, file: url) { result in
                if case .success = result { model.moved(true) } else { model.moved(false) }
            }
        } header: {
            Text(tr("The folder is ready"))
        } footer: {
            Text(tr("AirDrop sends it straight to a Mac; Files keeps it on this iPhone, in iCloud Drive or on a drive you connect. It holds videos of you and records about your health: send it only where you mean to. MoveYears keeps no copy of the folder once you leave this page."))
        }
        Section { Button(tr("Choose other days")) { model.startAgain() }.frame(minHeight: 44) }
    }

    private var saved: some View {
        Section {
            Label(tr("Saved to Files."), systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Color.uxText)
            Button(tr("Choose other days")) { model.startAgain() }.frame(minHeight: 44)
        }
    }

    private func failed(_ why: String) -> some View {
        Section {
            Label(tr("The folder could not be made."), systemImage: "exclamationmark.triangle").font(.headline).foregroundStyle(Color.uxCautionText)
            Text(why).font(.subheadline).foregroundStyle(Color.uxSupportingText)
            Button(tr("Try again")) { model.startAgain() }.frame(minHeight: 44)
        } footer: {
            Text(tr("Your videos and records are untouched: an export only reads them."))
        }
    }

    // MARK: words

    /// "1 session · 3 videos · 2 results · 4 stamps" — only what the day holds.
    static func detail(_ day: ExchangeDaySummary) -> String {
        var parts: [String] = []
        if day.sessions > 0 { parts.append(day.sessions == 1 ? tr("1 recorded session") : tr("%lld recorded sessions", day.sessions)) }
        if day.videos > 0 { parts.append(day.videos == 1 ? tr("1 video") : tr("%lld videos", day.videos)) }
        if day.results > 0 { parts.append(day.results == 1 ? tr("1 result") : tr("%lld results", day.results)) }
        if day.stamps > 0 { parts.append(day.stamps == 1 ? tr("1 stamp") : tr("%lld stamps", day.stamps)) }
        return parts.joined(separator: " · ")
    }

    /// Above the button: how many days, and how much the folder will weigh.
    static func summary(days: Int, estimate: (videos: Int, files: Int, bytes: Int64), videos: Bool) -> String {
        guard days > 0 else { return tr("Choose at least one day") }
        let chosen = days == 1 ? tr("1 day") : tr("%lld days", days)
        let size = ByteCountFormatter.string(fromByteCount: estimate.bytes, countStyle: .file)
        if estimate.files == 0 { return chosen }
        let listed = estimate.videos == 1 ? tr("1 video") : tr("%lld videos", estimate.videos)
        return videos ? tr("%1$@ · %2$@ · %3$@", chosen, listed, size) : tr("%1$@ · %2$@", chosen, size)
    }
}
