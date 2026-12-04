// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import Observation

/// What the surface sees at the moment a hover deadline fires.
public struct PointerCheck: Sendable {
    /// The cursor is over the notch right now.
    public var isInside: Bool
    /// A mouse button is held: a drag or a resize is in progress.
    public var isButtonDown: Bool
    /// Cursor position in screen coordinates, used to separate intentional motion from a covered stationary cursor.
    public var location: CGPoint?

    public init(isInside: Bool, isButtonDown: Bool, location: CGPoint? = nil) {
        self.isInside = isInside
        self.isButtonDown = isButtonDown
        self.location = location
    }
}

/// Runs one display's notch on the main actor: feeds events through the reducer and runs its
/// deadline effects on cancellable one-shot timers.
@MainActor
@Observable
public final class NotchEngine {
    public private(set) var state = NotchState()

    /// Called after every presentation change, for example to update the panel and the features.
    @ObservationIgnored
    public var onPresentationChange: ((_ old: NotchPresentationState, _ new: NotchPresentationState) -> Void)?

    /// Asked when a hover deadline fires. Tracking-area events can go missing or arrive spuriously
    /// while views update, so the surface answers from the real cursor position.
    @ObservationIgnored public var pointerCheck: (() -> PointerCheck)?

    /// Monotonic clock used to cap a notification's total on-screen lifetime; injectable for tests.
    @ObservationIgnored var now: () -> ContinuousClock.Instant = { .now }

    private struct NotificationSession {
        let id: UUID
        let shownAt: ContinuousClock.Instant
        /// Cursor screen position when the pointer was already inside the card as it appeared.
        var coveredCursorOrigin: CGPoint?
    }

    @ObservationIgnored private var timers: [Deadline: Task<Void, Never>] = [:]
    @ObservationIgnored private var scheduledDelays: [Deadline: Duration] = [:]
    @ObservationIgnored private var notificationSession: NotificationSession?

    public init() {}

    public func send(_ event: NotchEvent) {
        if state.presentation.displayedNotification != nil {
            switch event {
            case .pointerEntered:
                guard shouldActivateNotificationHover(with: pointerCheck?()) else { return }
            case .pointerExited:
                notificationSession?.coveredCursorOrigin = nil
            default:
                break
            }
        }

        let signpostID = Log.signposter.makeSignpostID()
        let interval = Log.signposter.beginInterval(
            "event", id: signpostID, "\(String(describing: event), privacy: .public)")
        defer { Log.signposter.endInterval("event", interval) }

        // A deadline event consumes its timer, whether the timer fired or a test injected it.
        if case .deadline(let deadline) = event {
            timers.removeValue(forKey: deadline)?.cancel()
            scheduledDelays.removeValue(forKey: deadline)
        }

        let old = state
        var new = old
        let effects = new.handle(event)
        if new != old { state = new }
        syncNotificationSession(from: old.presentation, to: new.presentation)
        if new.presentation != old.presentation {
            Log.state.debug(
                "\(String(describing: event), privacy: .public): \(String(describing: old.presentation), privacy: .public) → \(String(describing: new.presentation), privacy: .public)"
            )
            onPresentationChange?(old.presentation, new.presentation)
        }
        for effect in effects { run(effect) }
    }

    /// Reports cursor motion over the notification card so a covered stationary pointer can opt into hover.
    public func notificationPointerMoved() {
        guard state.presentation.displayedNotification != nil, !state.notificationHoverActive else { return }
        guard let check = pointerCheck?(), check.isInside, shouldActivateNotificationHover(with: check) else { return }
        send(.pointerEntered)
    }

    /// Deadlines with a live timer.
    var pendingDeadlines: Set<Deadline> { Set(timers.keys) }

    /// The delay scheduled for `deadline`, if a timer is live.
    func pendingDelay(for deadline: Deadline) -> Duration? { scheduledDelays[deadline] }

