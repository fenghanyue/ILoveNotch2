// SPDX-License-Identifier: MIT
import Foundation
import NotchCore
import Observation
import SwiftUI

@MainActor
@Observable
public final class PerformanceFeature: NotchFeature {
    public let id = FeatureID.performance
    public var phase: FeaturePhase = .stopped {
        didSet { if phase != oldValue { updateSampling() } }
    }

    private(set) var samples: [PerformanceSample] = []
    private(set) var rankings = PerformanceRankings.collecting
    @ObservationIgnored private var visiblePanels = 0
    @ObservationIgnored private var sampling: Task<Void, Never>?

    public init() {}

    public var view: some View { PerformanceView(feature: self) }

    var isSampling: Bool { sampling != nil }

    func panelAppeared() {
        visiblePanels += 1
        updateSampling()
    }

    func panelDisappeared() {
        visiblePanels = max(0, visiblePanels - 1)
        updateSampling()
    }

    private func updateSampling() {
        // The drawer covers the active tab without changing its presentation in FeatureHost.
        guard phase == .foreground, visiblePanels > 0 else {
            sampling?.cancel()
            sampling = nil
            samples.removeAll()
            rankings = .collecting
            return
        }
        guard sampling == nil else { return }
        sampling = Task { [weak self] in
            let sampler = PerformanceSampler()
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let deadline = clock.now.advanced(by: .seconds(1))
                let reading = await sampler.read()
                guard !Task.isCancelled, let self else { return }
                let cutoff = reading.sample.uptime - PerformanceSample.historySeconds
                samples.removeAll { $0.uptime < cutoff }
                samples.append(reading.sample)
                if let rankings = reading.rankings { self.rankings = rankings }
                do {
                    try await clock.sleep(until: deadline, tolerance: .milliseconds(100))
                } catch {
                    return
                }
            }
        }
    }
}
