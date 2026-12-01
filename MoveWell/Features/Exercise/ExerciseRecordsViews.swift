// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise records as a stamp card (ExerciseStamps.swift has the reasons and the rules): the stamp, the results
// tiles, the big rows to tick, the week of stamps, the month's stamp card, and the TV's results board.
//
// Laid out like a game console's results screen: one big moment (the person's own stamp landing on the day), big
// numbers on solid coloured tiles, rows as big as a finger, one primary button at the bottom. Every colour pair is
// measured (Checks/contrast-check.py); every state is also in words or a symbol; at the largest text sizes the tiles
// stack; with Reduce Motion the stamp simply appears.

import SwiftUI

// MARK: - The stamp

/// Two rings in the stamp's ink, the day's number, a slight tilt as a hand leaves it. Not stamped: a dashed ring
/// waiting for the person's own stamp, upright.
struct ExerciseStamp: View {
    var day: Int?
    var stamped: Bool
    var size: CGFloat
    var tilt: Double = 0
    /// A check under the number (the summary's big stamp).
    var check = false

    var body: some View {
        ZStack {
            if stamped {
                Circle().strokeBorder(Color.uxStampInk, lineWidth: max(2, size * 0.045))
                Circle().strokeBorder(Color.uxStampInk, lineWidth: max(1, size * 0.016)).padding(size * 0.1)
            } else {
                Circle().strokeBorder(Color.uxSupportingText.opacity(0.75),
                                      style: StrokeStyle(lineWidth: max(1.5, size * 0.03), dash: [max(3, size * 0.07), max(3, size * 0.05)]))
            }
            VStack(spacing: size * 0.01) {
                if let day {
                    Text("\(day)").font(.system(size: size * (check ? 0.34 : 0.4), weight: stamped ? .black : .semibold, design: .rounded))
                        .monospacedDigit()
                }
                if check && stamped {
                    Image(systemName: "checkmark").font(.system(size: size * 0.15, weight: .heavy))
                }
            }
            .foregroundStyle(stamped ? Color.uxStampInk : Color.uxSupportingText)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(stamped ? tilt : 0))
        .accessibilityHidden(true)
    }
}

// MARK: - Results tiles

/// One big number on a solid tile, with what it counts.
struct ExerciseResultTile: Identifiable {
    let id: String
    let number: String
    let unit: String?
    let label: String
    let fill: Color
    let symbol: String
}

/// The summary's tiles side by side; stacked at the largest text sizes.
struct ExerciseResultTiles: View {
    let tiles: [ExerciseResultTile]
    var reading: UXReading = .handheld
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize && reading == .handheld {
            VStack(spacing: UXSpace.m) { ForEach(tiles) { tile($0) } }
        } else {
            HStack(alignment: .top, spacing: reading == .tv ? 24 : 10) { ForEach(tiles) { tile($0) } }
        }
    }

    private func tile(_ t: ExerciseResultTile) -> some View {
        // In the hand: text styles (Dynamic Type); on a stand or a TV: fixed sizes read from a few metres.
        let far: (number: CGFloat, unit: CGFloat, label: CGFloat, symbol: CGFloat)? =
            reading == .tv ? (110, 40, 30, 34) : (reading == .stand ? (64, 26, 20, 24) : nil)
        return VStack(alignment: .leading, spacing: far == nil ? 8 : 12) {
            Image(systemName: t.symbol).font(far.map { .system(size: $0.symbol, weight: .bold) } ?? .title3.weight(.bold))
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(t.number)
                    .font(far.map { .system(size: $0.number, weight: .black, design: .rounded) } ?? .system(.largeTitle, design: .rounded).weight(.black))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let unit = t.unit {
                    Text(unit).font(far.map { .system(size: $0.unit, weight: .heavy, design: .rounded) } ?? .system(.headline, design: .rounded).weight(.heavy))
                        .lineLimit(1)
                }
            }
            Text(t.label)
                .font(far.map { .system(size: $0.label, weight: .semibold) } ?? .subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.uxOnPhase)
        .padding(reading == .tv ? 28 : 14)
        .frame(maxWidth: .infinity, minHeight: reading == .tv ? 300 : (reading == .stand ? 190 : 124), alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: reading == .tv ? 36 : 22, style: .continuous).fill(t.fill))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.label)
        .accessibilityValue([t.number, t.unit].compactMap { $0 }.joined(separator: " "))
    }

    /// The summary's three: how long the demonstrations played, how many played to their end, the days stamped this week.
    static func summary(_ r: ExerciseResults, stampedThisWeek: Int?) -> [ExerciseResultTile] {
        var tiles = [
            ExerciseResultTile(id: "time", number: r.playedTime.number, unit: r.playedTime.unit,
                               label: tr("demonstrations played"), fill: .uxTileTime, symbol: "play.circle.fill"),
            ExerciseResultTile(id: "played", number: "\(r.finished)", unit: "/\(r.total)",
                               label: tr("played to the end"), fill: .uxTilePlayed, symbol: "flag.checkered"),
        ]
        if let stampedThisWeek {
            tiles.append(ExerciseResultTile(id: "week", number: "\(stampedThisWeek)", unit: nil,
                                            label: tr("days stamped this week"), fill: .uxTileWeek, symbol: "calendar"))
        }
        return tiles
    }
}

