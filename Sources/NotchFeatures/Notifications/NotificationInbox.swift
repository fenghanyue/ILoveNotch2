// SPDX-License-Identifier: MIT
import Foundation
import NotchCore
import Observation

/// Session-only history and its per-occurrence opening actions.
@MainActor
@Observable
public final class NotificationInbox {
    private(set) var items: [NotchNotification] = []
    public private(set) var lastOpenFailure: UUID?
    @ObservationIgnored public var present: ((NotchNotification) -> Bool)?
    @ObservationIgnored public var withdraw: ((Set<UUID>) -> Void)?
    @ObservationIgnored private let preferences: NotchPreferences
    @ObservationIgnored private let openSource: @MainActor (NotchNotification) async -> Bool
    @ObservationIgnored private var originalActions: [UUID: @MainActor () -> Bool] = [:]
    @ObservationIgnored private var opening: Set<UUID> = []

    init(preferences: NotchPreferences, openSource: @escaping @MainActor (NotchNotification) async -> Bool) {
        self.preferences = preferences
        self.openSource = openSource
    }

    @discardableResult
    func record(_ item: NotchNotification, action: (@MainActor () -> Bool)? = nil) -> Bool {
        items.insert(item, at: 0)
        originalActions[item.id] = action
        trimHistory()
        Log.notifications.notice("Inbox recorded count=\(self.items.count, privacy: .public)")
        let surfaceAccepted = present?(item) ?? false
        Log.notifications.notice("Inbox surface accepted=\(surfaceAccepted, privacy: .public)")
        return surfaceAccepted
    }

    func applyHistoryLimit(_ limit: Int) {
        preferences.setNotificationHistoryLimit(limit)
        trimHistory()
    }

    private func trimHistory() {
        let limit = preferences.notificationHistoryLimit
        guard items.count > limit else { return }
        let removed = Set(items[limit...].map(\.id))
        items.removeLast(items.count - limit)
        forget(removed)
    }

    private func forget(_ ids: Set<UUID>) {
        for id in ids { originalActions.removeValue(forKey: id) }
        if let lastOpenFailure, ids.contains(lastOpenFailure) { self.lastOpenFailure = nil }
        withdraw?(ids)
    }

    public func clear() {
        guard !items.isEmpty else { return }
        let ids = Set(items.map(\.id))
        items.removeAll()
        forget(ids)
    }

    @discardableResult
    public func open(_ item: NotchNotification) async -> Bool {
        guard items.contains(where: { $0.id == item.id }), opening.insert(item.id).inserted else { return false }
        defer { opening.remove(item.id) }
        var success = originalActions[item.id]?() == true
        if !success { success = await openSource(item) }
        guard items.contains(where: { $0.id == item.id }) else { return success }
        if success {
            if preferences.removeOpenedNotifications {
                items.removeAll { $0.id == item.id }
                forget([item.id])
            } else {
                withdraw?([item.id])
            }
            if lastOpenFailure == item.id { lastOpenFailure = nil }
        } else {
            lastOpenFailure = item.id
        }
        return success
    }
}
