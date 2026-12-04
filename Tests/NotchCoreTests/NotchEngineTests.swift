// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing

@testable import NotchCore

@MainActor
struct NotchEngineTests {
    @Test func presentationChangesAreReportedOnce() {
        let engine = NotchEngine()
        var changes: [NotchPresentationState] = []
        engine.onPresentationChange = { _, new in changes.append(new) }
        engine.send(.show)
        engine.send(.pointerExited)  // pointer bookkeeping only
        engine.send(.clicked)
        engine.send(.clicked)  // already open
        #expect(changes == [.compact, .expanded(tab: .media)])
    }

    @Test func timersFireThroughTheReducer() async throws {
        let engine = NotchEngine()
        engine.send(.show)
        engine.send(.pointerEntered)
        #expect(engine.pendingDeadlines == [.hoverDwell])
        #expect(await eventually { engine.state.presentation == .expanded(tab: .media) })
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func leavingAStateCancelsItsTimer() {
        let engine = NotchEngine()
        engine.send(.show)
        engine.send(.pointerEntered)
        engine.send(.pointerExited)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func aMissedEnterCannotCollapseANotchThePointerIsOn() {
        let engine = NotchEngine()
        engine.pointerCheck = { PointerCheck(isInside: true, isButtonDown: false) }
        engine.send(.show)
        engine.send(.clicked)
        engine.send(.pointerExited)  // spurious: the pointer never left
        engine.fire(.collapseGrace)
        #expect(engine.state.presentation == .expanded(tab: .media))
        #expect(engine.state.pointerInside && engine.pendingDeadlines.isEmpty)
    }

    @Test func nothingCollapsesWhileAMouseButtonIsHeld() {
        let engine = NotchEngine()
        engine.pointerCheck = { PointerCheck(isInside: false, isButtonDown: true) }
        engine.send(.show)
        engine.send(.clicked)
        engine.send(.pointerExited)
        engine.fire(.collapseGrace)
        #expect(engine.state.presentation == .expanded(tab: .media))
        #expect(engine.pendingDeadlines == [.collapseGrace], "it looks again after another grace period")
        engine.pointerCheck = { PointerCheck(isInside: false, isButtonDown: false) }
        engine.fire(.collapseGrace)
        #expect(engine.state.presentation == .compact)
    }

    @Test func aStrayEnterCannotOpenTheNotch() {
        let engine = NotchEngine()
        engine.pointerCheck = { PointerCheck(isInside: false, isButtonDown: false) }
        engine.send(.show)
        engine.send(.pointerEntered)
        engine.fire(.hoverDwell)
        #expect(engine.state.presentation == .compact)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func aMissedNotificationExitRestartsTheDismissalTimer() {
        let engine = NotchEngine()
        let item = NotchNotification(app: "Mail", title: "Test", body: "")
        engine.pointerCheck = { PointerCheck(isInside: true, isButtonDown: false) }
        engine.send(.show)
        engine.send(.activity(Activity(notification: item)))
        engine.send(.pointerEntered)
        #expect(engine.state.notificationHoverActive)
        #expect(engine.pendingDeadlines == [.activityEnd])

        engine.fire(.activityEnd)
        #expect(engine.state.presentation.displayedNotification == item)
        #expect(engine.pendingDeadlines == [.activityEnd])

        engine.pointerCheck = { PointerCheck(isInside: false, isButtonDown: false) }
        engine.fire(.activityEnd)
        #expect(!engine.state.pointerInside)
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.state.presentation.displayedNotification == item)
        #expect(engine.pendingDelay(for: .activityEnd) == NotchTiming.notificationHoverExit)

        engine.fire(.activityEnd)
        #expect(engine.state.presentation == .compact)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func stationaryCoveredCursorDoesNotKeepNotificationAlive() {
        let engine = NotchEngine()
        var cursor = CGPoint(x: 500, y: 940)
        engine.pointerCheck = { PointerCheck(isInside: true, isButtonDown: false, location: cursor) }
        let item = NotchNotification(app: "Mail", title: "Covered", body: "")
        engine.send(.show)
        engine.send(.activity(Activity(notification: item)))
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == .seconds(5))

        // Expanding over a stationary pointer or micro-jitter within 4 pt does not activate hover.
        engine.send(.pointerEntered)
        cursor = CGPoint(x: 503, y: 942)
        engine.notificationPointerMoved()
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == .seconds(5))

