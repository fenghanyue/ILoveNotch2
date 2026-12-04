// SPDX-License-Identifier: MIT
import AppKit
import NotchCore
import NotchTheme
import SwiftUI

@MainActor
@Observable
public final class NotificationsFeature: NotchFeature {
    public let id: FeatureID = .notifications
    public var phase: FeaturePhase = .stopped {
        didSet {
            if oldValue == .stopped || phase == .stopped { refreshAccess() }
        }
    }
    public private(set) var hasAccess = false
    @ObservationIgnored private let monitor = NotificationBannerMonitor()
    @ObservationIgnored private let preferences: NotchPreferences
    @ObservationIgnored private var sourceURLs: [String: URL] = [:]
    @ObservationIgnored public private(set) lazy var inbox = NotificationInbox(preferences: preferences) {
        [weak self] item in
        guard let url = item.appURL ?? self?.sourceURL(for: item.app) else { return false }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return true
        } catch {
            return false
        }
    }

    public init(preferences: NotchPreferences) {
        self.preferences = preferences
        monitor.receive = { [weak self] text, action in
            guard let self else { return false }
            let item = NotchNotification(
                app: text.app, appURL: sourceURL(for: text.app), title: text.title, body: text.body)
            return inbox.record(item, action: action)
        }
    }

    private func sourceURL(for name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        let workspace = NSWorkspace.shared
        if let url = workspace.runningApplications.first(where: {
            $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame
        })?.bundleURL {
            sourceURLs[name] = url
            return url
        }
        if let url = sourceURLs[name], FileManager.default.fileExists(atPath: url.path) { return url }
        // The sender can be closed. Match the installed bundle's display name as Finder shows it.
        let files = FileManager.default
        for root in files.urls(for: .applicationDirectory, in: [.systemDomainMask, .localDomainMask, .userDomainMask]) {
            let apps =
                (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))
                ?? []
            for url in apps where url.pathExtension == "app" {
                let displayName = (files.displayName(atPath: url.path) as NSString).deletingPathExtension
                let fileName = url.deletingPathExtension().lastPathComponent
                if [displayName, fileName].contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    sourceURLs[name] = url
                    return url
                }
            }
        }
        return nil
    }

    public func refreshAccess() {
        let trusted = VolumeKeyTap.isTrusted
        hasAccess = trusted
        let shouldMonitor = trusted && phase != .stopped
        Log.notifications.notice(
            "Notification access trusted=\(trusted, privacy: .public) monitoring=\(shouldMonitor, privacy: .public)"
        )
        if shouldMonitor { monitor.start() } else { monitor.stop() }
    }

    public func clear() {
        inbox.clear()
        sourceURLs.removeAll()
    }

    fileprivate func openAccessibility() {
        VolumeKeyTap.requestTrust()
        NSWorkspace.shared.open(.privacySettings("Privacy_Accessibility"))
    }

    public var settingsView: some View {
        NotificationSettings(feature: self, preferences: preferences)
    }

    @ViewBuilder public var view: some View {
        let inbox = self.inbox
        if !hasAccess {
            FeatureUnavailableView(
                symbol: "bell", title: "Allow notification mirroring",
                message: "Give ILoveNotch Accessibility access to show incoming macOS banners here.",
                action: ("Open Accessibility Settings", { self.openAccessibility() }))
        } else if inbox.items.isEmpty {
            FeatureUnavailableView(
                symbol: "bell", title: "No recent notifications",
                message: "New macOS banners will appear here as they arrive.")
        } else {
            VStack(alignment: .trailing, spacing: 4) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(inbox.items) { item in
                            Button {
                                Task { await inbox.open(item) }
                            } label: {
                                NotificationLabel(item)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if inbox.lastOpenFailure == item.id {
                                Text("Couldn’t open the source app.").themeFont(.body, .caption)
                            }
                            if item.id != inbox.items.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 6)
                }
                Button("Clear History") { self.clear() }
                    .buttonStyle(.plain).themeFont(.body, .caption)
                    .padding(.trailing, 10)
            }
        }
    }
}

private struct NotificationSettings: View {
    let feature: NotificationsFeature
    @Bindable var preferences: NotchPreferences
    @State private var limit = ""
    @State private var width = ""

    var body: some View {
        LabeledContent("Accessibility") {
            if feature.hasAccess { Text("Allowed") } else { Button("Allow Access…") { feature.openAccessibility() } }
        }
        Toggle("Remove a notification after opening it", isOn: $preferences.removeOpenedNotifications)
        LabeledContent("History limit") {
            TextField("50", text: $limit).frame(width: 70).onSubmit { applyLimit() }
            Button("Apply") { applyLimit() }.disabled(!canApplyLimit)
        }
        if let value = Int(limit), value > 0, feature.inbox.items.count > value {
            Text("Applying this limit will remove the oldest \(feature.inbox.items.count - value) notifications.")
                .font(.caption).foregroundStyle(.secondary)
        }
        LabeledContent("Banner width (pt)") {
            TextField("Automatic", text: $width).frame(width: 90).onSubmit { applyWidth() }
            Button("Apply") { applyWidth() }.disabled(!canApplyWidth)
        }
        Text("Notifications and track changes share this width. Leave it blank to follow the player.")
            .font(.caption).foregroundStyle(.secondary)
        Text("History stays in memory until you quit or turn off Notifications.")
            .font(.caption).foregroundStyle(.secondary)
            .onChange(of: preferences.notificationHistoryLimit, initial: true) { _, value in limit = String(value) }
            .onChange(of: preferences.bannerWidth, initial: true) { _, value in width = value.map { String($0) } ?? "" }
    }

    private var canApplyLimit: Bool {
        guard let value = Int(limit) else { return false }
        return value > 0 && value != preferences.notificationHistoryLimit
    }

    private var canApplyWidth: Bool {
        if width.isEmpty { return preferences.bannerWidth != nil }
        guard let value = Int(width) else { return false }
        return value > 0 && value != preferences.bannerWidth
    }

    private func applyLimit() {
        if canApplyLimit, let value = Int(limit) { feature.inbox.applyHistoryLimit(value) }
    }

    private func applyWidth() {
        if canApplyWidth { preferences.setBannerWidth(Int(width)) }
    }
}
