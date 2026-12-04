// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import IOKit

/// One sampling session, on a background executor shared by every display showing the tab.
actor PerformanceSampler {
    static let maxRankedProcesses = 8

    struct Reading: Sendable {
        let sample: PerformanceSample
        let rankings: PerformanceRankings?
    }

    private let host = mach_host_self()
    private let memoryTotal = ProcessInfo.processInfo.physicalMemory
    private let pageSize = UInt64(getpagesize())
    private var lastCPU: PerformanceCPUTicks?
    private var lastProcessTime: TimeInterval?
    private var lastProcesses: [pid_t: PerformanceProcessCounters] = [:]

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    func read() -> Reading {
        let uptime = ProcessInfo.processInfo.systemUptime
        let cpu = cpuTicks()
        let sample = PerformanceSample(
            uptime: uptime, cpu: cpu.flatMap { current in lastCPU.flatMap { current.fraction(since: $0) } },
            memoryUsed: memoryUsed(), memoryTotal: memoryTotal, memoryPressure: memoryPressure(), gpu: gpuLoad())
        lastCPU = cpu

        if let lastProcessTime, uptime - lastProcessTime < 3 {
            return Reading(sample: sample, rankings: nil)
        }
        return Reading(sample: sample, rankings: rankProcesses(at: uptime))
    }

    private func cpuTicks() -> PerformanceCPUTicks? {
        var info = host_cpu_load_info_data_t()
        let capacity = MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return PerformanceCPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    private func memoryUsed() -> UInt64? {
        var info = vm_statistics64_data_t()
        let capacity = MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // Anonymous pages, less reclaimable memory, plus wired pages and the compressor itself.
        let anonymous = UInt64(info.internal_page_count)
        let purgeable = min(anonymous, UInt64(info.purgeable_count))
        let pages = anonymous - purgeable + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return min(memoryTotal, pages * pageSize)
    }

    private func memoryPressure() -> PerformanceMemoryPressure? {
        var level: UInt32 = 0
        var size = MemoryLayout.size(ofValue: level)
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return PerformanceMemoryPressure(rawValue: level)
    }

    private func gpuLoad() -> Double? {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
                == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        // Driver statistics vary by hardware. Show the busiest accelerator that reports a
        // percentage, and leave GPU unavailable when the driver or sandbox doesn't expose it.
        var busiest: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard
                let stats = IORegistryEntryCreateCFProperty(
                    service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
                )?.takeRetainedValue() as? [String: Any]
            else { continue }
            let utilization = stats["Device Utilization %"] as? NSNumber ?? stats["GPU Activity(%)"] as? NSNumber
            guard let percent = utilization?.doubleValue, (0...100).contains(percent) else { continue }
            busiest = max(busiest ?? 0, percent)
        }
        return busiest.map { $0 / 100 }
    }

    private func rankProcesses(at uptime: TimeInterval) -> PerformanceRankings {
        let elapsed = lastProcessTime.map { uptime - $0 }
        lastProcessTime = uptime
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else {
            lastProcesses = [:]
            return .unavailable
        }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.stride))
        }
        guard count > 0 else {
            lastProcesses = [:]
            return .unavailable
        }

        var current: [pid_t: PerformanceProcessCounters] = [:]
        var cpu: [(pid: pid_t, fraction: Double)] = []
        var limited = Int(count) >= pids.count
        for pid in pids.prefix(Int(count)) where pid > 0 {
            if Task.isCancelled { return .unavailable }
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard result == 0 else {
                if errno == EPERM || errno == EACCES { limited = true }
                continue
            }
            let counters = PerformanceProcessCounters(
                started: info.ri_proc_start_abstime,
                cpuNanoseconds: info.ri_user_time + info.ri_system_time,
                memoryBytes: info.ri_phys_footprint)
            current[pid] = counters
            if let elapsed, let previous = lastProcesses[pid],
                let fraction = counters.cpuFraction(since: previous, elapsed: elapsed), fraction > 0
            {
                cpu.append((pid, fraction))
            }
        }
        let hasBaseline = !lastProcesses.isEmpty
        lastProcesses = current
        guard !current.isEmpty else { return .unavailable }

        let byCPU = cpu.sorted { $0.fraction == $1.fraction ? $0.pid < $1.pid : $0.fraction > $1.fraction }
            .prefix(Self.maxRankedProcesses).map {
                PerformanceProcess(id: $0.pid, name: processName($0.pid), value: .cpu($0.fraction))
            }
        let byMemory = current.filter { $0.value.memoryBytes > 0 }
            .sorted { a, b in
                let first = a.value.memoryBytes
                let second = b.value.memoryBytes
                return first == second ? a.key < b.key : first > second
            }
            .prefix(Self.maxRankedProcesses).map {
                PerformanceProcess(id: $0.key, name: processName($0.key), value: .memory($0.value.memoryBytes))
            }
        return .ready(cpu: hasBaseline ? byCPU : nil, memory: byMemory, limited: limited)
    }

    private func processName(_ pid: pid_t) -> String {
        var name = [UInt8](repeating: 0, count: 256)
        let count = name.withUnsafeMutableBufferPointer { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
        guard count > 0 else { return "Process \(pid)" }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
