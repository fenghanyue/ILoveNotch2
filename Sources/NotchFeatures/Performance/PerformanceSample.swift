// SPDX-License-Identifier: MIT
import Foundation

enum PerformanceMetric: CaseIterable, Identifiable, Sendable {
    case cpu, memory, gpu

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .gpu: "GPU"
        }
    }
}

enum PerformanceMemoryPressure: UInt32, Sendable {
    // The kernel reports the same values as the dispatch memory pressure flags.
    case normal = 1
    case elevated = 2
    case critical = 4
}

struct PerformanceSample: Sendable {
    static let historySeconds: TimeInterval = 60

    let uptime: TimeInterval
    let cpu: Double?
    let memoryUsed: UInt64?
    let memoryTotal: UInt64
    let memoryPressure: PerformanceMemoryPressure?
    let gpu: Double?

    func fraction(for metric: PerformanceMetric) -> Double? {
        switch metric {
        case .cpu: cpu
        case .memory: memoryTotal > 0 ? memoryUsed.map { Double($0) / Double(memoryTotal) } : nil
        case .gpu: gpu
        }
    }
}

struct PerformanceCPUTicks {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32

    func fraction(since previous: Self) -> Double? {
        // Mach's CPU counters can wrap independently, even within one visible session.
        let busy = Double(user &- previous.user) + Double(system &- previous.system) + Double(nice &- previous.nice)
        let total = busy + Double(idle &- previous.idle)
        return total > 0 ? busy / total : nil
    }
}

struct PerformanceProcessCounters {
    let started: UInt64
    let cpuNanoseconds: UInt64
    let memoryBytes: UInt64

    func cpuFraction(since previous: Self, elapsed: TimeInterval) -> Double? {
        guard started == previous.started, cpuNanoseconds >= previous.cpuNanoseconds, elapsed > 0 else { return nil }
        return Double(cpuNanoseconds - previous.cpuNanoseconds) / 1_000_000_000 / elapsed
    }
}

struct PerformanceProcess: Identifiable, Sendable {
    let id: Int32
    let name: String
    let value: Value

    enum Value: Sendable {
        case cpu(Double)
        case memory(UInt64)
    }
}

enum PerformanceRankings: Sendable {
    case collecting
    case unavailable
    case ready(cpu: [PerformanceProcess]?, memory: [PerformanceProcess], limited: Bool)
}
