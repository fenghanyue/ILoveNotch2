// SPDX-License-Identifier: MIT
import AppKit
import NotchTheme
import SwiftUI

struct PerformanceView: View {
    let feature: PerformanceFeature
    @State private var metric = PerformanceMetric.cpu
    @State private var rankingMetric = PerformanceMetric.cpu
    @State private var showsRankings = false
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 184 || proxy.size.width < 360
            let ringSize: CGFloat = proxy.size.width >= 530 ? 58 : 44
            VStack(spacing: compact ? 6 : 8) {
                HStack(spacing: compact ? 5 : 8) {
                    ForEach(PerformanceMetric.allCases) { item in
                        meter(item, compact: compact, ringSize: ringSize)
                    }
                }
                if compact {
                    compactDetails
                } else {
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Top \(rankingMetric.title) processes")
                                .themeFont(.body, size: 11, weight: .semibold)
                            Spacer(minLength: 0)
                            activityMonitor(compact: false)
                        }
                        rankings(compact: false)
                    }
                }
            }
        }
        .onAppear { feature.panelAppeared() }
        .onDisappear { feature.panelDisappeared() }
    }

    @ViewBuilder
    private func meter(_ item: PerformanceMetric, compact: Bool, ringSize: CGFloat) -> some View {
        let selected = item == (compact && !showsRankings ? metric : rankingMetric)
        let card = PerformanceCard(
            metric: item, samples: feature.samples, compact: compact, selected: selected, ringSize: ringSize)
        if item == .gpu && !compact {
            card
        } else {
            Button {
                metric = item
                if item == .gpu {
                    showsRankings = false
                } else {
                    rankingMetric = item
                }
            } label: {
                card
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(compact ? "Selects this metric" : "Shows its top processes")
        }
    }

    private var compactDetails: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                detailButton("Trend", showsRank: false)
                detailButton("Top 3", showsRank: true)
            }
            .padding(2)
            .themePlatter(0.07, in: RoundedRectangle(cornerRadius: 7))
            if showsRankings {
                rankings(compact: true)
            } else if feature.samples.last?.fraction(for: metric) != nil {
                PerformanceTrend(metric: metric, samples: feature.samples, tint: metric.tint(in: theme))
                    .frame(height: 22)
                Text("60s")
                    .themeFont(.numbers, size: 9)
                    .foregroundStyle(.themeSecondary)
            } else {
                rankStatus(metric.readingStatus(sampleCount: feature.samples.count))
            }
            activityMonitor(compact: true)
        }
        .frame(height: 31)
    }

    private func detailButton(_ title: String, showsRank: Bool) -> some View {
        let selected = showsRankings == showsRank
        return Button(title) {
            showsRankings = showsRank
        }
        .buttonStyle(.plain)
        .themeFont(.body, size: 10, weight: .semibold)
        .themeSelectionInk(selected)
        .padding(.horizontal, 5)
        .frame(height: 19)
        .background {
            if selected { SelectionMark(in: RoundedRectangle(cornerRadius: 5)) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func rankings(compact: Bool) -> some View {
        switch feature.rankings {
        case .collecting:
            rankStatus("Sampling processes…")
        case .unavailable:
            rankStatus("Process data unavailable")
        case .ready(let cpu, let memory, let limited):
            if let rows = rankingMetric == .cpu ? cpu : memory {
                if rows.isEmpty {
                    rankStatus(limited ? "No accessible processes" : "No active processes")
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: compact ? 4 : 6) {
                            ForEach(rows) { process in
                                ProcessRank(process: process, compact: compact)
                            }
                        }
                        if limited {
                            Text("Accessible processes only")
                                .themeFont(.body, size: 8.5)
                                .foregroundStyle(.themeSecondary)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Top \(rankingMetric.title) processes")
                }
            } else {
                rankStatus("Sampling CPU…")
            }
        }
    }

    private func rankStatus(_ title: String) -> some View {
        Text(title)
            .themeFont(.body, size: 10, weight: .medium)
            .foregroundStyle(.themeSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityMonitor(compact: Bool) -> some View {
        Button {
            let workspace = NSWorkspace.shared
            let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
            if let url { workspace.open(url) }
        } label: {
            HStack(spacing: 3) {
                if !compact { Text("Open Activity Monitor") }
                ThemeSymbol("arrow.up.right")
            }
            .themeFont(.body, size: 10, weight: .medium)
            .foregroundStyle(.themeSecondary)
            .frame(minWidth: 20, minHeight: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open Activity Monitor")
        .accessibilityLabel("Open Activity Monitor")
    }
}

private struct PerformanceCard: View {
    let metric: PerformanceMetric
    let samples: [PerformanceSample]
    let compact: Bool
    let selected: Bool
    let ringSize: CGFloat
    @Environment(\.theme) private var theme

    private var reading: PerformanceSample? { samples.last }
    private var fraction: Double? { reading?.fraction(for: metric) }
    private var tint: Color { metric.tint(in: theme) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: compact ? 3 : 5) {
                if !compact || metric != .memory {
                    ThemeSymbol(metric.symbol)
                        .foregroundStyle(tint)
                }
                Text(compact && metric == .memory ? "RAM" : metric.title)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if compact || metric == .memory {
                    Text(value)
                        .themeFont(.numbers, size: compact ? 10 : 11, weight: .semibold)
                        .monospacedDigit()
                        .minimumScaleFactor(0.68)
                }
            }
            .themeFont(.body, size: compact ? 10 : 12, weight: .semibold)
            .lineLimit(1)
            if compact {
                HStack(spacing: 4) {
                    bar
                    if metric == .memory, let pressure = reading?.memoryPressure, pressure != .normal {
                        Text(pressure == .critical ? "Critical" : "High")
                            .themeFont(.body, size: 8.5, weight: .semibold)
                            .foregroundStyle(pressureColor(pressure))
                    }
                }
                .frame(height: 12)
            } else {
                HStack(spacing: 7) {
                    ring
                    VStack(spacing: 3) {
                        PerformanceTrend(metric: metric, samples: samples, tint: tint)
                            .frame(height: 45)
                        HStack(spacing: 2) {
                            Text("60s ago")
                            Spacer(minLength: 0)
                            Text("Now")
                        }
                        .themeFont(.body, size: 8.5)
                        .foregroundStyle(.themeSecondary)
                        .lineLimit(1)
                    }
                }
                footer
            }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 5 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: compact ? 42 : 118)
        .background {
            if theme.controls == nil {
                shape.fill(
                    LinearGradient(
                        colors: [tint.opacity(0.13), theme.color(.ink).opacity(0.045)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .themePlatter(theme.controls == nil ? 0 : 0.07, in: shape)
        .overlay {
            if selected || theme.controls == nil {
                shape.strokeBorder(selected ? tint.opacity(0.48) : theme.color(.ink).opacity(0.1))
            }
        }
        .contentShape(shape)
        .help(description)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.title)
        .accessibilityValue(description)
    }

    private var bar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.themeInk.opacity(0.12))
                if let fraction {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.6), tint], startPoint: .leading, endPoint: .trailing)
                        )
                        .frame(width: proxy.size.width * fraction)
                }
            }
        }
        .frame(height: 3)
    }

    private var ring: some View {
        ZStack {
            Circle().strokeBorder(.themeInk.opacity(0.12), lineWidth: 5)
            if let fraction {
                Circle().trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(2.5)
            }
            Text(percent(fraction))
                .themeFont(.numbers, size: ringSize > 50 ? 15 : 12, weight: .bold, design: .rounded)
                .monospacedDigit()
        }
        .frame(width: ringSize, height: ringSize)
    }

    private var footer: some View {
        HStack(spacing: 2) {
            if metric == .memory {
                Text("Memory pressure")
                Spacer(minLength: 0)
                Text(pressureName)
                    .foregroundStyle(pressureColor(reading?.memoryPressure))
            } else {
                Text(metric == .gpu ? "GPU load" : "System load")
                Spacer(minLength: 0)
                if let peak = samples.compactMap({ $0.fraction(for: metric) }).max() {
                    Text("Peak \(percent(peak))")
                } else {
                    Text(metric.readingStatus(sampleCount: samples.count))
                }
            }
        }
        .themeFont(.body, size: 9, weight: .medium)
        .foregroundStyle(.themeSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var value: String {
        guard metric == .memory else { return percent(fraction) }
        guard let used = reading?.memoryUsed, let total = reading?.memoryTotal else { return "—" }
        let usedGB = gigabytes(used)
        return compact ? "\(usedGB) GB" : "\(usedGB) / \(gigabytes(total)) GB"
    }

    private var description: String {
        guard fraction != nil else { return metric.readingStatus(sampleCount: samples.count) }
        guard metric == .memory else { return value }
        let pressure = reading?.memoryPressure == nil ? "unavailable" : pressureName.lowercased()
        return "\(value), memory pressure \(pressure)"
    }

    private var pressureName: String {
        switch reading?.memoryPressure {
        case .normal: "Normal"
        case .elevated: "Elevated"
        case .critical: "Critical"
        case nil: "—"
        }
    }

    private func pressureColor(_ pressure: PerformanceMemoryPressure?) -> Color {
        switch pressure {
        case .elevated: tint
        case .critical: theme.appearance == .light ? Color(red: 0.67, green: 0.12, blue: 0.12) : .red
        case .normal, nil: theme.color(.secondary)
        }
    }

    private func gigabytes(_ bytes: UInt64) -> String {
        (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(0...1)))
    }
}

private struct PerformanceTrend: View {
    let metric: PerformanceMetric
    let samples: [PerformanceSample]
    let tint: Color
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for level in [0.0, 0.5, 1.0] {
                let y = (size.height - 1) * level + 0.5
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(theme.color(.ink).opacity(0.09)), lineWidth: 1)
            guard let end = samples.last?.uptime else { return }
            var trace = Path()
            var fill = Path()
            var previous: CGPoint?
            for sample in samples {
                guard let fraction = sample.fraction(for: metric) else {
                    previous = nil
                    continue
                }
                let elapsed = (end - sample.uptime) / PerformanceSample.historySeconds
                let point = CGPoint(x: (1 - elapsed) * (size.width - 2) + 1, y: (1 - fraction) * (size.height - 2) + 1)
                if let previous {
                    trace.addLine(to: point)
                    fill.addLines([
                        previous, point, CGPoint(x: point.x, y: size.height), CGPoint(x: previous.x, y: size.height),
                    ])
                    fill.closeSubpath()
                } else {
                    trace.move(to: point)
                }
                previous = point
            }
            context.fill(fill, with: .color(tint.opacity(0.13)))
            context.stroke(trace, with: .color(tint), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            if let previous {
                let dot = CGRect(x: previous.x - 1, y: previous.y - 1, width: 2, height: 2)
                context.fill(Path(ellipseIn: dot), with: .color(tint))
            }
        }
        .accessibilityLabel("\(metric.title) over the last 60 seconds")
        .accessibilityValue(percent(samples.last?.fraction(for: metric)))
    }
}

