// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices

/// Observes only Notification Center's on-screen banners. The window may outlive its banner.
@MainActor
final class NotificationBannerMonitor {
    var receive: ((NotificationBannerText, @escaping @MainActor () -> Bool) -> Bool)?

    private struct VisibleBanner {
        let occurrence: UUID
        let text: NotificationBannerText
        let covered: Bool
    }

    private var apps: NSKeyValueObservation?
    private var process: pid_t?
    private var application: AXUIElement?
    private var observer: AXObserver?
    private var pending: Task<Void, Never>?
    private var fallback: Task<Void, Never>?
    private var visible: [AXUIElement: VisibleBanner] = [:]
    private var parked: [AXUIElement: (original: CGPoint, destination: CGPoint)] = [:]

    func start() {
        guard apps == nil else { return }
        apps = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.attach() }
        }
        attach(baseline: true)
    }

    func stop() {
        apps?.invalidate()
        apps = nil
        detach()
    }

    private func attach(baseline: Bool = false) {
        guard apps != nil else { return }
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
            .first?.processIdentifier
        guard process != pid else { return }
        detach()
        guard let pid else { return }
        process = pid
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        application = app
        var created: AXObserver?
        let result = AXObserverCreate(
            pid,
            { _, _, _, context in
                guard let context else { return }
                let monitor = Unmanaged<NotificationBannerMonitor>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { monitor.scheduleScan() }
            }, &created)
        var reportsNewBanners = false
        if result == .success, let created {
            let context = Unmanaged.passUnretained(self).toOpaque()
            let events = [
                kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification,
            ]
            let subscribed = events.filter {
                AXObserverAddNotification(created, app, $0 as CFString, context) == .success
            }
            reportsNewBanners =
                subscribed.contains(kAXCreatedNotification) || subscribed.contains(kAXLayoutChangedNotification)
            if !subscribed.isEmpty {
                observer = created
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            }
        }
        scan(baseline: baseline)
        if !reportsNewBanners {
            // Some versions do not publish layout or creation events. Only poll on those versions.
            fallback = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    self?.scan()
                }
            }
        }
    }

    private func detach() {
        pending?.cancel()
        pending = nil
        fallback?.cancel()
        fallback = nil
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        restore(except: [])
        visible.removeAll()
        application = nil
        process = nil
    }

    private func scheduleScan() {
        guard application != nil, pending == nil else { return }
        pending = Task { [weak self] in
            // A newly created host can still be empty while macOS lays out its SwiftUI children.
            do { try await Task.sleep(for: .milliseconds(35)) } catch { return }
            self?.scan()
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            self?.pending = nil
            self?.scan()
        }
    }

    private func scan(baseline: Bool = false) {
        guard let application, let windows = application.attribute(kAXWindowsAttribute) as? [AXUIElement] else {
            return
        }
        let focused = application.attribute(kAXFocusedWindowAttribute)
        var next: [AXUIElement: VisibleBanner] = [:]
        var coveredWindows: Set<AXUIElement> = []
        for window in windows {
            let role = window.string(kAXSubroleAttribute)
            // The window role varies by macOS version. Only explicitly identified banner
            // elements are read, and only a dedicated dialog is eligible for repositioning.
            let dedicated = role == "AXSystemDialog" || role == "AXDialog" || Self.isBanner(role)
            var banners: [AXUIElement] = []
            var budget = 150
            collectBanners(in: window, depth: 0, budget: &budget, into: &banners)
            var covered = dedicated && !banners.isEmpty && budget > 0
            for banner in banners {
                guard let text = Self.read(banner) else {
                    covered = false
                    continue
                }
                let entry: VisibleBanner
                if let previous = visible[banner], previous.text == text {
                    entry = previous
                } else {
                    let occurrence = UUID()
                    let handled = !baseline && receive?(text, { [weak self] in self?.open(occurrence) == true }) == true
                    entry = VisibleBanner(occurrence: occurrence, text: text, covered: handled)
                }
                next[banner] = entry
                // Alerts may require a reply or other action in the native UI.
                covered = covered && entry.covered && banner.string(kAXSubroleAttribute) == "AXNotificationCenterBanner"
            }
            if covered, focused.map({ CFEqual($0, window) }) != true {
                coveredWindows.insert(window)
                park(window)
            }
        }
        visible = next
        restore(except: coveredWindows)
    }

    /// Only activate the default action on this particular banner. A host may already have
    /// been reused for a different conversation by the time a history entry is clicked.
    private func open(_ occurrence: UUID) -> Bool {
        guard let (banner, entry) = visible.first(where: { $0.value.occurrence == occurrence }),
            Self.isBanner(banner.string(kAXSubroleAttribute)), Self.read(banner) == entry.text
        else { return false }
        var actions: CFArray?
        guard AXUIElementCopyActionNames(banner, &actions) == .success, let names = actions as? [String] else {
            return false
        }
        for action in [kAXPressAction as String, "AXOpen"] where names.contains(action) {
            if AXUIElementPerformAction(banner, action as CFString) == .success { return true }
        }
        return false
    }

    private static func isBanner(_ subrole: String?) -> Bool {
        subrole == "AXNotificationCenterBanner" || subrole == "AXNotificationCenterAlert"
    }

    private func collectBanners(in node: AXUIElement, depth: Int, budget: inout Int, into banners: inout [AXUIElement])
    {
        guard budget > 0, depth < 10 else { return }
        budget -= 1
        let role = node.string(kAXSubroleAttribute)
        if Self.isBanner(role) {
            banners.append(node)
        } else if role != "AXNotificationCenterList" && role != "AXNotificationCenterNotification" {
            for child in node.children where budget > 0 {
                collectBanners(in: child, depth: depth + 1, budget: &budget, into: &banners)
            }
        }
    }

    private static func read(_ banner: AXUIElement) -> NotificationBannerText? {
        var fields: [(id: String?, text: String)] = []
        var budget = 48
        func collect(_ node: AXUIElement, depth: Int) {
            guard depth < 5, budget > 0 else { return }
            budget -= 1
            switch node.string(kAXRoleAttribute) {
            case kAXStaticTextRole:
                if let text = node.string(kAXValueAttribute) {
                    fields.append((node.string(kAXIdentifierAttribute), text))
                }
            case kAXGroupRole:
                for child in node.children { collect(child, depth: depth + 1) }
            default: break
            }
        }
        for child in banner.children { collect(child, depth: 0) }
        return NotificationBannerText(
            summary: banner.string("AXAttributedDescription") ?? banner.string(kAXDescriptionAttribute)
                ?? banner.string(kAXTitleAttribute),
            fields: fields)
    }

    /// Moving a recognized, unfocused banner host leaves the notification in macOS history.
    /// A host that disallows positioning continues to show its native banner.
    private func park(_ window: AXUIElement) {
        guard let origin = window.position else { return }
        if parked[window]?.destination == origin { return }
        guard let size = window.size, let main = NSScreen.screens.first,
            let top = NSScreen.screens.map(\.frame.maxY).max()
        else { return }
        let destination = CGPoint(x: origin.x, y: main.frame.maxY - top - size.height - 8)
        guard window.move(to: destination) else { return }
        parked[window] = (parked[window]?.original ?? origin, destination)
    }

    private func restore(except covered: Set<AXUIElement>) {
        for (window, position) in parked where !covered.contains(window) {
            if window.position == position.destination { _ = window.move(to: position.original) }
            parked.removeValue(forKey: window)
        }
    }
}

extension AXUIElement {
    fileprivate func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    fileprivate func string(_ name: String) -> String? {
        let value = attribute(name)
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    fileprivate var children: [AXUIElement] { attribute(kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    fileprivate var position: CGPoint? {
        var point = CGPoint.zero
        guard let value = attribute(kAXPositionAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
            AXValueGetValue(value as! AXValue, .cgPoint, &point)
        else { return nil }
        return point
    }

    fileprivate var size: CGSize? {
        var size = CGSize.zero
        guard let value = attribute(kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
            AXValueGetValue(value as! AXValue, .cgSize, &size)
        else { return nil }
        return size
    }

    fileprivate func move(to destination: CGPoint) -> Bool {
        var point = destination
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, value) == .success
    }
}
