// SPDX-License-Identifier: MIT
import Foundation

/// The visible contents of a macOS banner, kept for the current session.
public struct NotchNotification: Identifiable, Hashable, Sendable {
    public static let defaultHistoryLimit = 50
    public let id: UUID
    public let receivedAt: Date
    public let app: String
    public let appURL: URL?
    public let title: String
    public let body: String

    public init(app: String, appURL: URL? = nil, title: String, body: String, receivedAt: Date = .now) {
        id = UUID()
        self.receivedAt = receivedAt
        self.app = app
        self.appURL = appURL
        self.title = title
        self.body = body
    }

    public var heading: String {
        let sender = title.caseInsensitiveCompare(app) == .orderedSame ? "" : title
        return (appURL == nil ? [app, sender] : [sender]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public var stripText: String {
        let text = [heading, body].filter { !$0.isEmpty }.joined(separator: " · ")
        return text.isEmpty ? "New notification" : text
    }
}
