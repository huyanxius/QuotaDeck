import SwiftUI

enum DashboardTab: String, CaseIterable {
    case overview = "总览"
    case analytics = "统计"
    case antigravity = "AGY"
    case codex = "Codex"
    case claude = "Claude"
}

private enum TrendMetric: String, CaseIterable {
    case cost = "$"
    case tokens = "Tok"
}

private enum UsageRange: String, CaseIterable {
    case today = "今日"
    case days7 = "7天"
    case days30 = "30天"
    case all = "全部"
}

private struct ChartBucket: Identifiable {
    let id: String
    let label: String
    let detailTitle: String
    let agyCost: Double
    let codexCost: Double
    let claudeCost: Double
    let agyTokens: Int64
    let codexTokens: Int64
    let claudeTokens: Int64

    var totalCost: Double { agyCost + codexCost + claudeCost }
    var totalTokens: Int64 { agyTokens + codexTokens + claudeTokens }
}

struct MenuBarDashboardView: View {
    @ObservedObject var coordinator: TelemetryCoordinator
    @Binding var displayMode: MenuBarDisplayMode
    var isStandaloneWindow: Bool = false
    var isNotchCrowded: Bool = false
    var onOpenStandaloneWindow: (() -> Void)? = nil

    @State private var selectedTab: DashboardTab
    @State private var trendMetric: TrendMetric = .cost
    @State private var usageRange: UsageRange = .days30
    @State private var hoveredProvider: ProviderKind? = nil
    @State private var pinnedProvider: ProviderKind? = nil
    @State private var hoveredAgyAccountId: String? = nil
    @State private var hoveredChartId: String? = nil
    @State private var hoveredMonthId: String? = nil
    @State private var hoveredHeatDayKey: String? = nil

    init(
        coordinator: TelemetryCoordinator,
        displayMode: Binding<MenuBarDisplayMode>,
        isStandaloneWindow: Bool = false,
        isNotchCrowded: Bool = false,
        initialTab: DashboardTab = .overview,
        onOpenStandaloneWindow: (() -> Void)? = nil
    ) {
        self.coordinator = coordinator
        self._displayMode = displayMode
        self.isStandaloneWindow = isStandaloneWindow
        self.isNotchCrowded = isNotchCrowded
        self.onOpenStandaloneWindow = onOpenStandaloneWindow
        self._selectedTab = State(initialValue: initialTab)
    }

