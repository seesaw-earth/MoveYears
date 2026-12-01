// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The album's list, arranged (RecordingGroups): a heading for each training plan or exercise with how many videos it
// has, and under it the days or months with their grid of videos — or, by date alone, just the days or months, as
// before. By training plan there is one more level: under the plan each of its exercises is a row that opens in place
// (a native disclosure: its name, how many videos), and its days or months are inside; a plan's only exercise is open.
// The choice of arrangement is a menu beside the Days / Months control. Generic over the tile, so the album's own
// cell (thumbnail, selection, link) stays in MemoriesView and this file needs no album (checked on Linux:
// review-ui-typecheck.sh).

import SwiftUI

/// "Arranged by": date, training plan or exercise.
struct RecordingArrangementMenu: View {
    @Binding var arrangement: String

    static func title(_ a: RecordingArrangement) -> String {
        switch a {
        case .date: return tr("By date")
        case .plan: return tr("By training plan")
        case .exercise: return tr("By exercise")
        }
    }

    var body: some View {
        let current = RecordingArrangement(rawValue: arrangement) ?? .date
        Menu {
            ForEach(RecordingArrangement.allCases) { a in
                Button { arrangement = a.rawValue } label: {
                    if a == current { Label(Self.title(a), systemImage: "checkmark") } else { Text(Self.title(a)) }
                }
            }
        } label: {
            Label(Self.title(current), systemImage: "rectangle.3.group")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .accessibilityLabel(tr("Arrange recordings"))
        .accessibilityValue(Self.title(current))
    }
}

struct ArrangedRecordings<Tile: View>: View {
    let groups: [RecordingGroup]
    let byDay: Bool
    /// A group's heading (nil: none — everything by date).
    let title: (RecordingGroup) -> String?
    let columns: [GridItem]
    @ViewBuilder let tile: (UUID) -> Tile
    /// The exercises under a plan whose row was opened or closed by hand ("plan/exercise"; RecordingGroups.isOpen).
    @State private var toggled: Set<String> = []

    var body: some View {
        ForEach(groups) { group in
            let heading = title(group)
            if let heading {
                HStack(alignment: .firstTextBaseline) {
                    Text(heading).font(.title3.weight(.semibold)).foregroundStyle(Color.uxText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(Self.videos(group.count))
                        .font(.subheadline).monospacedDigit().foregroundStyle(Color.uxSupportingText)
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            if group.children.isEmpty {
                days(group.buckets, prominent: heading == nil)
            } else {
                // One level further: the plan's exercises, each opening onto its own days or months.
                ForEach(group.children) { child in
                    let path = group.id + "/" + child.id
                    let only = group.children.count == 1
                    DisclosureGroup(isExpanded: Binding(get: { RecordingGroups.isOpen(only: only, toggled: toggled.contains(path)) },
                                                        set: { open in if open != only { toggled.insert(path) } else { toggled.remove(path) } })) {
                        VStack(alignment: .leading, spacing: 10) { days(child.buckets, prominent: false) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(title(child) ?? "").font(.headline).foregroundStyle(Color.uxText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(Self.videos(child.count))
                                .font(.subheadline).monospacedDigit().foregroundStyle(Color.uxSupportingText)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                    .tint(Color.uxRecords)
                    .padding(.leading, 12)
                }
            }
        }
    }

    private static func videos(_ count: Int) -> String { count == 1 ? tr("1 video") : tr("%lld videos", count) }

    /// The days or months of a group with their grid of videos.
    @ViewBuilder private func days(_ buckets: [RecordingBucket], prominent: Bool) -> some View {
        ForEach(buckets) { bucket in
            Text(byDay ? L10n.date(bucket.date, .long) : L10n.monthYear(bucket.date))
                .font(prominent ? .headline : .subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.uxText : Color.uxSupportingText)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(bucket.ids, id: \.self) { id in tile(id) }
            }
        }
    }
}
