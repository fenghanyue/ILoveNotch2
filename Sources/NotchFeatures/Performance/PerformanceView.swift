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
            let layout = PerformanceLayout(fitting: proxy.size, showsLimitedNote: showsLimitedNote)
            VStack(spacing: layout.sectionSpacing) {
                HStack(spacing: layout.cardSpacing) {
                    ForEach(PerformanceMetric.allCases) { item in
                        meter(item, layout: layout)
                    }
                }
                if layout.compact {
                    compactDetails(layout: layout)
                } else {
                    processSection(layout: layout)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .onAppear { feature.panelAppeared() }
        .onDisappear { feature.panelDisappeared() }
    }

    private var showsLimitedNote: Bool {
        if case .ready(let cpu, let memory, let limited) = feature.rankings, limited {
            let rows = rankingMetric == .cpu ? cpu : memory
            return rows.map { !$0.isEmpty } ?? false
        }
        return false
    }

    @ViewBuilder
    private func meter(_ item: PerformanceMetric, layout: PerformanceLayout) -> some View {
        let selected = item == (layout.compact && !showsRankings ? metric : rankingMetric)
        let card = PerformanceCard(metric: item, samples: feature.samples, layout: layout, selected: selected)
        if item == .gpu && !layout.compact {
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
            .accessibilityHint(layout.compact ? "Selects this metric" : "Shows its top processes")
        }
    }

    private func compactDetails(layout: PerformanceLayout) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                detailButton("Trend", showsRank: false, height: layout.compactButtonHeight)
                detailButton("Top 3", showsRank: true, height: layout.compactButtonHeight)
            }
            .padding(2)
            .themePlatter(0.07, in: RoundedRectangle(cornerRadius: 7))
            if showsRankings {
                rankings(layout: layout)
            } else if feature.samples.last?.fraction(for: metric) != nil {
                PerformanceTrend(metric: metric, samples: feature.samples, tint: metric.tint(in: theme))
                    .frame(height: layout.trendHeight)
                Text("60s")
                    .themeFont(.numbers, size: 9)
                    .foregroundStyle(.themeSecondary)
            } else {
                rankStatus(metric.readingStatus(sampleCount: feature.samples.count), size: layout.processTextSize)
            }
            activityMonitor(compact: true, layout: layout)
        }
        .frame(height: layout.detailHeight)
    }

    private func processSection(layout: PerformanceLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.processHeaderGap) {
            HStack(spacing: 6) {
                Text("Top \(rankingMetric.title) processes")
                    .themeFont(.body, size: layout.processTitleSize, weight: .semibold)
                Spacer(minLength: 0)
                activityMonitor(compact: false, layout: layout)
            }
            .frame(height: layout.processHeaderHeight)
            rankings(layout: layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func detailButton(_ title: String, showsRank: Bool, height: CGFloat) -> some View {
        let selected = showsRankings == showsRank
        return Button(title) {
            showsRankings = showsRank
        }
        .buttonStyle(.plain)
        .themeFont(.body, size: 10, weight: .semibold)
        .themeSelectionInk(selected)
        .padding(.horizontal, 5)
        .frame(height: height)
        .background {
            if selected { SelectionMark(in: RoundedRectangle(cornerRadius: 5)) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func rankings(layout: PerformanceLayout) -> some View {
        switch feature.rankings {
        case .collecting:
            rankStatus("Sampling processes…", size: layout.processTextSize)
        case .unavailable:
            rankStatus("Process data unavailable", size: layout.processTextSize)
        case .ready(let cpu, let memory, let limited):
            if let rows = rankingMetric == .cpu ? cpu : memory {
                if rows.isEmpty {
                    rankStatus(
                        limited ? "No accessible processes" : "No active processes", size: layout.processTextSize)
                } else {
                    let visible = Array(rows.prefix(layout.processLimit))
                    let topValue = max(visible.first?.numericValue ?? 0, 0.0001)
                    let tint = rankingMetric.tint(in: theme)
                    VStack(alignment: .leading, spacing: 2) {
                        switch layout.processStyle {
                        case .compactStrip:
                            HStack(spacing: 4) {
                                ForEach(Array(visible.enumerated()), id: \.element.id) { index, process in
                                    ProcessRank(
                                        process: process, rank: index + 1,
                                        ratio: processRatio(process, topValue: topValue), tint: tint, layout: layout)
                                }
                            }
                        case .horizontalRow:
                            HStack(spacing: 6) {
                                ForEach(Array(visible.enumerated()), id: \.element.id) { index, process in
                                    ProcessRank(
                                        process: process, rank: index + 1,
                                        ratio: processRatio(process, topValue: topValue), tint: tint, layout: layout)
                                }
                            }
                        case .verticalList:
                            VStack(spacing: layout.processRowGap) {
                                ForEach(Array(visible.enumerated()), id: \.element.id) { index, process in
                                    ProcessRank(
                                        process: process, rank: index + 1,
                                        ratio: processRatio(process, topValue: topValue), tint: tint, layout: layout)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                        if limited {
                            Text("Accessible processes only")
                                .themeFont(.body, size: 8.5)
                                .foregroundStyle(.themeSecondary)
                                .frame(height: 12, alignment: .leading)
                        }
                    }
                    .frame(
                        maxWidth: .infinity, maxHeight: layout.processStyle == .verticalList ? .infinity : nil,
                        alignment: .topLeading
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Top \(rankingMetric.title) processes")
                }
            } else {
                rankStatus("Sampling CPU…", size: layout.processTextSize)
            }
        }
    }

    private func processRatio(_ process: PerformanceProcess, topValue: Double) -> Double {
        min(1, max(0.06, process.numericValue / topValue))
    }

    private func rankStatus(_ title: String, size: CGFloat) -> some View {
        Text(title)
            .themeFont(.body, size: size, weight: .medium)
            .foregroundStyle(.themeSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityMonitor(compact: Bool, layout: PerformanceLayout) -> some View {
        Button {
            let workspace = NSWorkspace.shared
            let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
            if let url { workspace.open(url) }
        } label: {
            HStack(spacing: 3) {
                if !compact { Text("Open Activity Monitor") }
                ThemeSymbol("arrow.up.right")
            }
            .themeFont(.body, size: max(9.5, layout.processTitleSize - 1), weight: .medium)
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
    let layout: PerformanceLayout
    let selected: Bool
    @Environment(\.theme) private var theme

    private var reading: PerformanceSample? { samples.last }
    private var fraction: Double? { reading?.fraction(for: metric) }
    private var tint: Color { metric.tint(in: theme) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: layout.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: layout.innerGap) {
            HStack(spacing: layout.compact ? 3 : 5) {
                if !layout.compact || metric != .memory || layout.showFullMemoryTitle {
                    ThemeSymbol(metric.symbol)
                        .foregroundStyle(tint)
                }
                Text(layout.compact && metric == .memory && !layout.showFullMemoryTitle ? "RAM" : metric.title)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if layout.compact || metric == .memory {
                    Text(value)
                        .themeFont(.numbers, size: layout.valueSize, weight: .semibold)
                        .monospacedDigit()
                        .minimumScaleFactor(0.68)
                }
            }
            .themeFont(.body, size: layout.titleSize, weight: .semibold)
            .lineLimit(1)

            if layout.compact {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    bar(height: layout.barHeight)
                    if !layout.showCompactFooter, metric == .memory,
                        let pressure = reading?.memoryPressure, pressure != .normal
                    {
                        Text(pressure == .critical ? "Critical" : "High")
                            .themeFont(.body, size: 8.5, weight: .semibold)
                            .foregroundStyle(pressureColor(pressure))
                    }
                }
                .frame(height: max(10, layout.barHeight + 6))
                if layout.showCompactFooter {
                    Spacer(minLength: 0)
                    footer
                }
            } else {
                if layout.stackedCardBody {
                    VStack(spacing: 5) {
                        ring
                        trendBlock
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: layout.ringTrendGap) {
                        ring
                        trendBlock
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                footer
            }
        }
        .padding(.horizontal, layout.cardPaddingX)
        .padding(.vertical, layout.cardPaddingY)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: layout.cardHeight)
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

    private func bar(height: CGFloat) -> some View {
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
        .frame(height: height)
    }

    private var ring: some View {
        ZStack {
            Circle().strokeBorder(.themeInk.opacity(0.12), lineWidth: layout.ringLineWidth)
            if let fraction {
                Circle().trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: layout.ringLineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(layout.ringLineWidth / 2)
            }
            Text(percent(fraction))
                .themeFont(.numbers, size: layout.ringFontSize, weight: .bold, design: .rounded)
                .monospacedDigit()
                .minimumScaleFactor(0.72)
                .lineLimit(1)
        }
        .frame(width: layout.ringSize, height: layout.ringSize)
    }

    private var trendBlock: some View {
        VStack(spacing: 3) {
            PerformanceTrend(metric: metric, samples: samples, tint: tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 2) {
                Text("60s ago")
                Spacer(minLength: 0)
                Text("Now")
            }
            .themeFont(.body, size: layout.axisSize)
            .foregroundStyle(.themeSecondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .themeFont(.body, size: layout.footerSize, weight: .medium)
        .foregroundStyle(.themeSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var value: String {
        guard metric == .memory else { return percent(fraction) }
        guard let used = reading?.memoryUsed, let total = reading?.memoryTotal else { return "—" }
        let usedGB = gigabytes(used)
        return layout.showFullMemoryTotal ? "\(usedGB) / \(gigabytes(total)) GB" : "\(usedGB) GB"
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
    let rank: Int
    let ratio: Double
    let tint: Color
    let layout: PerformanceLayout
    @Environment(\.theme) private var theme

    var body: some View {
        rowContent
            .lineLimit(1)
            .help("\(process.name) · \(value)")
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var rowContent: some View {
        switch layout.processStyle {
        case .compactStrip:
            VStack(alignment: .leading, spacing: 0) {
                Text(process.name)
                    .foregroundStyle(.themeSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(value)
                    .monospacedDigit()
                    .fixedSize()
            }
            .themeFont(.body, size: 9, weight: .medium)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .horizontalRow:
            let shape = RoundedRectangle(cornerRadius: layout.richHorizontalCards ? 7 : 6, style: .continuous)
            if layout.richHorizontalCards {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(process.name)
                            .foregroundStyle(.themeSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(value)
                            .themeFont(.numbers, size: layout.processTextSize, weight: .semibold)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.themeInk.opacity(0.1))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [tint.opacity(0.55), tint], startPoint: .leading, endPoint: .trailing)
                                )
                                .frame(width: proxy.size.width * ratio)
                        }
                    }
                    .frame(height: 3)
                }
                .themeFont(.body, size: layout.processTextSize, weight: .medium)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: layout.processRowHeight)
                .themePlatter(0.065, in: shape)
            } else {
                HStack(spacing: 3) {
                    Text(process.name)
                        .foregroundStyle(.themeSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(value)
                        .monospacedDigit()
                        .fixedSize()
                }
                .themeFont(.body, size: layout.processTextSize, weight: .medium)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: layout.processRowHeight)
                .themePlatter(0.065, in: shape)
            }
        case .verticalList:
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            let fillOpacity = theme.appearance == .light ? 0.16 : 0.17
            HStack(spacing: 8) {
                Text("\(rank)")
                    .themeFont(.numbers, size: max(9, layout.processTextSize - 1.5), weight: .medium)
                    .foregroundStyle(.themeSecondary)
                    .monospacedDigit()
                    .frame(minWidth: 12, alignment: .leading)
                Text(process.name)
                    .foregroundStyle(.themeInk.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(value)
                    .themeFont(.numbers, size: layout.processTextSize, weight: .semibold)
                    .foregroundStyle(rank == 1 ? tint : theme.color(.ink))
                    .monospacedDigit()
                    .fixedSize()
            }
            .themeFont(.body, size: layout.processTextSize, weight: .medium)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: layout.processRowHeight)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Color.clear
                        LinearGradient(
                            colors: [tint.opacity(fillOpacity), tint.opacity(0.04)],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * ratio)
                    }
                }
                .clipShape(shape)
            }
            .themePlatter(0.055, in: shape)
        }
    }

    private var value: String {
        switch process.value {
        case .cpu(let fraction): percent(fraction)
        case .memory(let bytes): ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
        }
    }
}

/// Adaptive layout metrics for the Performance tab.
///
/// Scales metric cards, circular gauges, 60-second trend charts, typography, and the process
/// ranking area from the available content box so every expanded notch size fills cleanly down to
/// the bottom margin.
struct PerformanceLayout: Equatable, Sendable {
    enum ProcessStyle: Equatable, Sendable {
        case compactStrip
        case horizontalRow
        case verticalList
    }

    let compact: Bool
    let stackedCardBody: Bool
    let processStyle: ProcessStyle
    let richHorizontalCards: Bool
    let processLimit: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let cardSpacing: CGFloat
    let sectionSpacing: CGFloat
    let cardPaddingX: CGFloat
    let cardPaddingY: CGFloat
    let cardRadius: CGFloat
    let titleSize: CGFloat
    let valueSize: CGFloat
    let footerSize: CGFloat
    let axisSize: CGFloat
    let innerGap: CGFloat
    let ringTrendGap: CGFloat
    let ringSize: CGFloat
    let ringLineWidth: CGFloat
    let ringFontSize: CGFloat
    let trendHeight: CGFloat
    let showCompactFooter: Bool
    let showFullMemoryTitle: Bool
    let showFullMemoryTotal: Bool
    let barHeight: CGFloat
    let detailHeight: CGFloat
    let compactButtonHeight: CGFloat
    let processHeaderHeight: CGFloat
    let processHeaderGap: CGFloat
    let processRowHeight: CGFloat
    let processRowGap: CGFloat
    let processTitleSize: CGFloat
    let processTextSize: CGFloat
    let processSectionHeight: CGFloat
    let limitedNoteHeight: CGFloat

    /// Total vertical height consumed by the cards, section spacing, and detail or process area.
    var contentHeight: CGFloat {
        if compact {
            return cardHeight + sectionSpacing + detailHeight
        }
        return cardHeight + sectionSpacing + processSectionHeight
    }

    init(fitting size: CGSize, showsLimitedNote: Bool = false) {
        let width = max(280, size.width)
        let height = max(76, size.height)
        let regularMinHeight: CGFloat = showsLimitedNote ? 146 : 134
        let compact = height < regularMinHeight
        self.compact = compact

        let widthProgress = Self.progress(width, from: 350, to: 656)
        let heightProgress = Self.progress(height, from: 134, to: 382)
        let scale = Self.progress(min(width / 396, height / 192), from: 0.85, to: 1.65)

        if compact {
            let compactProgress = Self.progress(height, from: 102, to: regularMinHeight - 1)
            let cardSpacing = Self.lerp(5, 8, widthProgress).rounded()
            let sectionSpacing = Self.lerp(6, 7, compactProgress).rounded()
            let detailHeight = Self.lerp(33, 42, compactProgress).rounded()
            let cardHeight = max(42, height - detailHeight - sectionSpacing)
            let cardWidth = (width - cardSpacing * 2) / 3
            let trendHeight = max(20, detailHeight - 10)

            stackedCardBody = false
            processStyle = .compactStrip
            richHorizontalCards = false
            processLimit = 3
            self.cardWidth = cardWidth
            self.cardHeight = cardHeight
            self.cardSpacing = cardSpacing
            self.sectionSpacing = sectionSpacing
            cardPaddingX = cardWidth >= 165 ? 9 : 7
            cardPaddingY = cardHeight >= 60 ? 7 : 5
            cardRadius = 10
            titleSize = cardWidth >= 170 ? 11.5 : 10.5
            valueSize = cardWidth >= 170 ? 11.5 : 10.5
            footerSize = 9
            axisSize = 8.5
            innerGap = 4
            ringTrendGap = 6
            ringSize = 0
            ringLineWidth = 4
            ringFontSize = 11
            self.trendHeight = trendHeight
            showCompactFooter = cardHeight >= 58
            showFullMemoryTitle = cardWidth >= 148
            showFullMemoryTotal = cardWidth >= 172
            barHeight = cardHeight >= 60 ? 4.5 : 3.5
            self.detailHeight = detailHeight
            compactButtonHeight = min(24, max(19, detailHeight - 10))
            processHeaderHeight = 0
            processHeaderGap = 0
            processRowHeight = detailHeight
            processRowGap = 0
            processTitleSize = 10
            processTextSize = 9
            processSectionHeight = detailHeight
            limitedNoteHeight = 0
            return
        }

        let cardSpacing = Self.lerp(6, 10, widthProgress).rounded()
        let cardWidth = (width - cardSpacing * 2) / 3
        let sectionSpacing = Self.lerp(6, 12, heightProgress).rounded()
        let limitedReserve: CGFloat = showsLimitedNote ? 14 : 0
        let processHeaderHeight = Self.lerp(15, 18, scale).rounded()
        let processHeaderGap = Self.lerp(4, 8, heightProgress).rounded()

        let isVerticalList = height >= 212
        let processStyle: ProcessStyle
        let richHorizontalCards: Bool
        let processLimit: Int
        let processRowHeight: CGFloat
        let processRowGap: CGFloat
        let cardHeight: CGFloat
        let processSectionHeight: CGFloat

        if !isVerticalList {
            processStyle = .horizontalRow
            processLimit = 3
            richHorizontalCards = height >= 176
            if richHorizontalCards {
                processRowHeight = Self.lerp(34, 42, Self.progress(height, from: 176, to: 211)).rounded()
            } else {
                processRowHeight = Self.lerp(24, 28, Self.progress(height, from: 134, to: 175)).rounded()
            }
            processRowGap = 0
            processSectionHeight = processHeaderHeight + processHeaderGap + processRowHeight + limitedReserve
            cardHeight = max(82, height - sectionSpacing - processSectionHeight)
        } else {
            processStyle = .verticalList
            richHorizontalCards = false
            let narrowCard = cardWidth < 138
            let tallProgress = Self.progress(height, from: 212, to: 414)
            let minCardHeight: CGFloat = narrowCard ? 136 : 118
            let maxCardHeight: CGFloat = narrowCard ? 186 : 184
            let idealCardHeight = Self.lerp(minCardHeight, maxCardHeight, tallProgress).rounded()
            let minListArea = processHeaderHeight + processHeaderGap + 3 * 19 + 2 * 3 + limitedReserve
            let maxCardForList = max(104, height - sectionSpacing - minListArea)
            cardHeight = Self.clamp(idealCardHeight, min: 104, max: maxCardForList)
            processSectionHeight = height - sectionSpacing - cardHeight

            let listInner = max(20, processSectionHeight - processHeaderHeight - processHeaderGap - limitedReserve)
            processRowGap = 3
            let minRowHeight = Self.lerp(19, 20.5, tallProgress)
            let fittedRows = Int(((listInner + processRowGap) / (minRowHeight + processRowGap)).rounded(.down))
            processLimit = min(PerformanceSampler.maxRankedProcesses, max(3, fittedRows))
            let computedRow = (listInner - processRowGap * CGFloat(processLimit - 1)) / CGFloat(processLimit)
            processRowHeight = min(28, max(16, computedRow))
        }

        let stackedCardBody = cardWidth < 138 && cardHeight >= 134
        let cardPaddingX = Self.lerp(7, 11, widthProgress).rounded()
        let cardPaddingY = Self.lerp(6, 10, heightProgress).rounded()
        let cardRadius = Self.lerp(11, 14, scale).rounded()
        let titleSize = Self.roundHalf(Self.lerp(11, 13.5, scale))
        let valueSize = Self.roundHalf(Self.lerp(10, 12.5, scale))
        let footerSize = Self.roundHalf(Self.lerp(8.5, 10.5, scale))
        let axisSize = Self.roundHalf(Self.lerp(8, 9.5, scale))
        let innerGap = Self.lerp(4, 7, heightProgress).rounded()
        let ringTrendGap = Self.lerp(6, 10, Self.progress(cardWidth, from: 112, to: 212)).rounded()

        let headerRowHeight = titleSize + 4
        let footerRowHeight = footerSize + 3
        let bodyHeight = max(32, cardHeight - cardPaddingY * 2 - headerRowHeight - footerRowHeight - innerGap * 2)
        let innerWidth = max(64, cardWidth - cardPaddingX * 2)

        let ringSize: CGFloat
        let ringLineWidth: CGFloat
        let ringFontSize: CGFloat
        let trendHeight: CGFloat
        if stackedCardBody {
            let stackGap: CGFloat = 5
            ringSize = Self.clamp(min(innerWidth * 0.56, (bodyHeight - stackGap) * 0.47), min: 38, max: 64).rounded()
            ringLineWidth = ringSize >= 56 ? 5.5 : 4.5
            ringFontSize = Self.roundHalf(Self.clamp(ringSize * 0.27, min: 11, max: 16.5))
            trendHeight = max(22, (bodyHeight - ringSize - stackGap - (axisSize + 3)).rounded())
        } else {
            let maxRingByWidth = (innerWidth - ringTrendGap) * 0.43
            let maxRingByHeight = bodyHeight - 2
            ringSize = Self.clamp(min(maxRingByWidth, maxRingByHeight), min: 34, max: 78).rounded()
            ringLineWidth = ringSize >= 64 ? 6 : ringSize >= 46 ? 5 : 4
            ringFontSize = Self.roundHalf(Self.clamp(ringSize * 0.255, min: 10.5, max: 18.5))
            trendHeight = max(24, (bodyHeight - (axisSize + 4)).rounded())
        }

        self.stackedCardBody = stackedCardBody
        self.processStyle = processStyle
        self.richHorizontalCards = richHorizontalCards
        self.processLimit = processLimit
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.cardSpacing = cardSpacing
        self.sectionSpacing = sectionSpacing
        self.cardPaddingX = cardPaddingX
        self.cardPaddingY = cardPaddingY
        self.cardRadius = cardRadius
        self.titleSize = titleSize
        self.valueSize = valueSize
        self.footerSize = footerSize
        self.axisSize = axisSize
        self.innerGap = innerGap
        self.ringTrendGap = ringTrendGap
        self.ringSize = ringSize
        self.ringLineWidth = ringLineWidth
        self.ringFontSize = ringFontSize
        self.trendHeight = trendHeight
        showCompactFooter = false
        showFullMemoryTitle = true
        showFullMemoryTotal = cardWidth >= 132
        barHeight = 4
        detailHeight = processSectionHeight
        compactButtonHeight = 19
        self.processHeaderHeight = processHeaderHeight
        self.processHeaderGap = processHeaderGap
        self.processRowHeight = processRowHeight
        self.processRowGap = processRowGap
        processTitleSize = Self.roundHalf(Self.lerp(10.5, 12.5, scale))
        processTextSize = Self.roundHalf(Self.lerp(9.5, 11.5, scale))
        self.processSectionHeight = processSectionHeight
        limitedNoteHeight = limitedReserve
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func progress(_ value: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        guard end > start else { return 0 }
        return clamp((value - start) / (end - start), min: 0, max: 1)
    }

    private static func lerp(_ start: CGFloat, _ end: CGFloat, _ amount: CGFloat) -> CGFloat {
        start + (end - start) * amount
    }

    private static func roundHalf(_ value: CGFloat) -> CGFloat {
        (value * 2).rounded() / 2
    }
}

private func percent(_ fraction: Double?) -> String {
    fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
}

extension PerformanceProcess {
    fileprivate var numericValue: Double {
        switch value {
        case .cpu(let fraction): fraction
        case .memory(let bytes): Double(bytes)
        }
    }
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