    private var telemetry: DesktopTelemetry { coordinator.telemetry }
    private var hPad: CGFloat { isStandaloneWindow ? 24 : 18 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topHeader
            tabPillBar
                .padding(.horizontal, hPad)
                .padding(.bottom, 14)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .overview:
                        overviewStage
                    case .analytics:
                        analyticsStage
                    case .antigravity:
                        antigravityStage
                    case .codex:
                        providerDetailStage(telemetry.codex)
                    case .claude:
                        providerDetailStage(telemetry.claude)
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.bottom, 18)
            }
            .frame(maxHeight: isStandaloneWindow ? .infinity : 570)

            if isStandaloneWindow && isNotchCrowded {
                HStack(spacing: 8) {
                    Circle()
                        .fill(DeckPalette.accent)
                        .frame(width: 5, height: 5)
                    Text("菜单栏较满，顶栏圆环暂被刘海遮挡，按 ⌘ 拖动或关闭冗余图标即可露出")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkSecondary)
                }
                .padding(.horizontal, hPad)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DeckPalette.surface)
            }

            Divider().overlay(DeckPalette.hairline)
            footerBar
        }
        .background(DeckPalette.canvas)
    }

    // MARK: - Header & Google M3 Segmented Pill Tabs

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Quota Deck")
                .font(DeckFont.sans(17, weight: .semibold))
                .foregroundStyle(DeckPalette.ink)

            if coordinator.isIndexingHistory {
                Text("正在索引多月历史…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DeckPalette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DeckPalette.accentContainer))
            }

            Spacer()

            Button {
                Task { await coordinator.refresh(fullHistory: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(coordinator.isRefreshing ? DeckPalette.accent : DeckPalette.inkSecondary)
                    .rotationEffect(.degrees(coordinator.isRefreshing ? 360 : 0))
                    .animation(
                        coordinator.isRefreshing
                            ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                            : .default,
                        value: coordinator.isRefreshing
                    )
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DeckPalette.surface))
            }
            .buttonStyle(.plain)
            .disabled(coordinator.isRefreshing)
            .help("每 30 秒自动刷新 · 点击立即同步")
        }
        .padding(.horizontal, hPad)
        .padding(.top, isStandaloneWindow ? 34 : 14)
        .padding(.bottom, 12)
    }

    private var tabPillBar: some View {
        HStack(spacing: 4) {
            ForEach(DashboardTab.allCases, id: \.self) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selectedTab = tab
                        hoveredProvider = nil
                        hoveredAgyAccountId = nil
                        hoveredChartId = nil
                        hoveredHeatDayKey = nil
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(DeckFont.sans(12, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? DeckPalette.ink : DeckPalette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(active ? DeckPalette.surfaceElevated : Color.clear)
                                .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 3, y: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(DeckPalette.surface))
    }

    // MARK: - Tab 1: Overview Stage (Hero 电子牌 + Flat 3-Provider Table + Multi-Range Usage Card)

    private var overviewStage: some View {
        let now = Date()
        let tightest = telemetry.tightestWindow(at: now)
        let fastest = telemetry.fastestBurnWindow(at: now)
        let focusKind = hoveredProvider ?? pinnedProvider ?? tightest?.provider ?? .antigravity
        let focusSnap = telemetry.snapshot(for: focusKind)
        let focusPrimary = focusSnap.primaryWindow
        let focusSecondary = focusSnap.secondaryWindow
        let focusPct = focusPrimary?.projectedRemainingPercent(at: now)
        let focus5hPct = focusSecondary?.projectedRemainingPercent(at: now)
        let focusReset = DeckFormat.resetSummary(
            date: focusPrimary?.resetsAt,
            estimatedReset: focusPrimary?.isProjectedReset(at: now) ?? false,
            remainingPercent: focusPct,
            now: now,
            includeCountdown: true
        )

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: isStandaloneWindow ? 26 : 18) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        let order = ProviderKind.allCases
                        let idx = order.firstIndex(of: focusKind) ?? 0
                        pinnedProvider = order[(idx + 1) % order.count]
                    }
                } label: {
                    PixelLedDialView(
                        weeklyPercent: focusPct,
                        fiveHourPercent: focus5hPct,
                        tag: focusKind.shortName,
                        estimated: focusPrimary?.isProjectedReset(at: now) ?? false,
                        size: isStandaloneWindow ? 150 : 136,
                        interactive: true
                    )
                }
                .buttonStyle(.plain)
                .help("点击电子牌切换监控端，悬停下方任意行可实时预览")

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(focusSnap.kind.displayName)
                                .font(DeckFont.sans(14.5, weight: .semibold))
                                .foregroundStyle(DeckPalette.ink)
                            if !focusSnap.tierLabel.isEmpty {
                                Text(focusSnap.tierLabel)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(DeckPalette.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(DeckPalette.accentContainer))
                            }
                        }

                        let resetCopy = (focusReset == "已重置" || focusReset == "满额" || focusReset == "--")
                            ? "周窗口 \(focusReset)"
                            : "\(focusReset)后周重置"
                        Text(resetCopy)
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(DeckFormat.usd(telemetry.totalTodayEstimatedUsd))
                                .font(DeckFont.sans(isStandaloneWindow ? 32 : 28, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DeckPalette.ink)
                                .tracking(-0.6)
                            Text("今日")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DeckPalette.inkMuted)
                        }

                        Text("\(DeckFormat.compactTokens(telemetry.totalTodayTokens)) tokens")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    }

                    if let fastest {
                        let ahead = Int(round(fastest.paceAheadPercent))
                        Text("烧最快 \(fastest.provider.shortName) · 超前 \(ahead)%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.warn)
                            .lineLimit(1)
                    } else if let tightest {
                        Text("最吃紧 \(tightest.provider.shortName) · 周剩 \(DeckFormat.percent(tightest.remainingPercent))")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.accent)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 2)

            // Flat Google Three-Provider Quota Table (single tonal layer on active/hovered row only)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("三端额度")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DeckPalette.inkMuted)
                    Spacer()
                    Text("周余量")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 50, alignment: .trailing)
                    Text("重置倒计时")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 112, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

                ForEach(telemetry.allProviders, id: \.kind) { snap in
                    providerFlatRow(snap: snap, now: now, isHighlighted: focusKind == snap.kind)
                }
            }

            // Multi-Range Interactive Usage Card (今日24h / 7天 / 30天 / 全部)
            multiRangeUsageCard(now: now)
        }
    }

    private func providerFlatRow(snap: ProviderSnapshot, now: Date, isHighlighted: Bool) -> some View {
        let primary = snap.primaryWindow
        let secondary = snap.secondaryWindow
        let pct = primary?.projectedRemainingPercent(at: now)
        let isReset = primary?.isProjectedReset(at: now) ?? false
        let elapsed = DeckFormat.elapsedDays(
            resetsAt: primary?.resetsAt,
            estimatedReset: isReset,
            now: now,
            windowSeconds: primary?.windowDurationSeconds ?? 7 * 86_400
        )
        let isSoon = primary?.resetsAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
        let resetStr = DeckFormat.resetSummary(
            date: primary?.resetsAt,
            estimatedReset: isReset,
            remainingPercent: pct,
            now: now,
            includeCountdown: true
        )

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                switch snap.kind {
                case .antigravity: selectedTab = .antigravity
                case .codex: selectedTab = .codex
                case .claude: selectedTab = .claude
                }
            }
        } label: {
            HStack(spacing: 12) {
                MiniQuotaRing(remainingPercent: pct, isActive: isHighlighted, size: 22, lineWidth: 2.5)

                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.kind.displayName)
                        .font(DeckFont.sans(13.5, weight: .medium))
                        .foregroundStyle(DeckPalette.ink)
                    if let sec = secondary {
                        let sp = sec.projectedRemainingPercent(at: now)
                        Text("\(sec.label) \(DeckFormat.percent(sp, estimated: sec.isProjectedReset(at: now)))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    } else if snap.todayUsage.estimatedApiCostUsd > 0 {
                        Text("今日 \(DeckFormat.usd(snap.todayUsage.estimatedApiCostUsd))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    } else {
                        Text(snap.sourceLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                }

                Spacer(minLength: 4)

                if let pct {
                    Text(DeckFormat.percent(pct, estimated: isReset))
                        .font(DeckFont.sans(14.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                        .frame(width: 50, alignment: .trailing)
                } else {
                    Text("--")
                        .font(DeckFont.sans(14))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 50, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)
                    Text(resetStr)
                        .font(.system(size: 12, weight: isSoon ? .medium : .regular).monospacedDigit())
                        .foregroundStyle(isReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                        .frame(width: 58, alignment: .trailing)
                }
                .frame(width: 112, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isHighlighted ? DeckPalette.surface : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                hoveredProvider = hovering ? snap.kind : nil
            }
        }
    }

    // MARK: - Multi-Range Interactive Stacked Capsule Chart

    private func bucketsForCurrentRange(now: Date) -> [ChartBucket] {
        switch usageRange {
        case .today:
            let hrs = telemetry.todayHourly.isEmpty
                ? (0..<24).map { HourlyUsagePoint(hour: $0) }
                : telemetry.todayHourly
            return hrs.map { pt in
                ChartBucket(
                    id: "h-\(pt.hour)",
                    label: pt.hour % 4 == 0 ? String(format: "%02d", pt.hour) : "",
                    detailTitle: String(format: "今日 %02d:00–%02d:59", pt.hour, pt.hour),
                    agyCost: pt.agyCostUsd,
                    codexCost: pt.codexCostUsd,
                    claudeCost: pt.claudeCostUsd,
                    agyTokens: pt.agyTokens,
                    codexTokens: pt.codexTokens,
                    claudeTokens: pt.claudeTokens
                )
            }
        case .days7:
            return telemetry.dailySeries(days: 7, now: now).map { pt in
                ChartBucket(
                    id: pt.dayKey,
                    label: pt.label,
                    detailTitle: pt.dayKey,
                    agyCost: pt.agyCostUsd,
                    codexCost: pt.codexCostUsd,
                    claudeCost: pt.claudeCostUsd,
                    agyTokens: pt.agyTokens,
                    codexTokens: pt.codexTokens,
                    claudeTokens: pt.claudeTokens
                )
            }
        case .days30:
            let series = telemetry.dailySeries(days: 30, now: now)
            return series.enumerated().map { idx, pt in
                let showLabel = (idx == 0 || idx == 9 || idx == 19 || idx == series.count - 1)
                return ChartBucket(
                    id: pt.dayKey,
                    label: showLabel ? pt.label : "",
                    detailTitle: pt.dayKey,
                    agyCost: pt.agyCostUsd,
                    codexCost: pt.codexCostUsd,
                    claudeCost: pt.claudeCostUsd,
                    agyTokens: pt.agyTokens,
                    codexTokens: pt.codexTokens,
                    claudeTokens: pt.claudeTokens
                )
            }
        case .all:
            return telemetry.monthlyRollup().map { m in
                ChartBucket(
                    id: m.monthKey,
                    label: m.label,
                    detailTitle: m.monthKey,
                    agyCost: m.agyCostUsd,
                    codexCost: m.codexCostUsd,
                    claudeCost: m.claudeCostUsd,
                    agyTokens: m.agyTokens,
                    codexTokens: m.codexTokens,
                    claudeTokens: m.claudeTokens
                )
            }
        }
    }

    private func multiRangeUsageCard(now: Date) -> some View {
        let buckets = bucketsForCurrentRange(now: now)
        let sumCost = buckets.reduce(0.0) { $0 + $1.totalCost }
        let sumTokens = buckets.reduce(Int64(0)) { $0 + $1.totalTokens }
        let peakBucket = buckets.max { a, b in
            trendMetric == .cost ? a.totalCost < b.totalCost : a.totalTokens < b.totalTokens
        }
        let hoveredBucket = hoveredChartId.flatMap { id in buckets.first(where: { $0.id == id }) }
        let maxVal: Double = {
            if trendMetric == .cost {
                return max(0.01, buckets.map(\.totalCost).max() ?? 0.01)
            }
            return max(1.0, Double(buckets.map(\.totalTokens).max() ?? 1))
        }()

        let isDense = buckets.count > 12
        let barW: CGFloat = isDense ? (isStandaloneWindow ? 9 : 6.5) : (buckets.count <= 8 ? 18 : 13)
        let barSpacing: CGFloat = isDense ? (isStandaloneWindow ? 4.5 : 3) : 10
        let chartH: CGFloat = isStandaloneWindow ? 92 : 72

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                // Lightweight borderless range selector (avoids nested pill-inside-card)
                HStack(spacing: 2) {
                    ForEach(UsageRange.allCases, id: \.self) { rng in
                        let active = usageRange == rng
                        Button(rng.rawValue) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                usageRange = rng
                                hoveredChartId = nil
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? DeckPalette.ink : DeckPalette.inkMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(active ? DeckPalette.surfaceElevated : Color.clear)
                                .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                        )
                    }
                }

                Spacer()

                // Compact $ / Tok switcher
                HStack(spacing: 2) {
                    ForEach(TrendMetric.allCases, id: \.self) { m in
                        let active = trendMetric == m
                        Button(m.rawValue) {
                            withAnimation(.easeOut(duration: 0.15)) {
                                trendMetric = m
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? DeckPalette.ink : DeckPalette.inkMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(active ? DeckPalette.surfaceElevated : Color.clear)
                                .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                        )
                    }
                }
            }

            // Summary KPIs OR Live Hovered Bar Detail Readout
            if let hb = hoveredBucket {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(DeckFormat.usd(hb.totalCost))
                                .font(DeckFont.sans(22, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DeckPalette.ink)
                            Text(DeckFormat.compactTokens(hb.totalTokens))
                                .font(DeckFont.sans(14, weight: .medium).monospacedDigit())
                                .foregroundStyle(DeckPalette.inkSecondary)
                        }
                        Text(hb.detailTitle)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.accent)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        let parts: [String] = [
                            hb.agyCost > 0.005 ? "AGY \(DeckFormat.usd(hb.agyCost))" : nil,
                            hb.codexCost > 0.005 ? "Codex \(DeckFormat.usd(hb.codexCost))" : nil,
                            hb.claudeCost > 0.005 ? "Claude \(DeckFormat.usd(hb.claudeCost))" : nil,
                        ].compactMap { $0 }
                        Text(parts.isEmpty ? "无消耗" : parts.joined(separator: " · "))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DeckFormat.usd(sumCost))
                            .font(DeckFont.sans(22, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DeckPalette.ink)
                        Text("\(usageRange.rawValue)等效费用")
                            .font(.system(size: 11))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(DeckFormat.compactTokens(sumTokens))
                            .font(DeckFont.sans(22, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DeckPalette.ink)
                        Text("Token")
                            .font(.system(size: 11))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }

                    Spacer()

                    if let peakBucket, (peakBucket.totalTokens > 0 || peakBucket.totalCost > 0) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(trendMetric == .cost ? DeckFormat.usd(peakBucket.totalCost) : DeckFormat.compactTokens(peakBucket.totalTokens))
                                .font(DeckFont.sans(15, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DeckPalette.ink)
                            Text("峰值 \(peakBucket.detailTitle.suffix(5))")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(DeckPalette.inkMuted)
                        }
                    }
                }
            }

            // Rounded Material 3 stacked capsule columns
            HStack(alignment: .bottom, spacing: barSpacing) {
                ForEach(buckets) { pt in
                    let agyVal = trendMetric == .cost ? pt.agyCost : Double(pt.agyTokens)
                    let codexVal = trendMetric == .cost ? pt.codexCost : Double(pt.codexTokens)
                    let claudeVal = trendMetric == .cost ? pt.claudeCost : Double(pt.claudeTokens)
                    let totalVal = agyVal + codexVal + claudeVal
                    let isDimmed = hoveredChartId != nil && hoveredChartId != pt.id

                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(DeckPalette.track)
                                .frame(width: barW, height: 3.5)

                            if totalVal > 0 {
                                let barH = max(6, CGFloat(totalVal / maxVal) * chartH)
                                VStack(spacing: 1) {
                                    if claudeVal > 0 {
                                        RoundedRectangle(cornerRadius: barW * 0.35, style: .continuous)
                                            .fill(DeckPalette.seriesClaude)
                                            .frame(width: barW, height: max(2.5, barH * CGFloat(claudeVal / totalVal)))
                                    }
                                    if codexVal > 0 {
                                        RoundedRectangle(cornerRadius: barW * 0.35, style: .continuous)
                                            .fill(DeckPalette.seriesCodex)
                                            .frame(width: barW, height: max(2.5, barH * CGFloat(codexVal / totalVal)))
                                    }
                                    if agyVal > 0 {
                                        RoundedRectangle(cornerRadius: barW * 0.35, style: .continuous)
                                            .fill(DeckPalette.accent)
                                            .frame(width: barW, height: max(2.5, barH * CGFloat(agyVal / totalVal)))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: chartH, alignment: .bottom)
                        .opacity(isDimmed ? 0.35 : 1.0)

                        Text(pt.label.isEmpty ? " " : pt.label)
                            .font(.system(size: 10, weight: pt.label == "今天" ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(pt.label == "今天" ? DeckPalette.ink : DeckPalette.inkMuted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .contentShape(Rectangle())
                    .onHover { over in
                        withAnimation(.easeOut(duration: 0.10)) {
                            hoveredChartId = over ? pt.id : (hoveredChartId == pt.id ? nil : hoveredChartId)
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                legendDot(label: "Antigravity", color: DeckPalette.accent)
                legendDot(label: "Codex", color: DeckPalette.seriesCodex)
                legendDot(label: "Claude", color: DeckPalette.seriesClaude)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selectedTab = .analytics
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("统计")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(DeckPalette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(DeckPalette.accentContainer.opacity(0.75)))
                }
                .buttonStyle(.plain)
                .help("查看多月热力图与模型分布")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DeckPalette.surface)
        )
    }

    // MARK: - Tab 2: Deep Multi-Month Analytics Stage (Heatmap + Monthly + Top Models)

    private var analyticsStage: some View {
        let now = Date()
        let peakDay = telemetry.dailyHistory.max { $0.totalCostUsd < $1.totalCostUsd }
        let months = telemetry.monthlyRollup()

        return VStack(alignment: .leading, spacing: 16) {
            // Editorial All-Time KPI Hero Strip (borderless on pure canvas)
            HStack(alignment: .top, spacing: 12) {
                kpiTile(
                    value: DeckFormat.usd(telemetry.allTimeTotalCostUsd),
                    title: "累计等效费用",
                    sub: telemetry.historyRangeLabel
                )
                kpiTile(
                    value: DeckFormat.compactTokens(telemetry.allTimeTotalTokens),
                    title: "累计 Token",
                    sub: "\(telemetry.activeDayCount) 天有用量"
                )
                if let peakDay, peakDay.totalCostUsd > 0 {
                    kpiTile(
                        value: DeckFormat.usd(peakDay.totalCostUsd),
                        title: "最高单日",
                        sub: String(peakDay.dayKey.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
                    )
                }
            }
            .padding(.horizontal, 4)

            // 18-Week Multi-Month Activity Heatmap Card (126 days!)
            activityHeatmapCard(now: now)

            // Monthly Stacked Rollup Card (when >= 2 months of history exist)
            if months.count >= 2 {
                monthlyRollupCard(months: months)
            }

            // Top Models Ranking Card
            topModelsCard
        }
    }

    private func kpiTile(value: String, title: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(DeckFont.sans(isStandaloneWindow ? 22 : 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(DeckPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DeckPalette.inkSecondary)
            Text(sub)
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(DeckPalette.inkMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityHeatmapCard(now: Date) -> some View {
        let weeks = isStandaloneWindow ? 18 : 15
        let totalDays = weeks * 7
        let series = telemetry.dailySeries(days: totalDays, now: now)
        let maxCost = max(1.0, series.map(\.totalCostUsd).max() ?? 1.0)
        let hovered = hoveredHeatDayKey.flatMap { k in series.first(where: { $0.dayKey == k }) }

        // Group chronologically into `weeks` columns of 7 rows
        var columns: [[DailyTrendPoint]] = []
        for w in 0..<weeks {
            let start = w * 7
            let end = min(series.count, start + 7)
            if start < end {
                columns.append(Array(series[start..<end]))
            }
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("活跃热力图（近 \(weeks) 周）")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                if let h = hovered {
                    Text("\(h.dayKey) · \(DeckFormat.usd(h.totalCostUsd)) · \(DeckFormat.compactTokens(h.totalTokens))")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(DeckPalette.accent)
                } else {
                    Text("\(series.filter { $0.totalCostUsd > 0 || $0.totalTokens > 0 }.count) / \(totalDays) 天活跃")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }
            }

            HStack(spacing: 4) {
                ForEach(0..<columns.count, id: \.self) { colIdx in
                    VStack(spacing: 4) {
                        ForEach(columns[colIdx]) { day in
                            let ratio = day.totalCostUsd / maxCost
                            let level: Double = {
                                if day.totalTokens == 0 && day.totalCostUsd <= 0.001 { return 0 }
                                if ratio < 0.12 { return 0.25 }
                                if ratio < 0.35 { return 0.48 }
                                if ratio < 0.65 { return 0.74 }
                                return 1.0
                            }()
                            let isSelected = hoveredHeatDayKey == day.dayKey

                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(level == 0 ? DeckPalette.track : DeckPalette.accent.opacity(level))
                                .frame(height: isStandaloneWindow ? 15 : 12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .stroke(DeckPalette.ink.opacity(isSelected ? 0.65 : 0), lineWidth: 1.2)
                                )
                                .onHover { over in
                                    hoveredHeatDayKey = over ? day.dayKey : (hoveredHeatDayKey == day.dayKey ? nil : hoveredHeatDayKey)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 5) {
                Text("少")
                    .font(.system(size: 10))
                    .foregroundStyle(DeckPalette.inkMuted)
                ForEach([0.0, 0.25, 0.48, 0.74, 1.0], id: \.self) { lvl in
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(lvl == 0 ? DeckPalette.track : DeckPalette.accent.opacity(lvl))
                        .frame(width: 10, height: 10)
                }
                Text("多")
                    .font(.system(size: 10))
                    .foregroundStyle(DeckPalette.inkMuted)
                Spacer()
                Text("悬停任意方格查看当日消费明细")
                    .font(.system(size: 10))
                    .foregroundStyle(DeckPalette.inkMuted)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DeckPalette.surface)
        )
    }

    private func monthlyRollupCard(months: [MonthlyRollupPoint]) -> some View {
        let maxVal = max(1.0, months.map(\.totalCostUsd).max() ?? 1.0)
        let hovered = hoveredMonthId.flatMap { id in months.first(where: { $0.id == id }) }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("按月趋势")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                if let hm = hovered {
                    Text("\(hm.monthKey) · \(DeckFormat.usd(hm.totalCostUsd)) · \(DeckFormat.compactTokens(hm.totalTokens))")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(DeckPalette.accent)
                } else {
                    Text("共 \(months.count) 个月")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }
            }

            HStack(alignment: .bottom, spacing: 12) {
                ForEach(months) { m in
                    let total = m.totalCostUsd
                    let barH = max(8, CGFloat(total / maxVal) * 72)
                    let dimmed = hoveredMonthId != nil && hoveredMonthId != m.id

                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(DeckPalette.track)
                                .frame(width: 18, height: 4)
                            if total > 0 {
                                VStack(spacing: 1.5) {
                                    if m.claudeCostUsd > 0 {
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(DeckPalette.seriesClaude)
                                            .frame(width: 18, height: max(3, barH * CGFloat(m.claudeCostUsd / total)))
                                    }
                                    if m.codexCostUsd > 0 {
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(DeckPalette.seriesCodex)
                                            .frame(width: 18, height: max(3, barH * CGFloat(m.codexCostUsd / total)))
                                    }
                                    if m.agyCostUsd > 0 {
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .fill(DeckPalette.accent)
                                            .frame(width: 18, height: max(3, barH * CGFloat(m.agyCostUsd / total)))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 74, alignment: .bottom)
                        .opacity(dimmed ? 0.35 : 1.0)

                        Text(m.label)
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)
                    }
                    .contentShape(Rectangle())
                    .onHover { over in
                        hoveredMonthId = over ? m.id : (hoveredMonthId == m.id ? nil : hoveredMonthId)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DeckPalette.surface)
        )
    }

    private var topModelsCard: some View {
        let models = Array(telemetry.topModels.prefix(8))
        let maxCost = max(0.01, models.map(\.estimatedApiCostUsd).max() ?? 0.01)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("模型分布")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                Text("按等效费用排序")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DeckPalette.inkMuted)
            }

            if models.isEmpty {
                Text("暂无模型明细，点击刷新同步历史记录")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 9) {
                    ForEach(models) { item in
                        let ratio = max(0.03, min(1.0, item.estimatedApiCostUsd / maxCost))
                        let color: Color = {
                            switch item.provider {
                            case .antigravity: return DeckPalette.accent
                            case .codex: return DeckPalette.seriesCodex
                            case .claude: return DeckPalette.seriesClaude
                            }
                        }()

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(Self.shortModelName(item.model))
                                    .font(DeckFont.sans(12, weight: .medium))
                                    .foregroundStyle(DeckPalette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(DeckFormat.compactTokens(item.totalTokens))
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(DeckPalette.inkMuted)
                                Text(DeckFormat.usd(item.estimatedApiCostUsd))
                                    .font(DeckFont.sans(12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(DeckPalette.ink)
                                    .frame(minWidth: 56, alignment: .trailing)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(DeckPalette.track)
                                        .frame(height: 5)
                                    Capsule()
                                        .fill(color)
                                        .frame(width: max(6, geo.size.width * ratio), height: 5)
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DeckPalette.surface)
        )
    }

    private static func shortModelName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "models/", with: "")
    }

    private func legendDot(label: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(DeckPalette.inkSecondary)
        }
    }

    // MARK: - Tab 3: Antigravity Detail Stage (电子牌 + Single-Layer 8-Account Pool)

    private var antigravityStage: some View {
        let now = Date()
        let activeAcc = telemetry.agyAccounts.first(where: \.isActive)
        let previewAcc = telemetry.agyAccounts.first(where: { $0.id == hoveredAgyAccountId }) ?? activeAcc
        let weeklyPct = previewAcc?.geminiWeeklyPercent ?? telemetry.antigravity.primaryWindow?.projectedRemainingPercent(at: now)
        let fivePct = previewAcc?.gemini5hPercent ?? telemetry.antigravity.secondaryWindow?.projectedRemainingPercent(at: now)
        let isReset = previewAcc?.geminiWeeklyEstimatedReset ?? (telemetry.antigravity.primaryWindow?.isProjectedReset(at: now) ?? false)
        let resetAt = previewAcc?.geminiWeeklyResetAt ?? telemetry.antigravity.primaryWindow?.resetsAt
        let resetStr = DeckFormat.resetSummary(
            date: resetAt,
            estimatedReset: isReset,
            remainingPercent: weeklyPct,
            now: now,
            includeCountdown: true
        )
        let label = previewAcc?.label ?? telemetry.antigravity.accountLabel
        let tier = previewAcc?.tierName ?? telemetry.antigravity.tierLabel

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 22) {
                PixelLedDialView(
                    weeklyPercent: weeklyPct,
                    fiveHourPercent: fivePct,
                    tag: label.isEmpty ? "AGY" : label,
                    estimated: isReset,
                    size: isStandaloneWindow ? 148 : 138,
                    interactive: true
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(label.isEmpty ? "Antigravity" : label)
                            .font(DeckFont.sans(18, weight: .semibold))
                            .foregroundStyle(DeckPalette.ink)
                        if !tier.isEmpty {
                            Text(tier)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DeckPalette.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DeckPalette.accentContainer))
                        }
                    }

                    Text(resetStr == "已重置" || resetStr == "满额" ? "周额度\(resetStr)" : "\(resetStr)后周重置")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkSecondary)

                    if let fivePct {
                        Text("5小时窗口 \(DeckFormat.percent(fivePct))")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    }

                    Text("今日 \(DeckFormat.compactTokens(telemetry.antigravity.todayUsage.totalTokens)) · \(DeckFormat.usd(telemetry.antigravity.todayUsage.estimatedApiCostUsd))")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)

            // Single-layer flat list on canvas (NO double-nested box!)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("账号池 \(telemetry.agyAccounts.count)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DeckPalette.inkMuted)
                    Spacer()
                    Text("\(telemetry.agyHealthyBackupCount) 备用充裕")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

                if telemetry.agyAccounts.isEmpty {
                    Text("打开 Antigravity 中的 Quota Deck 插件后自动同步账号池")
                        .font(.system(size: 12))
                        .foregroundStyle(DeckPalette.inkSecondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DeckPalette.surface))
                } else {
                    ForEach(telemetry.agyAccounts) { acc in
                        let pct = acc.geminiWeeklyPercent
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            now: now
                        )
                        let isSoon = acc.geminiWeeklyResetAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
                        let rTxt = DeckFormat.resetSummary(
                            date: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            remainingPercent: pct,
                            now: now,
                            includeCountdown: true
                        )
                        let highlighted = previewAcc?.id == acc.id

                        HStack(spacing: 11) {
                            MiniQuotaRing(remainingPercent: pct, isActive: acc.isActive, size: 20, lineWidth: 2.3)

                            HStack(spacing: 5) {
                                Text(acc.label)
                                    .font(DeckFont.sans(13.5, weight: acc.isActive ? .semibold : .regular))
                                    .foregroundStyle(DeckPalette.ink)
                                    .lineLimit(1)
                                if acc.isActive {
                                    Text("当前")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(DeckPalette.accent)
                                }
                            }

                            Spacer(minLength: 4)

                            if let pct {
                                Text(DeckFormat.percent(pct, estimated: acc.geminiWeeklyEstimatedReset))
                                    .font(DeckFont.sans(13.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                    .frame(width: 48, alignment: .trailing)
                            } else {
                                Text("--")
                                    .font(DeckFont.sans(13.5))
                                    .foregroundStyle(DeckPalette.inkMuted)
                                    .frame(width: 48, alignment: .trailing)
                            }

                            HStack(spacing: 7) {
                                ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: acc.geminiWeeklyEstimatedReset)
                                Text(rTxt)
                                    .font(.system(size: 11.5, weight: isSoon ? .medium : .regular).monospacedDigit())
                                    .foregroundStyle(acc.geminiWeeklyEstimatedReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                                    .frame(width: 56, alignment: .trailing)
                            }
                            .frame(width: 108, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(highlighted ? DeckPalette.surface : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onHover { over in
                            withAnimation(.easeOut(duration: 0.12)) {
                                hoveredAgyAccountId = over ? acc.id : nil
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 4 & 5: Codex / Claude Detail Stage (with 30-day Provider Trend)

    private func providerDetailStage(_ snap: ProviderSnapshot) -> some View {
        let now = Date()
        let primary = snap.primaryWindow
        let secondary = snap.secondaryWindow
        let pPct = primary?.projectedRemainingPercent(at: now)
        let sPct = secondary?.projectedRemainingPercent(at: now)
        let pReset = DeckFormat.resetSummary(
            date: primary?.resetsAt,
            estimatedReset: primary?.isProjectedReset(at: now) ?? false,
            remainingPercent: pPct,
            now: now,
            includeCountdown: true
        )
        let last30 = telemetry.dailySeries(days: 30, now: now)
        let providerValues: [(DailyTrendPoint, Double)] = last30.map { pt in
            let v: Double = {
                switch snap.kind {
                case .antigravity: return pt.agyCostUsd
                case .codex: return pt.codexCostUsd
                case .claude: return pt.claudeCostUsd
                }
            }()
            return (pt, v)
        }
        let sum30 = providerValues.reduce(0.0) { $0 + $1.1 }
        let max30 = max(0.01, providerValues.map(\.1).max() ?? 0.01)
        let barColor: Color = {
            switch snap.kind {
            case .antigravity: return DeckPalette.accent
            case .codex: return DeckPalette.seriesCodex
            case .claude: return DeckPalette.seriesClaude
            }
        }()

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 22) {
                PixelLedDialView(
                    weeklyPercent: pPct,
                    fiveHourPercent: sPct,
                    tag: snap.kind.shortName,
                    estimated: primary?.isProjectedReset(at: now) ?? false,
                    size: isStandaloneWindow ? 148 : 138,
                    interactive: true
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(snap.kind.displayName)
                            .font(DeckFont.sans(18, weight: .semibold))
                            .foregroundStyle(DeckPalette.ink)
                        if !snap.tierLabel.isEmpty {
                            Text(snap.tierLabel)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DeckPalette.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DeckPalette.accentContainer))
                        }
                    }

                    Text(pReset == "--" ? snap.sourceLabel : "\(pReset)后重置")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkSecondary)

                    Text("今日 \(DeckFormat.usd(snap.todayUsage.estimatedApiCostUsd)) · \(DeckFormat.compactTokens(snap.todayUsage.totalTokens))")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                        .padding(.top, 2)

                    Text("近 30 日等效 \(DeckFormat.usd(sum30))")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)

            if snap.windows.isEmpty {
                Text(snap.note.isEmpty ? "暂无窗口配额快照，发起对话后自动同步。" : snap.note)
                    .font(.system(size: 12))
                    .foregroundStyle(DeckPalette.inkSecondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DeckPalette.surface))
            } else {
                VStack(spacing: 12) {
                    ForEach(snap.windows, id: \.id) { w in
                        let pct = w.projectedRemainingPercent(at: now)
                        let isReset = w.isProjectedReset(at: now)
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: w.resetsAt,
                            estimatedReset: isReset,
                            now: now,
                            windowSeconds: w.windowDurationSeconds
                        )
                        let isSoon = w.resetsAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
                        let cd = DeckFormat.resetSummary(
                            date: w.resetsAt,
                            estimatedReset: isReset,
                            remainingPercent: pct,
                            now: now,
                            includeCountdown: true
                        )

                        HStack(spacing: 12) {
                            MiniQuotaRing(remainingPercent: pct, isActive: w.isWeeklyWindow, size: 22, lineWidth: 2.5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.label)
                                    .font(DeckFont.sans(13.5, weight: .medium))
                                    .foregroundStyle(DeckPalette.ink)
                                Text(isReset ? "已重置" : "\(cd)后重置")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(DeckPalette.inkMuted)
                            }
                            Spacer()
                            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)
                            Text(DeckFormat.percent(pct, estimated: isReset))
                                .font(DeckFont.sans(15, weight: .semibold).monospacedDigit())
                                .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DeckPalette.surface))
            }

            // 30-day provider-specific capsule bar trend
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(snap.kind.displayName) 近 30 日等效费用")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DeckPalette.ink)
                    Spacer()
                    Text(DeckFormat.usd(sum30))
                        .font(DeckFont.sans(13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                }

                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<providerValues.count, id: \.self) { idx in
                        let v = providerValues[idx].1
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(DeckPalette.track)
                                .frame(width: isStandaloneWindow ? 9 : 6, height: 3.5)
                            if v > 0 {
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: isStandaloneWindow ? 9 : 6, height: max(5, CGFloat(v / max30) * 64))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 66, alignment: .bottom)
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DeckPalette.surface))

            // Today's Token Breakdown Card
            VStack(alignment: .leading, spacing: 10) {
                Text("今日用量明细")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeckPalette.inkSecondary)

                HStack(spacing: 12) {
                    detailMetric(title: "等效费用", value: DeckFormat.usd(snap.todayUsage.estimatedApiCostUsd))
                    detailMetric(title: "总 Token", value: DeckFormat.compactTokens(snap.todayUsage.totalTokens))
                    detailMetric(title: "请求次数", value: "\(snap.todayUsage.requestCount)")
                }

                if snap.todayUsage.totalTokens > 0 {
                    Divider().overlay(DeckPalette.hairline)
                    HStack(spacing: 12) {
                        detailMetric(title: "新输入", value: DeckFormat.compactTokens(snap.todayUsage.inputTokens))
                        detailMetric(title: "缓存命中", value: DeckFormat.compactTokens(snap.todayUsage.cachedReadTokens))
                        detailMetric(title: "输出", value: DeckFormat.compactTokens(snap.todayUsage.outputTokens))
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DeckPalette.surface))
        }
    }

    private func detailMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(DeckFont.sans(14.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(DeckPalette.ink)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(DeckPalette.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Footer (Balanced Icon + Short Label Controls)

    private var footerBar: some View {
        HStack(spacing: 6) {
            Button {
                displayMode = displayMode.next
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 11.5, weight: .medium))
                    Text(displayMode.title)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(DeckPalette.inkSecondary)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(DeckPalette.surface))
            }
            .buttonStyle(.plain)
            .help("顶栏显示模式：点击切换双环 / 余量 / 费用")

            if !isStandaloneWindow, let openWin = onOpenStandaloneWindow {
                Button {
                    openWin()
                } label: {
                    Image(systemName: "macwindow")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DeckPalette.accent)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(DeckPalette.accentContainer))
                }
                .buttonStyle(.plain)
                .help("打开独立窗口")
            }

            Spacer()

            Text("\(Self.timeFormatter.string(from: telemetry.updatedAt)) · 30s")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(DeckPalette.inkMuted)
                .help("每 30 秒自动刷新三端额度")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(DeckPalette.inkSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(DeckPalette.surface))
            }
            .buttonStyle(.plain)
            .help("退出 Quota Deck")
        }
        .padding(.horizontal, hPad)
        .padding(.vertical, 8)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}
