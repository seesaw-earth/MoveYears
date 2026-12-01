// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// "When to get help" (MoveWell). The same words for everyone, never triggered by an analysis: what needs an
// emergency call, what needs a doctor soon, what to mention at the next check-up, and what to do after a fall.
// General public-health information (stroke warning signs, falls first aid), not advice about one person.
// A person can record something straight away for the doctor and mark any recording "for the doctor".

import SwiftUI

struct GetHelpView: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    /// The recording this was opened from, if any.
    var memoryID: UUID? = nil
    @State private var recording = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ReviewCard(title: tr("Call your emergency number now")) {
                        Text(tr("120 in mainland China, 911 in the US, 112 in Europe.")).font(.body.weight(.semibold))
                        bullets([
                            tr("Sudden weakness or numbness of the face, an arm or a leg, especially on one side"),
                            tr("Sudden trouble speaking or understanding, a drooping face, sudden loss of balance or of sight"),
                            tr("Chest pain, or sudden severe shortness of breath"),
                            tr("A fall with a blow to the head, especially when taking blood thinners, or confusion, vomiting or sleepiness after it"),
                            tr("After a fall: cannot get up, cannot put weight on a leg, or severe hip or groin pain"),
                            tr("Fainting or blacking out"),
                        ])
                        Text(tr("With stroke signs, note the time they started: treatment depends on it.")).font(.subheadline)
                    }
                    ReviewCard(title: tr("See a doctor soon")) {
                        bullets([
                            tr("A new fall, or falls happening more often"),
                            tr("Walking or balance getting worse over days or weeks"),
                            tr("A new tremor, new slowness or stiffness, or a foot that starts to drag"),
                            tr("Dizziness or light-headedness when standing up"),
                            tr("Several everyday abilities becoming hard within a few weeks"),
                            tr("Losing weight without trying"),
                        ])
                    }
                    ReviewCard(title: tr("Mention at your next check-up")) {
                        bullets([
                            tr("Being worried about falling, or avoiding going out because of it"),
                            tr("Difficulty walking 400 metres or climbing 10 steps"),
                            tr("Test results that changed by more than their measurement error"),
                            tr("All the medicines you take, including ones bought without a prescription"),
                        ])
                    }
                    ReviewCard(title: tr("If you fall")) {
                        bullets([
                            tr("Stay still for a moment. Check whether you are hurt before trying to move."),
                            tr("If you are hurt or cannot get up, call for help, and keep warm while you wait."),
                            tr("If you can: roll onto your side, get onto your hands and knees, crawl to a sturdy chair, and push up slowly with both hands."),
                            tr("Tell your doctor about every fall, even without injury."),
                        ])
                    }
                    if let memory = memoryID.flatMap({ store.memory($0) }) { thisVideo(memory) }
                    recordCard
                    markedVideos
                    Text(tr("General information, not advice about your situation. MoveYears’s results never mean that everything is fine; if something worries you, ask your doctor."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color.mgPaper)
            .navigationTitle(tr("When to get help"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } } }
            .sheet(isPresented: $recording) { RecordView(forDoctor: true).uxArea(.records) }
        }
        // Wherever it is opened from: this page is part of Checks.
        .uxArea(.checks)
    }

    private var recordCard: some View {
        ReviewCard(title: tr("Record it for the doctor")) {
            Text(tr("A short video of a stumble, a tremor or a difficult turn helps a doctor more than a description. Don’t wait for good light or framing."))
                .font(.body).fixedSize(horizontal: false, vertical: true)
            Button { recording = true } label: {
                Text(tr("Record now")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.uxFilled)
        }
    }

    private func thisVideo(_ m: Memory) -> some View {
        ReviewCard(title: tr("This recording")) {
            if m.forDoctor == true {
                Text(tr("Marked for the doctor")).font(.body.weight(.semibold))
                ShareLink(item: LocalFiles.url(m.filename)) {
                    Text(tr("Share the video")).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.uxFilled)
                Button { store.setForDoctor(false, for: m.id) } label: {
                    Text(tr("Remove “for the doctor” mark")).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else {
                Button { store.setForDoctor(true, for: m.id) } label: {
                    Text(tr("Mark this recording for the doctor")).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(Color.uxChecks)
            }
        }
    }

    @ViewBuilder private var markedVideos: some View {
        let marked = store.album.memories.filter { $0.forDoctor == true && $0.id != memoryID }.sorted { $0.date > $1.date }
        if !marked.isEmpty {
            ReviewCard(title: tr("Recordings marked for the doctor")) {
                ForEach(marked) { m in
                    HStack(spacing: 10) {
                        Thumbnail(filename: m.thumbnail).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.displayTitle).font(.body.weight(.semibold)).foregroundStyle(Color.mgInk).lineLimit(1)
                            Text(m.dateText).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        ShareLink(item: LocalFiles.url(m.filename)) {
                            Text(tr("Share")).font(.body.weight(.semibold))
                        }
                    }
                }
            }
        }
    }

    private func bullets(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "•").font(.body).foregroundStyle(Color.uxChecks).accessibilityHidden(true)
                    Text(item).font(.body).foregroundStyle(Color.mgInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
