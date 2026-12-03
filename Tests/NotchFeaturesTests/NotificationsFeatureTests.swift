// SPDX-License-Identifier: MIT
import Foundation
import NotchCore
import Testing

@testable import NotchFeatures

@MainActor
struct NotificationsFeatureTests {
    private let preferences = NotchPreferences(
        defaults: UserDefaults(suiteName: "NotificationsFeatureTests.\(UUID())")!)
    private let url = URL(fileURLWithPath: "/Applications/Messages.app")

    @Test func newestMessagesSurviveOverflowAndChangingTheLimit() {
        let inbox = NotificationInbox(preferences: preferences) { _ in false }
        for i in 0...50 {
            #expect(!inbox.record(NotchNotification(app: "Mail", title: "Message \(i)", body: "")))
        }
        #expect(inbox.items.count == 50)
        #expect(inbox.items.first?.title == "Message 50" && inbox.items.last?.title == "Message 1")
        inbox.applyHistoryLimit(999)
        for i in 51...1000 { inbox.record(NotchNotification(app: "Mail", title: "Message \(i)", body: "")) }
        #expect(inbox.items.count == 999 && inbox.items.last?.title == "Message 2")
        var withdrawn: Set<UUID> = []
        inbox.withdraw = { withdrawn.formUnion($0) }
        let newest = inbox.items[0]
        inbox.applyHistoryLimit(1)
        #expect(inbox.items == [newest] && withdrawn.count == 998)
        inbox.clear()
        #expect(inbox.items.isEmpty && withdrawn.contains(newest.id))
    }

    @Test func originalActionWinsAndDefaultRetentionKeepsTheMessage() async {
        let item = NotchNotification(app: "Messages", appURL: url, title: "Alex", body: "Hi")
        var fallbackCalls = 0
        var originalCalls = 0
        let inbox = NotificationInbox(preferences: preferences) { _ in
            fallbackCalls += 1
            return true
        }
        inbox.record(item) {
            originalCalls += 1
            return true
        }
        let opened = await inbox.open(item)
        #expect(opened && inbox.items == [item] && originalCalls == 1 && fallbackCalls == 0)
        #expect(item.stripText == "Alex · Hi")
    }

    @Test func fallbackOnlyRemovesTheOpenedMessageAfterItSucceeds() async {
        var canOpen = false
        var urls: [URL?] = []
        let inbox = NotificationInbox(preferences: preferences) { item in
            urls.append(item.appURL)
            return canOpen
        }
        preferences.removeOpenedNotifications = true
        let one = NotchNotification(app: "Messages", appURL: url, title: "Messages", body: "Hello")
        let two = NotchNotification(app: "Messages", appURL: url, title: "Messages", body: "Hello")
        inbox.record(one) { false }
        inbox.record(two)
        let failed = await inbox.open(one)
        #expect(!failed && inbox.items == [two, one] && inbox.lastOpenFailure == one.id)
        canOpen = true
        let opened = await inbox.open(one)
        #expect(opened && inbox.items == [two] && urls == [url, url])
        #expect(one.stripText == "Hello" && one.heading.isEmpty)
    }
}
