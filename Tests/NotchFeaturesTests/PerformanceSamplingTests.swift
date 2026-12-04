// SPDX-License-Identifier: MIT
import CoreGraphics
import NotchCore
import Testing

@testable import NotchFeatures

struct PerformanceSamplingTests {
    @Test func cpuCountersCanWrapBetweenSamples() {
        let earlier = PerformanceCPUTicks(user: .max - 4, system: 50, idle: 20, nice: 2)
        let later = PerformanceCPUTicks(user: 5, system: 52, idle: 36, nice: 6)
        #expect(later.fraction(since: earlier) == 0.5)
        #expect(later.fraction(since: later) == nil)
    }

    @Test func processCPUHandlesMultipleCoresAndReusedPIDs() {
        let earlier = PerformanceProcessCounters(started: 10, cpuNanoseconds: 1_000_000_000, memoryBytes: 100)
        let later = PerformanceProcessCounters(started: 10, cpuNanoseconds: 5_500_000_000, memoryBytes: 100)
        let replacement = PerformanceProcessCounters(started: 11, cpuNanoseconds: 6_000_000_000, memoryBytes: 100)
        #expect(later.cpuFraction(since: earlier, elapsed: 3) == 1.5)
        #expect(earlier.cpuFraction(since: later, elapsed: 3) == nil)
        #expect(replacement.cpuFraction(since: later, elapsed: 3) == nil)
        #expect(later.cpuFraction(since: earlier, elapsed: 0) == nil)
    }

    @MainActor @Test func samplingNeedsBothAnActiveTabAndAVisiblePanel() {
        let feature = PerformanceFeature()
        let host = FeatureHost([feature])
        let open = NotchPresentationState.expanded(tab: .performance)
        host.update(presentations: [open], enabled: [.performance])
        #expect(!feature.isSampling)

        feature.panelAppeared()
        feature.panelAppeared()
        #expect(feature.isSampling)
        feature.panelDisappeared()
        #expect(feature.isSampling)

        // The last visible tab can be covered by the drawer while the host still sees it as open.
        feature.panelDisappeared()
        #expect(feature.phase == .foreground)
        #expect(!feature.isSampling)
        feature.panelAppeared()
        #expect(feature.isSampling)

        host.update(presentations: [.suspended], enabled: [.performance])
        #expect(!feature.isSampling)
        feature.panelDisappeared()
    }
}

struct PerformanceLayoutTests {
    @Test(arguments: [
        CGSize(width: 350, height: 102),
        CGSize(width: 350, height: 127),
        CGSize(width: 350, height: 158),
        CGSize(width: 396, height: 187),
        CGSize(width: 416, height: 224),
        CGSize(width: 511, height: 264),
        CGSize(width: 656, height: 382),
        CGSize(width: 676, height: 414),
        CGSize(width: 350, height: 342),
        CGSize(width: 656, height: 102),
    ])
    func fillsContentHeightAcrossExpandedSizes(size: CGSize) {
        let standard = PerformanceLayout(fitting: size)
        #expect(abs(standard.contentHeight - size.height) < 0.01)

        let limited = PerformanceLayout(fitting: size, showsLimitedNote: true)
        #expect(abs(limited.contentHeight - size.height) < 0.01)
    }

    @Test func compactMinimumFillsHeightAndWideShortExpandsMemoryLabels() {
        let minimum = PerformanceLayout(fitting: CGSize(width: 350, height: 102))
        #expect(minimum.compact)
        #expect(minimum.processStyle == .compactStrip)
        #expect(minimum.cardHeight >= 60)
        #expect(minimum.showCompactFooter)
        #expect(!minimum.showFullMemoryTitle)
        #expect(minimum.processLimit == 3)

        let wideShort = PerformanceLayout(fitting: CGSize(width: 656, height: 102))
        #expect(wideShort.compact)
        #expect(wideShort.showFullMemoryTitle)
        #expect(wideShort.showFullMemoryTotal)
    }

    @Test func defaultNotchUsesRichHorizontalProcessesAndFillsHeight() {
        let layout = PerformanceLayout(fitting: CGSize(width: 396, height: 187))
        #expect(!layout.compact)
        #expect(!layout.stackedCardBody)
        #expect(layout.processStyle == .horizontalRow)
        #expect(layout.richHorizontalCards)
        #expect(layout.processLimit == 3)
        #expect(layout.cardHeight > 118)
        #expect(abs(layout.contentHeight - 187) < 0.01)
    }

    @Test func narrowTallNotchStacksCardBodyInsteadOfForcingCompact() {
        let layout = PerformanceLayout(fitting: CGSize(width: 350, height: 342))
        #expect(!layout.compact)
        #expect(layout.stackedCardBody)
        #expect(layout.processStyle == .verticalList)
        #expect(layout.processLimit >= 5)
        #expect(layout.ringSize >= 38)
        #expect(layout.trendHeight >= 22)
    }

    @Test func largerNotchesScaleCardsAndRevealMoreProcesses() {
        let regular = PerformanceLayout(fitting: CGSize(width: 396, height: 187))
        let tall = PerformanceLayout(fitting: CGSize(width: 511, height: 264))
        let maxNotch = PerformanceLayout(fitting: CGSize(width: 656, height: 382))
        let maxNotchless = PerformanceLayout(fitting: CGSize(width: 676, height: 414))

        #expect(tall.processStyle == .verticalList)
        #expect(maxNotch.cardHeight > regular.cardHeight)
        #expect(maxNotch.ringSize > regular.ringSize)
        #expect(maxNotch.trendHeight > regular.trendHeight)
        #expect(maxNotch.titleSize > regular.titleSize)
        #expect(maxNotch.processLimit > tall.processLimit)
        #expect(maxNotchless.processLimit == PerformanceSampler.maxRankedProcesses)
    }

    @Test func limitedNoteReservesHeightWithoutOverflowingVerticalList() {
        let layout = PerformanceLayout(fitting: CGSize(width: 451, height: 212), showsLimitedNote: true)
        #expect(!layout.compact)
        #expect(layout.processStyle == .verticalList)
        #expect(layout.limitedNoteHeight > 0)
        let rowsHeight =
            CGFloat(layout.processLimit) * layout.processRowHeight
            + CGFloat(layout.processLimit - 1) * layout.processRowGap
        let usedList = layout.processHeaderHeight + layout.processHeaderGap + rowsHeight + layout.limitedNoteHeight
        #expect(usedList <= layout.processSectionHeight + 0.01)
    }
}
