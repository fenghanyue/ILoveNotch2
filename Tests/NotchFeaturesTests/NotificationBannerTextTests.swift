// SPDX-License-Identifier: MIT
import Testing

@testable import NotchFeatures

struct NotificationBannerTextTests {
    @Test func labeledBannerUsesOnlyItsPreviewFields() throws {
        let shown = try #require(
            NotificationBannerText(
                summary: "微信，工作群，摘要", fields: [("title", "工作群"), ("subtitle", "小王"), ("body", "三点开会，带上笔记。")]))
        #expect(shown.app == "微信" && shown.title == "工作群" && shown.body == "小王\n三点开会，带上笔记。")
        let hidden = try #require(
            NotificationBannerText(summary: "Mail, Notification", fields: [("title", "Notification")]))
        #expect(hidden.body.isEmpty)
        #expect(NotificationBannerText(summary: nil, fields: []) == nil)
    }

    @Test func longPreviewAndReportedAppSurviveParsing() throws {
        let body = String(repeating: "通知", count: 4097)
        let text = try #require(
            NotificationBannerText(summary: nil, fields: [("appName", "微信"), ("title", "小陈"), ("body", body)]))
        #expect(text.app == "微信" && text.title == "小陈" && text.body == body)
    }

    @Test func olderBannersPreservePunctuationAndMultilineBodies() throws {
        let spoken = "Messages, Alex, One, two, three\nNext line"
        for fields: [(String?, String)] in [[], [(nil, "Alex")], [(nil, "Alex"), (nil, "One, two, three\nNext line")]] {
            let text = try #require(NotificationBannerText(summary: spoken, fields: fields))
            #expect(text.app == "Messages" && text.title == "Alex" && text.body == "One, two, three\nNext line")
        }
    }
}
