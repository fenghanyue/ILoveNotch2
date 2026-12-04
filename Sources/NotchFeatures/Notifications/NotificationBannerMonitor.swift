// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices
import Dispatch
import NotchCore

/// Observes only Notification Center's on-screen banners. The window may outlive its banner.
@MainActor
final class NotificationBannerMonitor {
    var receive: ((NotificationBannerText, @escaping @MainActor () -> Bool) -> Bool)?

    private struct VisibleBanner {
        let occurrence: UUID
        let text: NotificationBannerText
        let covered: Bool
    }

    private enum ScanTrigger: String {
        case attachment, firstEventScan, followUpEventScan, poll
    }

    private let findNotificationCenter: @MainActor () -> pid_t?
    private var isMonitoring = false
    private var process: pid_t?
    private var processExit: (any DispatchSourceProcess)?
    private var reconnect: Task<Void, Never>?
    private var application: AXUIElement?
    private var observer: AXObserver?
    private var pending: Task<Void, Never>?
    private var fallback: Task<Void, Never>?
    private var visible: [AXUIElement: VisibleBanner] = [:]
    private var parked: [AXUIElement: (original: CGPoint, destination: CGPoint)] = [:]

    init(
        findNotificationCenter: @escaping @MainActor () -> pid_t? = {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                .first { !$0.isTerminated }?.processIdentifier
        }
    ) {
        self.findNotificationCenter = findNotificationCenter
    }

    func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        Log.notifications.notice("Banner monitoring started")
        attach(baseline: true)
    }

    func stop() {
        guard isMonitoring else { return }
        Log.notifications.notice("Banner monitoring stopped")
        isMonitoring = false
        reconnect?.cancel()
        reconnect = nil
        detach()
    }

    private func attach(baseline: Bool = false) {
        guard isMonitoring, process == nil else { return }
        guard let pid = findNotificationCenter() else {
            scheduleReconnect()
            return
        }
        process = pid
        let exitSource = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        exitSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.process == pid else { return }
                Log.notifications.notice("Banner monitor detached from Notification Center")
                self.detach()
                self.scheduleReconnect()
            }
        }
        processExit = exitSource
        exitSource.activate()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        application = app
        var created: AXObserver?
        let result = AXObserverCreate(
            pid,
            { _, _, notification, context in
                guard let context else { return }
                let monitor = Unmanaged<NotificationBannerMonitor>.fromOpaque(context).takeUnretainedValue()
                let name = notification as String
                MainActor.assumeIsolated { monitor.scheduleScan(for: name) }
            }, &created)
        var reportsNewBanners = false
        if result == .success, let created {
            let context = Unmanaged.passUnretained(self).toOpaque()
            let events = [
                kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification,
                kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification,
            ]
            let subscribed = events.filter {
                let status = AXObserverAddNotification(created, app, $0 as CFString, context)
                Log.notifications.notice(
                    "Banner observer registration event=\($0, privacy: .public) status=\(status.rawValue, privacy: .public)"
                )
                return status == .success
            }
            reportsNewBanners =
                subscribed.contains(kAXCreatedNotification) || subscribed.contains(kAXLayoutChangedNotification)
            if !subscribed.isEmpty {
                observer = created
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            }
        }
        Log.notifications.notice(
            "Banner observer attached status=\(result.rawValue, privacy: .public) polling=\(!reportsNewBanners, privacy: .public)"
        )
        scan(.attachment, baseline: baseline)
        if !reportsNewBanners {
            // Some versions do not publish layout or creation events. Only poll on those versions.
            fallback = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    self?.scan(.poll)
                }
            }
        }
    }

    private func scheduleReconnect() {
        guard reconnect == nil else { return }
        reconnect = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            reconnect = nil
            attach()
        }
    }

    private func detach() {
        processExit?.cancel()
        processExit = nil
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

    private func scheduleScan(for event: String) {
        Log.notifications.notice(
            "Banner accessibility event=\(event, privacy: .public) scanPending=\(self.pending != nil, privacy: .public)"
        )
        guard application != nil, pending == nil else { return }
        pending = Task { [weak self] in
            // A newly created host can still be empty while macOS lays out its SwiftUI children.
            do { try await Task.sleep(for: .milliseconds(35)) } catch { return }
            self?.scan(.firstEventScan)
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            self?.pending = nil
            self?.scan(.followUpEventScan)
        }
    }

    private func scan(_ trigger: ScanTrigger, baseline: Bool = false) {
        guard let application else { return }
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value)
        guard status == .success, let windows = value as? [AXUIElement] else {
            Log.notifications.notice(
                "Banner window list unavailable trigger=\(trigger.rawValue, privacy: .public) status=\(status.rawValue, privacy: .public)"
            )
            return
        }
        let focused = application.attribute(kAXFocusedWindowAttribute)
        var next: [AXUIElement: VisibleBanner] = [:]
        var coveredWindows: Set<AXUIElement> = []
        var candidates = 0
        var readable = 0
        var unchanged = 0
        for window in windows {
            let role = window.string(kAXSubroleAttribute)
            // The window role varies by macOS version. Only explicitly identified banner
            // elements are read, and only a dedicated dialog is eligible for repositioning.
            let dedicated = role == "AXSystemDialog" || role == "AXDialog" || Self.isBanner(role)
            var banners: [AXUIElement] = []
            var budget = 150
            collectBanners(in: window, depth: 0, budget: &budget, into: &banners)
            candidates += banners.count
            var covered = dedicated && !banners.isEmpty && budget > 0
            for banner in banners {
                guard let text = Self.read(banner) else {
                    covered = false
                    continue
                }
                readable += 1
                let entry: VisibleBanner
                if let previous = visible[banner], previous.text == text {
                    unchanged += 1
                    entry = previous
                } else {
                    let occurrence = UUID()
                    if !baseline { Log.notifications.notice("New banner read") }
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
        if trigger != .poll || !windows.isEmpty || !visible.isEmpty {
            Log.notifications.notice(
                "Banner scan trigger=\(trigger.rawValue, privacy: .public) baseline=\(baseline, privacy: .public) windows=\(windows.count, privacy: .public) candidates=\(candidates, privacy: .public) readable=\(readable, privacy: .public) unchanged=\(unchanged, privacy: .public)"
            )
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
