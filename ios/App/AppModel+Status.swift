import Foundation
import RoughlyThereCore
import UIKit

/// Routes, and the status left with the server for when the phone can't be reached.
extension AppModel {
    func updateWatchedRegions() {
        guard isLoaded else { return }
        location.watch(WatchedRegion.needed(for: settings))
        // Without "Always" nothing notices an arrival, and the owner has said no to being followed.
        if state.departure != nil, location.status != .authorizedAlways {
            state.departure = nil
            save()
            Task { await syncDeposit() }
        }
    }

    func handle(_ event: LocationService.Event) {
        load()
        switch event {
        case .left(let place):
            state.departure = Departure(place: place, leftAt: Date())
        case .arrived:
            state.departure = nil
        case .passed(let station):
            state.departure?.lastStation = station
            state.departure?.lastStationAt = Date()
        }
        save()
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await syncDeposit()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// Makes what the server holds match the current settings. Runs again on every wake-up, so a failure while
    /// offline is repaired later. One at a time, so that an older status never arrives after a newer choice.
    func syncDeposit() async {
        let previous = syncing
        let current = Task {
            await previous?.value
            await sendDeposit()
        }
        syncing = current
        await current.value
    }

    private func sendDeposit() async {
        guard state.ending == nil else {
            await finishEnding()
            return
        }
        guard isPaired else { return }
        let isTold = await canNotify()
        // After the wait, so that the newest choice counts.
        guard isPaired, let identity, let cipher else { return }
        let now = Date()
        let deposit = AnswerBuilder.deposit(settings: settings, departure: state.departure, canNotify: isTold, now: now)
        // Saved first, so that no number is used twice.
        let revision = state.willLeave(deposit, now: now)
        save()
        do {
            if let deposit {
                let sealed = try cipher.seal(deposit.answer, purpose: .status, author: identity.account.userId)
                try await api.setStatus(sealed, expiresAt: deposit.expiresAt, revision: revision)
            } else {
                try await api.clearStatus(revision: revision)
            }
            guard isPaired else { return }
            state.hasLeft(deposit, now: now)
            isServerBehind = false
            save()
        } catch {
            // Repaired at the next wake-up.
            isServerBehind = true
            // This phone has lost count. The pair has the server's number.
            if (error as? APIError)?.error == "old_status" { try? await loadPair() }
            Log.sync.error("Stored status not updated: \(error.localizedDescription, privacy: .public)")
        }
    }
}
