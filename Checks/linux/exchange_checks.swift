// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exchange folder (MoveWell/Exchange): what goes into it, and the folder itself as ExchangeWriter writes it — on
// real files in a temporary place, read back with the format's own decoder. With MOVEWELL_EXCHANGE_SAMPLE set, a
// folder is also left there for the Python reader (Scripts/read-exchange.py), which knows none of this code.
import Foundation

enum ExchangeChecks {
    static func check(_ ok: Bool, _ what: String) {
        precondition(ok, what)
        print("  ✓", what)
    }

    static func run() throws {
        let fm = FileManager.default
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func at(_ d: Int, _ h: Int, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: min))! }
        let base = fm.temporaryDirectory.appendingPathComponent("exchange-checks-\(UUID().uuidString)", isDirectory: true)
        let data = base.appendingPathComponent("data", isDirectory: true), out = base.appendingPathComponent("out", isDirectory: true)
        try fm.createDirectory(at: data, withIntermediateDirectories: true)
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        func put(_ name: String, _ bytes: Int, seed: UInt8) throws {
            var d = Data(count: bytes)
            for i in 0..<bytes { d[i] = UInt8(truncatingIfNeeded: i &* 31 &+ Int(seed)) }
            try d.write(to: data.appendingPathComponent(name))
        }

        // Format: days, names, dates.
        check(ExchangeFormat.dayKey(at(28, 23, 59), calendar: cal) == "2026-11-28" && ExchangeFormat.dayKey(at(29, 0, 1), calendar: cal) == "2026-11-29",
              "a day is the calendar's day, up to midnight")
        check(ExchangeFormat.date(ofDay: "2026-11-28", calendar: cal) == at(28, 0), "a day's key gives its start back")
        check(ExchangeFormat.date(ofDay: "2026-13-40", calendar: cal) == nil && ExchangeFormat.date(ofDay: "2026-2-3", calendar: cal) == nil &&
              ExchangeFormat.date(ofDay: "yesterday!", calendar: cal) == nil && ExchangeFormat.date(ofDay: "+2026-11-28", calendar: cal) == nil &&
              ExchangeFormat.date(ofDay: "2026-11-28-1", calendar: cal) == nil, "what is not a day is not read as one")
        check(ExchangeFormat.folderName(days: ["2026-11-29", "2026-11-22", "2026-11-25"]) == "MoveYears 2026-11-22 to 2026-11-29" &&
              ExchangeFormat.folderName(days: ["2026-11-29"]) == "MoveYears 2026-11-29", "the folder is named after its days, in plain ASCII")
        check(ExchangeFormat.canRead("moveyears.exchange/1") && !ExchangeFormat.canRead("moveyears.exchange/2") && !ExchangeFormat.canRead("movewell.check-results/2"),
              "version 1 reads version 1 and refuses another")
        let fine = Date(timeIntervalSince1970: 1_795_000_000.125)
        let text = ExchangeFormat.string(from: fine)
        check(text == "2026-11-18T11:06:40.125Z", "dates are ISO 8601 in UTC with milliseconds (\(text))")
        let encoded = String(data: try ExchangeFormat.encoder().encode([fine]), encoding: .utf8) ?? ""
        check(encoded.contains("\"2026-11-18T11:06:40.125Z\""), "… and the folder's JSON writes them so")
        let back = try ExchangeFormat.decoder().decode([Date].self, from: Data("[\"\(text)\", \"2026-11-28T06:03:22Z\"]".utf8))
        check(abs(back[0].timeIntervalSince(fine)) < 0.0005 && back[1] == Date(timeIntervalSince1970: 1_795_845_802), "… read back to the millisecond, with or without a fraction")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var agree = true
        for t in [0.0, -1.0, -0.001, 951_782_400.0, 951_868_799.999, 1_709_164_800.0, 4_102_444_799.5, -2_208_988_800.0, 1_795_000_000.4996, 253_402_300_799.0] {
            let d = Date(timeIntervalSince1970: t), written = ExchangeFormat.string(from: d)
            let rounded = Date(timeIntervalSince1970: (t * 1000).rounded() / 1000)
            if written != iso.string(from: rounded) || abs((ExchangeFormat.date(from: written) ?? .distantPast).timeIntervalSince(rounded)) > 0.0005 { agree = false; print("    disagree:", t, written, iso.string(from: rounded)) }
        }
        check(agree, "… the same text as Foundation's ISO 8601 for instants before 1970, on leap days and at the ends of days and years")
        check(["2026-02-30T00:00:00Z", "2026-11-28T24:00:00Z", "2026-11-28T06:03:22+08:00", "2026-11-28 06:03:22Z", "2026-11-28T06:03:22.Z", "2026-11-28T06:03:22Zx", ""]
            .allSatisfy { ExchangeFormat.date(from: $0) == nil }, "what is not such a date is refused: an impossible day, another time zone, a stray character")
        check(ExchangeWriter.sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA-256 of “abc” (FIPS 180-4)")

        // What the device holds.
        let seg1 = UUID(), seg5 = UUID(), sessionID = UUID(), otherSession = UUID()
        let plan = PlanOrigin(planID: "plan-own-1", session: 1, planName: "My mornings")
        var m1 = Memory(id: seg1, date: at(28, 9), title: "Neck turn", duration: 42.5, filename: ExerciseSessionStore.videoName(seg1))
        m1.exercise = ExerciseLink(sessionID: sessionID, attemptID: UUID(), segmentID: seg1, exerciseID: "neck_turn", plan: plan)
        m1.poseStorage = "mgpose1"; m1.analysisStage = .complete; m1.poseEstimator = "instanthmr-medium"
        var m2 = Memory(id: UUID(), date: at(28, 10), title: "", duration: 20, filename: "recording-test.MP4")
        let c1 = CheckRecord(date: at(28, 10), kind: .tug, memoryID: m2.id, timed: TimedResult(seconds: 9.4))
        m2.checkID = c1.id
        m2.poseStorage = "mgpose1"; m2.analysisStage = .quick
        let m3 = Memory(id: UUID(), date: at(29, 0, 1), title: "", duration: 12, filename: "recording-other.mov")
        var m4 = Memory(id: UUID(), date: at(27, 18), title: "", duration: 30, filename: "recording-not-chosen.mov")
        m4.analysisError = "x"
        var m5 = Memory(id: seg5, date: at(28, 23, 59), title: "Shoulder roll", duration: 31, filename: ExerciseSessionStore.videoName(seg5))
        m5.exercise = ExerciseLink(sessionID: sessionID, attemptID: UUID(), segmentID: seg5, exerciseID: "shoulder_roll", plan: plan)
        var s1 = ExerciseSessionRecord(id: sessionID, startedAt: at(28, 8, 58), title: "My mornings · Session 2",
                                       items: [.init(exerciseID: "neck_turn", cycles: 6, cycleSeconds: 6, restSeconds: 20),
                                               .init(exerciseID: "shoulder_roll", cycles: 6, cycleSeconds: 5, restSeconds: 20)], pace: "normal")
        s1.plan = plan
        s1.attempts = [ExerciseAttemptRecord(id: UUID(), exerciseID: "neck_turn", ordinal: 0, cycles: 6, startedAt: at(28, 9))]
        let s2 = ExerciseSessionRecord(id: otherSession, startedAt: at(26, 8), title: "Earlier", items: [.init(exerciseID: "trunk_twist", cycles: 4, cycleSeconds: 6, restSeconds: 20)], pace: "slow")
        let c2 = CheckRecord(date: at(29, 11), kind: .tremor)
        let a1 = AbilityEntry(date: at(29, 12), item: .tenSteps, level: .someDifficulty)
        try put(m1.filename, 3 * (1 << 20) + 17, seed: 1)            // more than one megabyte: the digest is read in parts
        try put(m2.filename, 70_000, seed: 2)
        try put(m3.filename, 50_000, seed: 3)
        try put(m4.filename, 40_000, seed: 4)                        // m5's file is gone
        for (name, seed) in [(PoseFiles.processed(seg1), 5), (PoseFiles.raw(seg1), 6), (PoseFiles.hmr(seg1), 7), (PoseFiles.partial(seg1), 8),
                             (PoseFiles.hmrPartial(seg1), 9), (PoseFiles.processed(m2.id), 10), (PoseFiles.partial(m2.id), 11), (PoseFiles.processed(m3.id), 12)] {
            try put(name, 9_000 + seed, seed: UInt8(seed))
        }
        let person = Person(name: "Test Person", birthday: cal.date(from: DateComponents(year: 1954, month: 3, day: 2))!, sex: .female, heightCm: 162)
        let source = ExchangeSource(memories: [m3, m1, m4, m2, m5], checks: [c2, c1], abilities: [a1], sessions: [s2, s1],
                                    doneMarks: ["2026-11-28|shoulder_roll", "2026-11-28|neck_turn", "2026-11-27|neck_turn", "not a mark", "2026-11-28|"],
                                    planStamps: [.init(planID: "plan-own-1", session: 1, day: "2026-11-28"), .init(planID: "plan-own-1", session: 1, day: "2026-11-28"),
                                                 .init(planID: "sample-seated", session: 0, day: "2026-11-25")],
                                    person: person,
                                    exerciseNames: ["neck_turn": ["en": "Neck turn", "zh-Hans": "转头"], "shoulder_roll": ["en": "Shoulder roll"],
                                                    "trunk_twist": ["en": "Trunk twist"], "never_used": ["en": "Never used"]],
                                    planNames: ["sample-seated": "Seated: neck and shoulders"])
        func size(_ name: String) -> Int64? { (try? fm.attributesOfItem(atPath: data.appendingPathComponent(name).path)[.size] as? NSNumber)?.int64Value }

        // The days to choose from.
        let available = ExchangeBuilder.availableDays(source, calendar: cal, fileBytes: size)
        check(available.map(\.day) == ["2026-11-29", "2026-11-28", "2026-11-27", "2026-11-26", "2026-11-25"], "every day that holds something, newest first")
        let d28 = available[1]
        check(d28.videos == 3 && d28.sessions == 1 && d28.results == 1 && d28.stamps == 3 && d28.videoBytes == Int64(3 * (1 << 20) + 17 + 70_000),
              "a day's count: its videos (and their size on the device), sessions, results and stamps — a plan's session stamped twice counts once")
        check(available[0].videos == 1 && available[0].results == 2 && available[4].stamps == 1 && available[4].videos == 0, "a day with only a result, or only a stamp, is a day too")

        check(ExchangeBuilder.recentDays(available, count: 2, today: at(29, 20), calendar: cal) == ["2026-11-29", "2026-11-28"] &&
              ExchangeBuilder.recentDays(available, count: 7, today: at(29, 20), calendar: cal).count == 5 &&
              ExchangeBuilder.recentDays(available, count: 1, today: at(30, 9), calendar: cal).isEmpty && ExchangeBuilder.recentDays(available, count: 0, today: at(29, 9), calendar: cal).isEmpty,
              "“the last days” are calendar days up to today, and only days that hold something")
        let everythingOf28 = ExchangeBuilder.estimate(source, ExchangeOptions(days: ["2026-11-28"]), calendar: cal, fileBytes: size)
        let onlyTraining = ExchangeBuilder.estimate(source, ExchangeOptions(days: ["2026-11-28"], analysis: false, results: false), calendar: cal, fileBytes: size)
        let bigVideo: Int64 = 3 * (1 << 20) + 17                         // m1's file; m2's is 70 000 bytes; the pose files 9 000 + their seed
        let poseOf28: Int64 = 9_005 + 9_006 + 9_007 + 9_010
        let allOf28: Int64 = bigVideo + 70_000 + poseOf28
        check(everythingOf28.videos == 3 && everythingOf28.files == 6 && everythingOf28.bytes == allOf28, "the size shown before exporting: the videos and the pose data of the day")
        check(onlyTraining.videos == 2 && onlyTraining.files == 1 && onlyTraining.bytes == bigVideo,
              "… and exactly the files that would be copied: without the results and the pose data, one video file (the other's is gone)")

        // The whole of two days.
        var options = ExchangeOptions(days: ["2026-11-29", "2026-11-28"])
        let before = try fm.contentsOfDirectory(atPath: data.path).sorted()
        let videoDigest = try ExchangeWriter.sha256(of: data.appendingPathComponent(m1.filename)).digest
        var steps: [ExchangeProgress] = []
        let exportID = UUID()
        let app = ExchangeManifest.App(name: "MoveYears", version: "1.0 (1)", platform: "iOS")
        let folder = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal,
                                              exportID: exportID, now: at(29, 13), progress: { steps.append($0) })
        check(try folder.lastPathComponent == "MoveYears 2026-11-28 to 2026-11-29" && fm.contentsOfDirectory(atPath: out.path) == [folder.lastPathComponent],
              "one folder, named after its days, and nothing unfinished beside it")
        let decoder = ExchangeFormat.decoder()
        let manifest = try decoder.decode(ExchangeManifest.self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        let diary = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: folder.appendingPathComponent("diary.json")))
        check(manifest.format == "moveyears.exchange/1" && manifest.exportID == exportID && manifest.createdAt == at(29, 13) && manifest.app == app,
              "the manifest says what the folder is, which export, when and by what")
        check(manifest.timeZone == "Asia/Shanghai" && manifest.calendar == "gregorian" && manifest.days == ["2026-11-28", "2026-11-29"],
              "… the days, oldest first, and the time zone they were cut in")
        func listed(_ dir: URL) -> [String] {
            let all = (fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL]) ?? []
            return all.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .map { String($0.path.dropFirst(dir.path.count + 1)) }.sorted()
        }
        let onDisk = listed(folder)
        check(onDisk == (manifest.files.map(\.path) + ["manifest.json"]).sorted(), "the manifest lists every other file of the folder, and nothing that is not there")
        var allMatch = true
        for f in manifest.files {
            let (digest, bytes) = try ExchangeWriter.sha256(of: folder.appendingPathComponent(f.path))
            if digest != f.sha256 || bytes != f.bytes || f.sha256.count != 64 { allMatch = false }
        }
        check(allMatch, "each with its size and SHA-256")
        let video1 = manifest.files.first { $0.path == "videos/\(seg1.uuidString).mov" }
        check(video1?.sha256 == videoDigest && video1?.role == .video && video1?.memoryID == seg1 && video1?.bytes == Int64(3 * (1 << 20) + 17),
              "a video arrives byte for byte, under its own ID")
        check(onDisk.contains("videos/\(m2.id.uuidString).mp4") && onDisk.contains("videos/\(m3.id.uuidString).mov"), "… whatever its file was called on the iPhone")
        check(!onDisk.contains { $0.contains("partial") } && onDisk.filter { $0.hasPrefix("analysis/") }.count == 4,
              "the pose data that is finished goes with it; a stopped pass's checkpoint does not")
        check(!onDisk.contains { $0.contains(m3.id.uuidString) && $0.hasPrefix("analysis/") }, "pose data the album does not know of is not sent")
        check(manifest.contents == ExchangeManifest.Contents(videos: true, analysis: true, results: true, person: true), "what was asked for is recorded")
        check(manifest.counts == ExchangeManifest.Counts(days: 2, sessions: 1, videos: 4, videoFiles: 3, results: 3, stamps: 3),
              "the counts: four videos listed, three files (one video's file was gone)")
        check(steps.first?.doneBytes == 0 && steps.last?.doneFiles == steps.last?.totalFiles && steps.last?.fraction == 1 &&
              zip(steps, steps.dropFirst()).allSatisfy { $0.doneBytes <= $1.doneBytes }, "progress goes from nothing to everything and never back")

        check(diary.format == "moveyears.exchange.diary/1" && diary.days.map(\.date) == ["2026-11-28", "2026-11-29"], "the diary has the chosen days, oldest first")
        let day28 = diary.days[0], day29 = diary.days[1]
        check(day28.stamps == ["neck_turn", "shoulder_roll"] && day28.planMarks == [.init(planID: "plan-own-1", session: 1)],
              "a day's stamps: the exercises marked as done and the plan's session, each once; what is not a stamp is left out")
        check(day28.sessions == [s1] && day28.videos.map(\.id) == [seg1, m2.id, seg5] && day28.checks == [c1] && day28.abilities.isEmpty,
              "its recorded session as stored, its videos in the order they were recorded, its test")
        check(day29.videos.map(\.id) == [m3.id] && day29.checks == [c2] && day29.abilities == [a1] && day29.sessions.isEmpty && day29.stamps.isEmpty,
              "a video recorded a minute after midnight is the next day's; the questionnaire and the ability entry are with their day")
        let v1 = day28.videos[0], v2 = day28.videos[1], v5 = day28.videos[2]
        check(v1.kind == .exercise && v1.exerciseID == "neck_turn" && v1.sessionID == sessionID && v1.planID == "plan-own-1" && v1.recordedAt == at(28, 9) && v1.durationSeconds == 42.5,
              "a recorded exercise's video says its exercise, session and plan")
        check(v1.file == "videos/\(seg1.uuidString).mov" && v1.analysis.state == .complete && v1.analysis.estimator == "instanthmr-medium" &&
              v1.analysis.files.sorted() == ["analysis/\(PoseFiles.hmr(seg1))", "analysis/\(PoseFiles.processed(seg1))", "analysis/\(PoseFiles.raw(seg1))"],
              "… its file, and its pose data by name")
        check(v2.kind == .check && v2.checkID == c1.id && v2.analysis.state == .partial && v2.analysis.files == ["analysis/\(PoseFiles.processed(m2.id))"],
              "a test's video says its test; an analysis that stopped after the first pass says so")
        check(v5.file == nil && v5.analysis.state == .none && v5.analysis.files.isEmpty, "a video whose file is gone is listed without one")
        check(v1.memory == m1 && day29.videos[0].kind == .other && day29.videos[0].analysis.state == .none, "the album's entry travels whole")
        check(diary.names.exercises.keys.sorted() == ["neck_turn", "shoulder_roll"] && diary.names.exercises["neck_turn"]?["zh-Hans"] == "转头" &&
              diary.names.plans == ["plan-own-1": "My mornings"], "names only for what the days use: the exercises in every language there is, the plan as it was recorded")
        let personBack = try decoder.decode(Person.self, from: Data(contentsOf: folder.appendingPathComponent("person.json")))
        check(personBack == person, "the profile, since it was asked for")
        let everything = try listed(folder).filter { $0.hasSuffix(".json") || $0.hasSuffix(".txt") }
            .map { try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }.joined()
        check(![m4.id.uuidString, otherSession.uuidString, "trunk_twist", "Never used", "sample-seated"].contains { everything.contains($0) },
              "nothing of a day that was not chosen leaves: not its video, its session, nor a name only it uses")
        check(!onDisk.contains { $0.contains(m4.id.uuidString) }, "… nor its file")
        check(try fm.contentsOfDirectory(atPath: data.path).sorted() == before &&
              ExchangeWriter.sha256(of: data.appendingPathComponent(m1.filename)).digest == videoDigest, "the app's own files are only read")
        check(everything.contains("personal") && everything.contains("EXCHANGE_FORMAT.md"), "the README says what the folder is and that it is personal")

        // The same again: a second folder, not the first overwritten.
        let second = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal)
        let manifest2 = try decoder.decode(ExchangeManifest.self, from: Data(contentsOf: second.appendingPathComponent("manifest.json")))
        check(second.lastPathComponent == "MoveYears 2026-11-28 to 2026-11-29 2" && manifest2.exportID != exportID && fm.fileExists(atPath: folder.path),
              "exported again: a second folder with its own ID")
        let diaryBytes = try Data(contentsOf: folder.appendingPathComponent("diary.json")), diaryBytes2 = try Data(contentsOf: second.appendingPathComponent("diary.json"))
        check(diaryBytes == diaryBytes2, "the same days give the same diary, byte for byte")

        // Less than everything.
        options.results = false
        var f = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal)
        var d = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: f.appendingPathComponent("diary.json")))
        check(d.days.allSatisfy { $0.checks.isEmpty && $0.abilities.isEmpty } && !d.days.flatMap(\.videos).contains { $0.kind == .check } &&
              !listed(f).contains { $0.contains(m2.id.uuidString) }, "without the results: no test, no ability entry, and not the tests' videos or pose data")
        options.results = true; options.videos = false
        f = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal)
        d = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: f.appendingPathComponent("diary.json")))
        var m = try decoder.decode(ExchangeManifest.self, from: Data(contentsOf: f.appendingPathComponent("manifest.json")))
        check(d.days.flatMap(\.videos).count == 4 && d.days.flatMap(\.videos).allSatisfy { $0.file == nil } && !listed(f).contains { $0.hasPrefix("videos/") } &&
              m.counts.videos == 4 && m.counts.videoFiles == 0 && listed(f).contains { $0.hasPrefix("analysis/") },
              "without the videos: each is still listed, with no file; the pose data goes if asked for")
        options.videos = true; options.analysis = false; options.person = false
        f = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal)
        d = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: f.appendingPathComponent("diary.json")))
        m = try decoder.decode(ExchangeManifest.self, from: Data(contentsOf: f.appendingPathComponent("manifest.json")))
        check(!listed(f).contains { $0.hasPrefix("analysis/") } && d.days.flatMap(\.videos).allSatisfy { $0.analysis.files.isEmpty } && d.days[0].videos[0].analysis.state == .complete,
              "without the pose data: none is copied, and the diary still says where each analysis stands")
        check(!listed(f).contains("person.json") && !m.contents.person && !m.files.contains { $0.role == .person }, "without the profile: no profile")
        options = ExchangeOptions(days: ["2026-11-25"])
        f = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal)
        d = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: f.appendingPathComponent("diary.json")))
        check(f.lastPathComponent == "MoveYears 2026-11-25" && d.days.count == 1 && d.days[0].planMarks == [.init(planID: "sample-seated", session: 0)] &&
              d.names.plans == ["sample-seated": "Seated: neck and shoulders"] && d.days[0].videos.isEmpty,
              "a day with only a plan's stamp: one day, the plan's name from the library")

        // What can go wrong.
        let left = try fm.contentsOfDirectory(atPath: out.path).count
        var refused = false
        do { _ = try ExchangeWriter.write(source: source, options: ExchangeOptions(), dataRoot: data, parent: out, app: app, calendar: cal) }
        catch ExchangeError.nothingChosen { refused = true }
        check(try refused && fm.contentsOfDirectory(atPath: out.path).count == left, "no day chosen: nothing is written")
        options = ExchangeOptions(days: ["2026-11-29", "2026-11-28"])
        var asked = 0, cancelled = false
        do { _ = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal, isCancelled: { asked += 1; return asked > 3 }) }
        catch ExchangeError.cancelled { cancelled = true }
        check(try cancelled && fm.contentsOfDirectory(atPath: out.path).count == left && !fm.contentsOfDirectory(atPath: out.path).contains { $0.hasSuffix(".partial") },
              "stopped half-way: nothing is left behind, finished or not")
        // A stop is asked about before a file is copied (a video may be gigabytes), not only while it is read back.
        var copiedWhenAsked = -1
        do {
            _ = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal, isCancelled: {
                if copiedWhenAsked < 0 {
                    let work = ((try? fm.contentsOfDirectory(atPath: out.path)) ?? []).first { $0.hasSuffix(".partial") }
                    let inside = work.flatMap { try? fm.subpathsOfDirectory(atPath: out.appendingPathComponent($0).path) } ?? []
                    copiedWhenAsked = inside.filter { $0.hasPrefix(ExchangeFormat.videosFolder + "/") || $0.hasPrefix(ExchangeFormat.analysisFolder + "/") }.count
                }
                return true
            })
        } catch ExchangeError.cancelled {}
        check(try copiedWhenAsked == 0 && fm.contentsOfDirectory(atPath: out.path).count == left,
              "stopped before the first file: no video has been copied when the stop is asked about")
        try fm.removeItem(at: data.appendingPathComponent(m3.filename))
        try fm.createDirectory(at: data.appendingPathComponent(m3.filename), withIntermediateDirectories: true)     // there, and not a video
        var failed: String?
        do { _ = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: out, app: app, calendar: cal) }
        catch ExchangeError.copyFailed(let name, let reason) { failed = name; print("    (reason given: \(reason))") }
        check(try failed == m3.filename && fm.contentsOfDirectory(atPath: out.path).count == left, "a file that cannot be read: the export fails, names it, and leaves nothing")
        ExchangeWriter.clear(out)
        check(try fm.contentsOfDirectory(atPath: out.path).isEmpty && fm.fileExists(atPath: data.appendingPathComponent(m1.filename).path),
              "clearing removes the exports, never the app's files")

        // A folder for the Python reader, which knows none of this code.
        if let sample = ProcessInfo.processInfo.environment["MOVEWELL_EXCHANGE_SAMPLE"], !sample.isEmpty {
            try fm.removeItem(at: data.appendingPathComponent(m3.filename))
            try put(m3.filename, 50_000, seed: 3)
            let parent = URL(fileURLWithPath: sample, isDirectory: true)
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            ExchangeWriter.clear(parent)
            let made = try ExchangeWriter.write(source: source, options: options, dataRoot: data, parent: parent, app: app, calendar: cal, now: at(29, 13))
            print("  sample for the reader:", made.path)
        }
    }
}
