// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What the setup check says (Foundation only; checked on Linux by Checks/linux/setup_checks.swift): the phone (upright
// or on its side, level — from DeviceTilt), the light (too dark, light behind the person) and where the person is
// (head and feet in the picture, how far away, off to one side), for what a station or an exercise needs. SetupCheck.swift
// holds it steady and feeds it the motion sensors and the camera's light. Directions are from the person's point of
// view, who faces the phone.

import Foundation

/// How the phone is standing, from the motion sensors (DeviceTilt).
struct DeviceTiltReading: Sendable {
    /// Degrees the picture is turned from the nearest upright way (portrait or landscape).
    var roll: Double
    /// Degrees the phone leans back (+) or forward (−); 90 = lying flat.
    var lean: Double
    /// The phone is on its side (landscape).
    var sideways: Bool
}

/// The picture's light for the setup check (LiveLight): its mean brightness, the share of almost-white samples, and
/// the brightness inside and outside the person's box (nil when nobody is seen).
struct SetupLight: Sendable, Equatable {
    var mean: Float
    var blownOut: Float
    var inside: Float?
    var outside: Float?
}

/// What a station needs in the picture.
enum SetupNeed: Sendable {
    /// Seated and standing tests in front of the phone: the whole body, phone upright.
    case wholeBody
    /// Seated exercises of the neck, shoulders and arms (ExerciseFraming.upperBody): the head, the shoulders and room
    /// for the hands, at a table if the person likes; the phone may lean, the legs and feet may be hidden.
    case upperBody
    /// The hand movements: head, shoulders and both hands big enough, about a metre away.
    case hands
    /// The walks: phone on its side, the whole body.
    case walking
}

struct SetupIssue: Identifiable, Equatable {
    enum Kind: Int, CaseIterable, Hashable {
        case noPerson, phoneFlat, turnPhone, dark, backlight, tooClose, feetCut, headCut, tooFar, offCenter, tilted, leaning
    }
    let kind: Kind
    let title: String
    let advice: String
    let icon: String
    /// 2: the test cannot run until fixed; 1: worth fixing.
    let severity: Int
    var id: Int { kind.rawValue }
}

struct SetupReport: Equatable {
    var issues: [SetupIssue] = []
    var personFound = false
    var distance: Double?
    var idealDistance: Double?
    var top: SetupIssue? { issues.first }
    var isGood: Bool { personFound && !issues.contains { $0.severity >= 2 } }
}

enum SetupAdvisor {
    struct Inputs {
        /// The pose's keypoints in the upright picture (LivePose.frame: x scaled by the aspect, y in picture heights,
        /// NaN where unseen); nil when nobody is followed.
        var points: [Vec2]?
        var aspect: Double
        var light: SetupLight?
        var fieldOfView: Double?
        var tilt: DeviceTiltReading?
        var need: SetupNeed
        var heightM: Double
        /// The side that films: which side of the phone faces the person.
        var facing: CameraFacing = .back
    }