// MARK: - Rows to tick

/// "I did this" as a big row: a dashed circle that becomes a filled check. A toggle to VoiceOver.
struct ExerciseDoneToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                ZStack {
                    if on {
                        Circle().fill(Color.uxExercise)
                        Image(systemName: "checkmark").font(.title3.weight(.heavy)).foregroundStyle(Color.uxOnAccent)
                    } else {
                        Circle().strokeBorder(Color.uxSupportingText.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, dash: [5, 4]))
                    }
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 72)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? Color.uxExerciseSoft : Color.uxRowFill))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? Color.clear : Color.uxRowLine, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

// MARK: - The week

/// This week's seven days as small stamps, today ringed. Days to come are faint.
struct ExerciseWeekStamps: View {
    let days: [ExerciseDay]
    var size: CGFloat = 36

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        HStack(spacing: 0) {
            ForEach(days) { d in
                let isToday = cal.isDate(d.date, inSameDayAs: today)
                VStack(spacing: 6) {
                    Text(d.date.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.narrow)))
                        .font(.caption.weight(isToday ? .heavy : .semibold))
                        .foregroundStyle(isToday ? Color.uxText : Color.uxSupportingText)
                    ExerciseStamp(day: cal.component(.day, from: d.date), stamped: d.done, size: size,
                                  tilt: ExerciseStampMonth.tilt(ExerciseNotes.dayKey(d.date)))
                        .padding(3)
                        .overlay(Circle().strokeBorder(isToday ? Color.uxText : Color.clear, lineWidth: 2.5))
                        .opacity(d.date > today ? 0.45 : 1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Days with exercise this week: %lld", days.filter(\.done).count))
    }
}

// MARK: - The stamp card

/// A month of stamps, the chosen day's exercises, and what the card is not. From the Exercise tab's week.
struct ExerciseStampCardView: View {
    @ObservedObject var notes: ExerciseNotes
    /// Exercise names by ID (the library).
    let names: [String: String]
    let onDone: () -> Void
    @State private var anchor = Date()
    @State private var chosen: String?

