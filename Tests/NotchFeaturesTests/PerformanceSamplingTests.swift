// SPDX-License-Identifier: MIT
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