    static func evaluate(_ i: Inputs) -> SetupReport {
        var report = SetupReport()
        var issues: [SetupIssue] = []
        func add(_ k: SetupIssue.Kind, _ title: String, _ advice: String, _ icon: String, _ sev: Int) {
            issues.append(SetupIssue(kind: k, title: title, advice: advice, icon: icon, severity: sev))
        }

        if let tilt = i.tilt {
            if abs(tilt.lean) > 60 {
                add(.phoneFlat, tr("The phone is lying down"),
                    i.facing == .front ? tr("Stand the phone up on its stand, with the screen facing you.")
                                       : tr("Stand the phone up on its stand, with the back camera facing you."), "iphone.gen3", 2)
            } else {
                if i.need == .walking && !tilt.sideways {
                    add(.turnPhone, tr("Turn the phone on its side"), tr("For the walks the phone lies on its side, so the whole path fits in the picture."), "rotate.right", 2)
                } else if i.need != .walking && tilt.sideways {
                    add(.turnPhone, tr("Stand the phone upright"), tr("For these tests the phone stands upright on its stand."), "iphone.gen3", 2)
                }
                // Upper-body exercises: the phone often leans on a table and no floor is in view; a tilt or a lean
                // changes nothing that matters, so nothing is said about it.
                if i.need != .upperBody {
                    if abs(tilt.roll) > 7 {
                        add(.tilted, tr("The phone is tilted"), tr("Straighten it so the floor looks level."), "rotate.right", 1)
                    }
                    if abs(tilt.lean) > 25 {
                        add(.leaning, tr("The phone leans too much"), tr("Stand it more upright, facing you."), "iphone.gen3", 1)
                    }
                }
            }
        }

        let frame = i.points
        var torso = frame.map(Live.torso) ?? .nan
        if i.need == .upperBody, !(torso.isFinite && torso > 0), let f = frame,
           let ls = Live.pt(f, LJ.lShoulder), let rs = Live.pt(f, LJ.rShoulder) {
            // At a table the hips are often hidden: the shoulders' width stands in for the torso (as the hand control's).
            torso = Live.dist(ls, rs) * 1.35
        }
        report.personFound = torso.isFinite && torso > 0
        if let frame, report.personFound {
            // In picture heights: the head's top above the nose, the soles below the ankles.
            let nose = Live.pt(frame, LJ.nose)
            let ankle = [Live.pt(frame, LJ.lAnkle), Live.pt(frame, LJ.rAnkle)].compactMap { $0?.y }.max()
            let headTop = nose.map { $0.y - 0.3 * torso }
            let feetBottom = ankle.map { $0 + 0.12 * torso }
            let headCut = headTop.map { $0 < 0 } ?? true
            let feetCut = feetBottom.map { $0 > 1 } ?? true
            if let fov = i.fieldOfView, torso > 0.02 {
                let vfov = i.aspect <= 1 ? fov : 2 * atan(tan(fov / 2 * .pi / 180) / i.aspect) * 180 / .pi
                let k = 2 * tan(vfov / 2 * .pi / 180)
                if k > 0 {
                    report.distance = i.heightM / (k * torso / 0.30)
                    report.idealDistance = i.heightM / (k * (i.need == .hands ? 1.1 : (i.need == .upperBody ? 1.0 : 0.72)))
                }
            }
            let now = report.distance.map(meters), ideal = report.idealDistance.map(meters)
            if i.need == .hands {
                let wrists = [Live.pt(frame, LJ.lWrist), Live.pt(frame, LJ.rWrist)].compactMap { $0 }
                if torso < 0.25 {
                    add(.tooFar, tr("Come closer"), now.flatMap { n in ideal.map { tr("You are about %1$@ m away. Move the chair to about %2$@ m from the phone.", n, $0) } }
                        ?? tr("Move the chair to about a metre from the phone, so the hands are big in the picture."), "hand.raised", 2)
                } else if headCut {
                    add(.headCut, tr("Head cut off"), tr("Raise the phone or tilt it up a little."), "arrow.up.circle", 1)
                } else if wrists.count < 2 {
                    add(.feetCut, tr("Hands not in view"), tr("Hold both hands up in front of your shoulders; they should show on the screen."), "hand.raised", 1)
                }
            } else if i.need == .upperBody {
                // Seated, at a table or not: the head, the shoulders and room for the hands. The hips, the legs and the
                // feet may be hidden; nothing is said about them.
                if torso > 0.62 || (headCut && torso > 0.45) {
                    add(.tooClose, tr("Too close"), now.flatMap { n in ideal.map { tr("You are about %1$@ m away. Move back to about %2$@ m.", n, $0) } }
                        ?? tr("Move back a little, so your head and raised hands fit."), "arrow.down.backward.and.arrow.up.forward", 1)
                } else if headCut {
                    add(.headCut, tr("Head cut off"), tr("Raise the phone or tilt it up a little."), "arrow.up.circle", 2)
                } else if torso < 0.18 {
                    add(.tooFar, tr("A bit far"), now.flatMap { n in ideal.map { tr("You are about %1$@ m away. Come closer, to about %2$@ m.", n, $0) } }
                        ?? tr("Come a little closer."), "arrow.up.backward.and.arrow.down.forward", 1)
                }
            } else {
                let muchTooClose = (report.distance ?? 9) < (report.idealDistance ?? 0) - 0.4
                if (headCut && feetCut) || (muchTooClose && (headCut || feetCut)) {
                    add(.tooClose, tr("Too close"), now.flatMap { n in ideal.map { tr("You are about %1$@ m away. Step back to about %2$@ m.", n, $0) } }
                        ?? tr("Step back until your head and feet both fit."), "arrow.down.backward.and.arrow.up.forward", 2)
                } else if feetCut {
                    add(.feetCut, tr("Feet not in view"), tr("Put the phone lower, about hip height, or tilt it down a little."), "shoeprints.fill", 2)
                } else if headCut {
                    add(.headCut, tr("Head cut off"), tr("Raise the phone or tilt it up a little."), "arrow.up.circle", 1)
                } else if let h = headTop, let f = feetBottom, f - h < 0.42 {
                    add(.tooFar, tr("A bit far"), now.flatMap { n in ideal.map { tr("You are about %1$@ m away. Come closer, to about %2$@ m.", n, $0) } }
                        ?? tr("Come a little closer."), "arrow.up.backward.and.arrow.down.forward", 1)
                }
            }
            // The picture is as the camera sees the person: on its left (small x) is their right side.
            if i.need != .walking {
                let centre = [LJ.lShoulder, LJ.rShoulder, LJ.lHip, LJ.rHip].compactMap { Live.pt(frame, $0)?.x }
                if !centre.isEmpty {
                    let cx = centre.reduce(0, +) / Double(centre.count) / i.aspect
                    if cx < 0.3 {
                        add(.offCenter, tr("Off to the side"), tr("Move a little to your left."), "arrow.left.and.right", 1)
                    } else if cx > 0.7 {
                        add(.offCenter, tr("Off to the side"), tr("Move a little to your right."), "arrow.left.and.right", 1)
                    }
                }
            }
        } else {
            let where_: String
            switch i.need {
            case .walking: where_ = tr("Stand at the start line so the phone can see you from head to toe.")
            case .upperBody: where_ = tr("Sit in front of the phone so it can see your head, shoulders and hands. A table in front of you is fine.")
            case .wholeBody, .hands: where_ = tr("Sit on the chair in front of the phone so it can see you.")
            }
            add(.noPerson, tr("Step into view"), where_, "person.crop.rectangle", 2)
        }

        if let light = i.light {
            if light.mean < 0.14 {
                add(.dark, tr("Too dark"), tr("Turn on a light or face a window: the camera needs light on you."), "moon.fill", 2)
            } else if report.personFound, let inside = light.inside, let outside = light.outside,
                      (outside > 0.5 && inside < outside * 0.62) || (light.blownOut > 0.15 && inside < 0.4) {
                add(.backlight, tr("Light behind you"), tr("Turn so the window or lamp is behind the phone and shines on you, not behind you."), "sun.max.fill", 2)
            }
        }
        report.issues = sorted(issues)
        return report
    }

    static func sorted(_ issues: [SetupIssue]) -> [SetupIssue] {
        issues.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : $0.kind.rawValue < $1.kind.rawValue }
    }

    static func meters(_ v: Double) -> String { L10n.number((v * 10).rounded() / 10, digits: 1) }
}
