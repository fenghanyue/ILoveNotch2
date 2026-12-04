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

    @Test func bannerMonitorKeepsItsProcessUntilExitAndRetriesDiscovery() async throws {
        @MainActor final class Lookup {
            var candidate: Int32?
            var attempts: [Int32?] = []
        }

        func startSleeper() throws -> Process {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["30"]
            try process.run()
            return process
        }

        let first = try startSleeper()
        defer { if first.isRunning { first.terminate() } }
        let replacement = try startSleeper()
        defer { if replacement.isRunning { replacement.terminate() } }
        let firstPID = first.processIdentifier
        let replacementPID = replacement.processIdentifier
        let lookup = Lookup()
        lookup.candidate = firstPID
        let monitor = NotificationBannerMonitor {
            lookup.attempts.append(lookup.candidate)
            return lookup.candidate
        }
        defer { monitor.stop() }

        monitor.start()
        lookup.candidate = nil
        try await Task.sleep(for: .milliseconds(650))
        #expect(lookup.attempts == [firstPID])

        first.terminate()
        #expect(await eventually(within: .seconds(5)) { lookup.attempts.count >= 2 })
        #expect(lookup.attempts.dropFirst().contains(nil))

        lookup.candidate = replacementPID
        #expect(await eventually(within: .seconds(5)) { lookup.attempts.contains(replacementPID) })

        let countBeforeExit = lookup.attempts.count
        lookup.candidate = nil
        replacement.terminate()
        #expect(await eventually(within: .seconds(5)) { lookup.attempts.count > countBeforeExit })
        monitor.stop()
        let countAfterStop = lookup.attempts.count
        try await Task.sleep(for: .milliseconds(650))
        #expect(lookup.attempts.count == countAfterStop)
    }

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
        var urls: [URL?] = []
        let inbox = NotificationInbox(preferences: preferences) { item in
            urls.append(item.appURL)
            return urls.count == 2
        }
        preferences.removeOpenedNotifications = true
        let one = NotchNotification(app: "Messages", appURL: url, title: "Messages", body: "Hello")
        let two = NotchNotification(app: "Messages", appURL: url, title: "Messages", body: "Hello")
        inbox.record(one) { false }
        inbox.record(two)
        let failed = await inbox.open(one)
        #expect(!failed && inbox.items == [two, one] && inbox.lastOpenFailure == one.id)
        let opened = await inbox.open(one)
        #expect(opened && inbox.items == [two] && urls == [url, url])
        #expect(one.stripText == "Hello" && one.heading.isEmpty)
    }
}