    /// A timer fired. Hover deadlines check the real pointer first: a missed "entered" can't
    /// collapse a notch the pointer is on, a stray one can't open a notch it isn't on, and nothing
    /// collapses while a mouse button is held.
    func fire(_ deadline: Deadline) {
        timers.removeValue(forKey: deadline)?.cancel()
        scheduledDelays.removeValue(forKey: deadline)
        if deadline == .activityEnd, let remaining = remainingNotificationLifetime(), remaining <= .zero {
            send(.expireNotification)
            return
        }
        if let check = pointerCheck?() {
            switch deadline {
            case .collapseGrace where check.isInside: return send(.pointerEntered)
            case .collapseGrace where check.isButtonDown: return send(.pointerExited)  // look again later
            case .hoverDwell where !check.isInside: return send(.pointerExited)
            case .activityEnd where state.presentation.displayedNotification != nil:
                if state.notificationHoverActive {
                    if !check.isInside { return send(.pointerExited) }
                } else if check.isInside, shouldActivateNotificationHover(with: check) {
                    return send(.pointerEntered)
                }
            default: break
            }
        }
        send(.deadline(deadline))
    }

    private func shouldActivateNotificationHover(with check: PointerCheck?) -> Bool {
        guard let origin = notificationSession?.coveredCursorOrigin else {
            if let check, !check.isInside { return false }
            return true
        }
        guard let check else { return true }
        guard check.isInside else {
            notificationSession?.coveredCursorOrigin = nil
            return false
        }
        guard let location = check.location else {
            notificationSession?.coveredCursorOrigin = nil
            return true
        }
        guard Self.hasMovedEnough(from: origin, to: location) else { return false }
        notificationSession?.coveredCursorOrigin = nil
        return true
    }

    private func syncNotificationSession(from old: NotchPresentationState, to new: NotchPresentationState) {
        let oldID = old.displayedNotification?.id
        let newID = new.displayedNotification?.id
        guard oldID != newID else { return }
        guard let id = newID else {
            notificationSession = nil
            return
        }
        let coveredOrigin: CGPoint?
        if let check = pointerCheck?(), check.isInside, let location = check.location {
            coveredOrigin = location
        } else {
            coveredOrigin = nil
        }
        notificationSession = NotificationSession(id: id, shownAt: now(), coveredCursorOrigin: coveredOrigin)
    }

    private func remainingNotificationLifetime() -> Duration? {
        guard let session = notificationSession,
            state.presentation.displayedNotification?.id == session.id
        else { return nil }
        return NotchTiming.notificationMaxDuration - session.shownAt.duration(to: now())
    }

    private static func hasMovedEnough(from origin: CGPoint, to current: CGPoint) -> Bool {
        let dx = Double(current.x - origin.x)
        let dy = Double(current.y - origin.y)
        let threshold = NotchTiming.notificationHoverActivationDistance
        return dx * dx + dy * dy > threshold * threshold
    }

    private func run(_ effect: NotchEffect) {
        switch effect {
        case .schedule(let deadline, let delay):
            timers[deadline]?.cancel()
            let effectiveDelay: Duration
            if deadline == .activityEnd, let remaining = remainingNotificationLifetime() {
                if remaining <= .zero {
                    timers.removeValue(forKey: deadline)
                    scheduledDelays.removeValue(forKey: deadline)
                    send(.expireNotification)
                    return
                }
                effectiveDelay = min(delay, remaining)
            } else {
                effectiveDelay = delay
            }
            scheduledDelays[deadline] = effectiveDelay
            // Sleep off the main actor so a cancelled timer never wakes the main thread; only a timer
            // that fires hops back. Tolerance lets macOS coalesce the wakeup (Apple's energy guidance).
            timers[deadline] = Task.detached { [weak self] in
                do { try await Task.sleep(for: effectiveDelay, tolerance: effectiveDelay / 10) } catch { return }
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    self?.fire(deadline)
                }
            }
        case .cancel(let deadline):
            timers.removeValue(forKey: deadline)?.cancel()
            scheduledDelays.removeValue(forKey: deadline)
        }
    }
}
