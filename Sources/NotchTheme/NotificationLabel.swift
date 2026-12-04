// SPDX-License-Identifier: MIT
import AppKit
import NotchCore
import SwiftUI

public struct NotificationLabel: View {
    private let item: NotchNotification
    private let compact: Bool
    public nonisolated static let compactIconSize: CGFloat = 16
    public nonisolated static let compactSpacing: CGFloat = 6
    public nonisolated static let stripFontSize: CGFloat = 12
    public nonisolated static let compactLineLimit = 5

    public init(_ item: NotchNotification, compact: Bool = false) {
        self.item = item
        self.compact = compact
    }

    public var body: some View {
        HStack(alignment: .top, spacing: compact ? Self.compactSpacing : 8) {
            Group {
                if let url = item.appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
                } else {
                    ThemeSymbol("bell").themeFont(.body, size: Self.compactIconSize)
                }
            }
            .frame(width: compact ? Self.compactIconSize : 26, height: compact ? Self.compactIconSize : 26)
            .accessibilityLabel(Text(verbatim: item.app))

            if compact {
                Text(verbatim: item.stripText)
                    .themeFont(.body, size: Self.stripFontSize, weight: .medium)
                    .monospacedDigit()
                    .lineLimit(Self.compactLineLimit)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: item.heading.isEmpty ? item.stripText : item.heading)
                            .themeFont(.body, size: 12, weight: .medium)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(item.receivedAt, style: .time)
                            .themeFont(.body, .caption2)
                            .foregroundStyle(.themeInk.opacity(0.6))
                            .fixedSize()
                    }
                    if !item.heading.isEmpty && !item.body.isEmpty {
                        Text(verbatim: item.body)
                            .themeFont(.body, size: 12)
                            .foregroundStyle(.themeInk.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.themeInk)
        .accessibilityElement(children: .combine)
    }
}