    var body: some View {
        let month = notes.month(containing: anchor)
        let day = month.days.first { $0.key == chosen } ?? month.days.first { $0.isToday } ?? month.days.last { !$0.isFuture }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UXSpace.l) {
                    header(month)
                    grid(month, chosen: day?.key)
                    if let day { detail(day) }
                    Text(tr("The stamps are your own record: no counting of days in a row, no goals; a day off takes nothing away. They stay on this iPhone, apart from the tests and the videos."))
                        .font(.footnote).foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(Color.mgPaper.ignoresSafeArea())
            .navigationTitle(tr("Exercise stamp card"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), action: onDone) }
            }
        }
    }

    private func header(_ month: ExerciseStampMonth) -> some View {
        HStack {
            monthButton("chevron.left", tr("Previous month"), enabled: month.hasEarlier, by: -1)
            Spacer()
            VStack(spacing: 2) {
                Text(month.start.formatted(Date.FormatStyle(locale: L10n.locale).year().month(.wide)))
                    .font(.system(.title2, design: .rounded).weight(.heavy)).foregroundStyle(Color.uxText)
                Text(tr("Days stamped: %lld", month.stampedDays)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
            }
            Spacer()
            monthButton("chevron.right", tr("Next month"), enabled: month.hasLater, by: 1)
        }
    }

    private func monthButton(_ symbol: String, _ label: String, enabled: Bool, by months: Int) -> some View {
        Button {
            anchor = Calendar.current.date(byAdding: .month, value: months, to: anchor) ?? anchor
            chosen = nil
        } label: {
            Image(systemName: symbol).font(.headline.weight(.heavy))
                .frame(width: UXSpace.minTarget + 4, height: UXSpace.minTarget + 4)
                .background(Circle().fill(Color.uxRowFill))
                .overlay(Circle().strokeBorder(Color.uxRowLine, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.uxExercise)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private func grid(_ month: ExerciseStampMonth, chosen: String?) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(month.weekdays.enumerated()), id: \.offset) { _, w in
                    Text(w).font(.footnote.weight(.bold)).foregroundStyle(Color.uxSupportingText)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<month.leading, id: \.self) { _ in Color.clear.frame(height: 52) }
                ForEach(month.days) { d in cell(d, chosen: d.key == chosen) }
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.uxRowFill))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.uxRowLine, lineWidth: 2))
    }

    private func cell(_ d: ExerciseStampDay, chosen: Bool) -> some View {
        Button { self.chosen = d.key } label: {
            ZStack {
                if chosen {
                    Circle().fill(d.stamped ? Color.uxStampInk : Color.uxRowLine).frame(width: 46, height: 46)
                    Text("\(d.day)").font(.system(.body, design: .rounded).weight(.black)).monospacedDigit()
                        .foregroundStyle(d.stamped ? Color.uxOnAccent : Color.uxText)
                } else if d.stamped {
                    ExerciseStamp(day: d.day, stamped: true, size: 44, tilt: ExerciseStampMonth.tilt(d.key))
                } else {
                    Text("\(d.day)").font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                        .foregroundStyle(d.isToday ? Color.uxText : Color.uxSupportingText)
                }
            }
            .frame(width: 50, height: 50)
            .overlay(Circle().strokeBorder(d.isToday ? Color.uxText : Color.clear, lineWidth: 2.5))
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(d.isFuture)
        .opacity(d.isFuture ? 0.35 : 1)
        .accessibilityLabel(dayLabel(d))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func dayLabel(_ d: ExerciseStampDay) -> String {
        let date = d.date.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.wide).day().month(.wide))
        if d.stamped { return date + ", " + tr("stamped: %lld exercises", d.exercises.count) }
        return d.isToday ? date + ", " + tr("today") : date
    }

    @ViewBuilder private func detail(_ d: ExerciseStampDay) -> some View {
        VStack(alignment: .leading, spacing: UXSpace.s) {
            Text(d.date.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.wide).day().month(.wide)))
                .font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(Color.uxText)
            if d.stamped {
                Text(tr("Exercises you marked as done: %lld", d.exercises.count)).font(.subheadline).foregroundStyle(Color.uxSupportingText)
                FlowChips(items: d.exercises.map { names[$0] ?? tr("An exercise no longer in the library") })
            } else if d.beforeKept {
                Text(tr("Marks are kept for 60 days; nothing is known of this day.")).font(.subheadline).foregroundStyle(Color.uxSupportingText)
            } else {
                Text(d.isToday ? tr("No stamp yet today.") : tr("No stamp on this day."))
                    .font(.subheadline).foregroundStyle(Color.uxSupportingText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Exercise names as chips that wrap to the next line.
struct FlowChips: View {
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: UXSpace.s) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, name in
                Label(name, systemImage: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.uxOnExerciseSoft)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.uxExerciseSoft))
            }
        }
    }
}

// MARK: - The TV's results board

/// At the end, on the TV (or the phone on its stand): the headline and two big tiles — nothing personal (no routine
/// title), nothing to press there. The person ticks what they did and stamps the day on the phone.
struct ExerciseResultsBoard: View {
    let results: ExerciseResults
    var reading: UXReading = .tv
    /// The recorded exercise: what the files confirmed.
    var recordingLine: String?

    var body: some View {
        let tv = reading == .tv
        VStack(alignment: .leading, spacing: tv ? 36 : 20) {
            HStack(spacing: tv ? 28 : 16) {
                ExerciseStamp(day: nil, stamped: !results.endedEarly, size: tv ? 120 : 72, tilt: -8)
                    .overlay {
                        Image(systemName: results.endedEarly ? "pause" : "checkmark")
                            .font(.system(size: tv ? 48 : 28, weight: .heavy))
                            .foregroundStyle(results.endedEarly ? Color.uxSupportingText : Color.uxStampInk)
                    }
                Text(results.title)
                    .font(.system(size: tv ? 84 : 44, weight: .black, design: .rounded))
                    .foregroundStyle(Color.uxText)
            }
            ExerciseResultTiles(tiles: ExerciseResultTiles.summary(results, stampedThisWeek: nil), reading: reading)
            VStack(alignment: .leading, spacing: tv ? 12 : 8) {
                if let recordingLine {
                    Label(recordingLine, systemImage: "video")
                        .font(.system(size: tv ? 30 : 20, weight: .semibold))
                        .foregroundStyle(Color.uxSupportingText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Label(tr("On the phone: tick what you did and stamp the day."), systemImage: "iphone")
                    .font(.system(size: tv ? 34 : 22, weight: .bold))
                    .foregroundStyle(Color.uxText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, tv ? 72 : 20)
        .padding(.vertical, tv ? 56 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
