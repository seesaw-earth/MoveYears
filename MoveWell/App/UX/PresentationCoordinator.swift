// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The root's one modal at a time (UX roadmap 2.2). RootView used to hold a boolean per sheet (profile, recording,
// settings, processing, import tips) and opened the processing sheet 700 ms after Photos closed, a guess at how long
// the picker takes to go. Now:
//   - one active modal, or none; a request while another modal (or Photos) is up is refused, not queued to pop up
//     later;
//   - one chained intent only, for the one intended chain: the import tips, then — once their sheet has really gone
//     (its onDismiss) — Photos;
//   - after Photos, the import starts and the processing pill shows it; the processing sheet opens only when the person
//     taps the pill. No timer anywhere.
//
//   idle ─request(.importTips)→ tips ─proceed→ (chained: photos) ─dismissed→ photos ─selected/cancelled→ idle (+ pill)
//   idle ─request(.processing)→ processing ─dismissed→ idle
//
// PresentationState is the pure part (Foundation only; Checks/linux/ux_main.swift); PresentationCoordinator publishes
// it for SwiftUI. The Photos picker keeps a binding of its own because its API needs one; the coordinator owns it.

import Foundation
import Combine

/// A sheet the root presents.
enum RootModal: String, Identifiable, Sendable {
    case profile, recording, settings, processing, importTips
    /// The recorded exercises' measures day by day, from the Exercise tab (Features/ExerciseReview).
    case exerciseTrends
    /// When to get help and the report for the doctor, asked for by voice (App/UX/VoiceCommand.swift). From the Checks
    /// home they are that screen's own sheets, as before; the root presents them so that a voice command works from
    /// any tab — and, for when to get help, without a profile.
    case help, report
    var id: String { rawValue }
}

struct PresentationState: Equatable, Sendable {
    enum Chain: Equatable, Sendable { case photosAfterTips }

    private(set) var modal: RootModal?
    private(set) var photos = false
    private(set) var chained: Chain?
    /// The sheet on its way out: its binding was cleared, its onDismiss has not come yet. Only the chain waits for it.
    private(set) var leaving: RootModal?

    /// Nothing is up.
    var idle: Bool { modal == nil && !photos }

    /// Presents a sheet if nothing else is up. Refused (false) otherwise: a second tap, or a tap while something else
    /// is presented, is dropped rather than opened later.
    @discardableResult
    mutating func request(_ m: RootModal) -> Bool {
        guard idle else { return false }
        modal = m
        return true
    }

    /// Opens Photos (directly, when the import tips were already seen).
    @discardableResult
    mutating func requestPhotos() -> Bool {
        guard idle else { return false }
        photos = true
        return true
    }

    /// The tips' "Choose videos": Photos opens once the tips sheet has finished closing (sheetDismissed).
    mutating func chainPhotosAfterTips() {
        guard modal == .importTips else { return }
        chained = .photosAfterTips
    }

    /// The sheet's binding: set by a request, cleared by a swipe down or by the sheet closing itself.
    mutating func setModal(_ m: RootModal?) {
        if let m {
            request(m)
        } else if let was = modal {
            leaving = was
            modal = nil
        }
    }

    /// A sheet's own Cancel or Done: the same as the sheet closing itself.
    mutating func close() { setModal(nil) }

    /// The sheet's onDismiss: it has really gone. Runs the chained intent if it belongs to that sheet and nothing else
    /// has been opened meanwhile.
    mutating func sheetDismissed() {
        guard let was = leaving else { return }
        leaving = nil
        if was == .importTips, chained == .photosAfterTips, idle { photos = true }
        chained = nil
    }

    /// Photos closed (with a selection or cancelled).
    mutating func photosClosed() { photos = false }
}

@MainActor final class PresentationCoordinator: ObservableObject {
    @Published private(set) var state = PresentationState()

    var modal: RootModal? { state.modal }

    @discardableResult func present(_ m: RootModal) -> Bool {
        let ok = state.request(m)
        if ok { Perf.event("UX action accepted") }
        return ok
    }

    @discardableResult func presentPhotos() -> Bool { state.requestPhotos() }
    func chainPhotosAfterTips() { state.chainPhotosAfterTips() }
    func sheetDismissed() { state.sheetDismissed() }
    func close() { state.close() }

    /// For `.sheet(item:)`'s binding.
    func setModal(_ m: RootModal?) { state.setModal(m) }

    /// For `.photosPicker(isPresented:)`'s binding: it only ever closes itself.
    func setPhotos(_ open: Bool) { if !open { state.photosClosed() } }
}
