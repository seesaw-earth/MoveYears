// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell keeps MoveGrow's moment editor (a clip of a video, named, with a note) for marking what the doctor
// should see. The Growth tab became Progress (Features/Checks/ProgressTab.swift).

import SwiftUI
import AVKit

struct ClipSeed: Identifiable {
    let id = UUID()
    var start:Double
    var end:Double
    var title:String
}

struct MomentEditor: View {
    @EnvironmentObject private var store:LocalStore
    @Environment(\.dismiss) private var dismiss
    let memory:Memory
    @State private var title:String
    @State private var start:Double
    @State private var end:Double
    @State private var date:Date
    @State private var note = ""
    @State private var saving = false
    @StateObject private var playback:ClipPlayer
    init(memory:Memory,seed:ClipSeed) {
        self.memory = memory
        _title = State(initialValue:seed.title)
        let lo = min(max(0,seed.start),max(0,memory.duration-0.1))
        _start = State(initialValue:lo)
        _end = State(initialValue:min(memory.duration,max(lo+0.1,seed.end)))
        _date = State(initialValue:memory.date)
        _playback = StateObject(wrappedValue:ClipPlayer(url:LocalFiles.url(memory.filename)))
    }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    VideoPlayer(player:playback.player).frame(height:210)
                    Button(tr("Play %1$@–%2$@", clock(start), clock(end))) {playback.play(start:start,end:end)}
                }
                Section(tr("Choose a clip")) {
                    HStack {Text(tr("Start"));Spacer();Text(tr("%@ s", L10n.number(start, digits: 1))).monospacedDigit()}
                    Slider(value:$start,in:0...max(0.1,memory.duration),step:0.1).accessibilityLabel(tr("Clip start time"))
                    HStack {Text(tr("End"));Spacer();Text(tr("%@ s", L10n.number(end, digits: 1))).monospacedDigit()}
                    Slider(value:$end,in:0...max(0.1,memory.duration),step:0.1).accessibilityLabel(tr("Clip end time"))
                    if end <= start {Text(tr("The end must be after the start.")).foregroundStyle(Color.uxAlertText)}
                }
                Section {
                    TextField(tr("Give this moment a name"),text:$title)
                    Menu(tr("Ideas")) {
                        ForEach([tr("Lost balance"),tr("Needed the armrests"),tr("Short, shuffling steps"),tr("Turned slowly"),tr("Tremor")],id:\.self) { idea in Button(idea){title = idea} }
                    }
                    DatePicker(tr("Date"),selection:$date,in:...Date(),displayedComponents:.date)
                    TextField(tr("Add a note (optional)"),text:$note,axis:.vertical)
                } header: {
                    Text(tr("A moment to show the doctor"))
                } footer: {
                    Text(tr("Mark the seconds worth showing: a stumble, a hard turn, a tremor. The note goes with the clip."))
                }
            }.navigationTitle(tr("Mark a moment")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction){Button(tr("Cancel")){dismiss()}.disabled(saving)}
                    ToolbarItem(placement:.confirmationAction){Button(tr("Save")){
                        saving = true
                        Task {
                            do {
                                try await store.addMoment(Moment(memoryID:memory.id,title:title.trimmingCharacters(in:.whitespacesAndNewlines),date:date,start:start,end:end,note:note))
                                dismiss()
                            }catch{store.error = error.localizedDescription}
                            saving = false
                        }
                    }.disabled(saving || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || end <= start || end > memory.duration)}
                }
                .interactiveDismissDisabled(saving)
                .onDisappear {playback.stop()}
        }
    }
}

/// Observations that recur across recordings (one video is never enough to call a pattern).
/// Research builds only (DisplayPolicy.showsMovementChecks).
struct MotorTrendsSection: View {
    @EnvironmentObject private var store: LocalStore
    var body: some View {
        let trends = store.motorTrends().filter { $0.detectedSessions > 0 }
            .sorted { ($0.persistent ? 1 : 0, $0.severity, $0.detectedSessions) > ($1.persistent ? 1 : 0, $1.severity, $1.detectedSessions) }
        if !trends.isEmpty {
            VStack(alignment:.leading, spacing:10) {
                Text(tr("Across recordings")).font(.headline)
                ForEach(trends) { t in
                    VStack(alignment:.leading, spacing:3) {
                        HStack {
                            Text(t.name.text).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(tr("%1$lld of %2$lld", t.detectedSessions, t.evaluatedSessions)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if t.persistent {
                            Text(t.severity >= .discuss ? tr("Seen repeatedly. Worth mentioning at your next check-up.") : tr("Seen repeatedly."))
                                .font(.caption.weight(.semibold)).foregroundStyle(t.severity >= .discuss ? Color.uxCautionText : Color.uxRecords)
                        }
                        if let message = t.message?.text, !message.isEmpty {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        } else if let days = t.spanDays, t.detectedSessions > 1 {
                            Text(days == 1 ? tr("Over 1 day.") : tr("Over %lld days.", days)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth:.infinity, alignment:.leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius:12))
                }
                Text(tr("Counts recordings where a check could run. Patterns need several videos on different days."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