        engine.fire(.activityEnd)
        #expect(engine.state.presentation == .compact)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func movingCoveredCursorPastThresholdActivatesHoverAndExitUsesTwoSeconds() {
        let engine = NotchEngine()
        var isInside = true
        var cursor = CGPoint(x: 500, y: 940)
        engine.pointerCheck = { PointerCheck(isInside: isInside, isButtonDown: false, location: cursor) }
        let item = NotchNotification(app: "Mail", title: "Active", body: "")
        engine.send(.show)
        engine.send(.activity(Activity(notification: item)))

        cursor = CGPoint(x: 505, y: 940)
        engine.notificationPointerMoved()
        #expect(engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == NotchTiming.notificationHoverCheck)

        isInside = false
        cursor = CGPoint(x: 505, y: 800)
        engine.send(.pointerExited)
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == NotchTiming.notificationHoverExit)

        engine.fire(.activityEnd)
        #expect(engine.state.presentation == .compact)
    }

    @Test func notificationRespectsFifteenSecondTotalCapAndDoesNotAutoHoldNextCard() {
        let engine = NotchEngine()
        let start = ContinuousClock.now
        var elapsed: Duration = .zero
        var isInside = false
        var cursor = CGPoint(x: 200, y: 400)
        engine.now = { start.advanced(by: elapsed) }
        engine.pointerCheck = { PointerCheck(isInside: isInside, isButtonDown: false, location: cursor) }

        let first = NotchNotification(app: "Mail", title: "First", body: "")
        let second = NotchNotification(app: "Mail", title: "Second", body: "")
        engine.send(.show)
        engine.send(.activity(Activity(notification: first)))
        engine.send(.activity(Activity(notification: second)))

        elapsed = .seconds(2)
        isInside = true
        cursor = CGPoint(x: 500, y: 940)
        engine.send(.pointerEntered)
        #expect(engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == NotchTiming.notificationHoverCheck)

        // Leaving with 1 second left before the 15-second cap clamps the 2-second exit grace to 1 second.
        elapsed = .seconds(14)
        isInside = false
        engine.send(.pointerExited)
        #expect(engine.pendingDelay(for: .activityEnd) == .seconds(1))

        // Re-entering with 200 ms left clamps the 500 ms hover recheck to 200 ms.
        elapsed = .milliseconds(14_800)
        isInside = true
        engine.send(.pointerEntered)
        #expect(engine.pendingDelay(for: .activityEnd) == .milliseconds(200))

        // Reaching 15 seconds advances to the queued card, and the still-stationary pointer does not hold it.
        elapsed = .seconds(15)
        engine.fire(.activityEnd)
        #expect(engine.state.presentation.displayedNotification == second)
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.pendingDelay(for: .activityEnd) == .seconds(5))

        elapsed = .seconds(20)
        engine.fire(.activityEnd)
        #expect(engine.state.presentation == .compact)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func dismissClosesHoveredNotificationAndClearsQueue() {
        let engine = NotchEngine()
        let first = NotchNotification(app: "Mail", title: "First", body: "")
        let second = NotchNotification(app: "Mail", title: "Second", body: "")
        engine.send(.show)
        engine.send(.activity(Activity(notification: first)))
        engine.send(.activity(Activity(notification: second)))
        engine.send(.pointerEntered)
        #expect(engine.state.notificationHoverActive)

        engine.send(.dismiss)
        #expect(engine.state.presentation == .compact)
        #expect(!engine.state.notificationHoverActive)
        #expect(engine.pendingDeadlines.isEmpty)
    }

    @Test func anInjectedDeadlineConsumesItsTimer() {
        let engine = NotchEngine()
        engine.send(.show)
        engine.send(.pointerEntered)
        engine.send(.deadline(.hoverDwell))
        #expect(engine.state.presentation == .expanded(tab: .media))
        #expect(engine.pendingDeadlines.isEmpty)
    }
}
