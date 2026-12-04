// SPDX-License-Identifier: MIT
import Foundation

/// Newer banners label their fields. Older ones expose ordered text or a single spoken description.
struct NotificationBannerText: Equatable {
    let app: String
    let title: String
    let body: String

    init?(summary: String?, fields: [(id: String?, text: String)]) {
        let summaryParts = Self.parts(summary ?? "", splits: 1)
        let app =
            fields.first { $0.id == "app" || $0.id == "appName" }.map { Self.clean($0.text) } ?? summaryParts.first
            ?? ""
        self.app = app
        let fields = fields.compactMap { field -> (id: String?, text: String)? in
            let text = Self.clean(field.text)
            return text.isEmpty ? nil : (field.id, text)
        }
        if fields.contains(where: { ["title", "subtitle", "body"].contains($0.id ?? "") }) {
            title = fields.first { $0.id == "title" }?.text ?? ""
            body = ["subtitle", "body"].compactMap { id in fields.first { $0.id == id }?.text }
                .joined(separator: "\n")
        } else {
            let lines = fields.map(\.text).filter { $0 != app }
            let detail = summaryParts.dropFirst().first ?? ""
            if let first = lines.first {
                title = first
                if lines.count == 1, detail.hasPrefix(first) {
                    body = Self.clean(String(detail.dropFirst(first.count).drop(while: Self.isSeparator)))
                } else {
                    body = lines.dropFirst().joined(separator: "\n")
                }
            } else {
                let rest = Self.parts(detail, splits: 1)
                title = rest.first ?? ""
                body = rest.dropFirst().first ?? ""
            }
        }
        if app.isEmpty && title.isEmpty && body.isEmpty { return nil }
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isSeparator(_ character: Character) -> Bool {
        character == "," || character == "，" || character.isNewline
    }

    private static func parts(_ text: String, splits: Int) -> [String] {
        text.split(maxSplits: splits, whereSeparator: isSeparator).map { clean(String($0)) }
    }
}