private struct ProcessRank: View {
    let process: PerformanceProcess
    let compact: Bool

    var body: some View {
        let layout =
            compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 3))
        layout {
            Text(process.name)
                .foregroundStyle(.themeSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .monospacedDigit()
                .fixedSize()
        }
        .themeFont(.body, size: compact ? 9 : 10, weight: .medium)
        .lineLimit(1)
        .padding(.horizontal, compact ? 0 : 6)
        .padding(.vertical, compact ? 0 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePlatter(compact ? 0 : 0.065, in: RoundedRectangle(cornerRadius: 6))
        .help("\(process.name) · \(value)")
        .accessibilityElement(children: .combine)
    }

    private var value: String {
        switch process.value {
        case .cpu(let fraction): percent(fraction)
        case .memory(let bytes): ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
        }
    }
}

private func percent(_ fraction: Double?) -> String {
    fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
}

extension PerformanceMetric {
    fileprivate func readingStatus(sampleCount: Int) -> String {
        sampleCount == 0 || (self == .cpu && sampleCount == 1) ? "Sampling…" : "Unavailable"
    }

    fileprivate var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .gpu: "display"
        }
    }

    fileprivate func tint(in theme: Theme) -> Color {
        let index = Self.allCases.firstIndex(of: self) ?? 0
        if let series = theme.colors.series, series.indices.contains(index) {
            return series[index].color
        }
        return switch (self, theme.appearance) {
        case (.cpu, .light): Color(red: 0.13, green: 0.35, blue: 0.66)
        case (.memory, .light): Color(red: 0.57, green: 0.33, blue: 0.06)
        case (.gpu, .light): Color(red: 0.05, green: 0.42, blue: 0.32)
        case (.cpu, _): Color(red: 0.61, green: 0.75, blue: 1)
        case (.memory, _): Color(red: 1, green: 0.87, blue: 0.57)
        case (.gpu, _): Color(red: 0.54, green: 0.89, blue: 0.78)
        }
    }
}
