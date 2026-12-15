import SwiftUI

enum DashboardTab: String, CaseIterable {
    case overview = "总览"
    case antigravity = "AGY"
    case codex = "Codex"
    case claude = "Claude"
}

private enum TrendMetric: String, CaseIterable {
    case cost = "费用"
    case tokens = "Token"
}

struct MenuBarDashboardView: View {
    @ObservedObject var coordinator: TelemetryCoordinator
    @Binding var displayMode: MenuBarDisplayMode
    var isStandaloneWindow: Bool = false
    var isNotchCrowded: Bool = false
    var onOpenStandaloneWindow: (() -> Void)? = nil

    @State private var selectedTab: DashboardTab
    @State private var trendMetric: TrendMetric = .cost
    @State private var hoveredProvider: ProviderKind? = nil
    @State private var pinnedProvider: ProviderKind? = nil
    @State private var hoveredAgyAccountId: String? = nil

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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topHeader
            tabPillBar
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedTab {
                    case .overview:
                        overviewStage
                    case .antigravity:
                        antigravityStage
                    case .codex:
                        providerDetailStage(telemetry.codex)
                    case .claude:
                        providerDetailStage(telemetry.claude)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
            }
            .frame(maxHeight: isStandaloneWindow ? 620 : 576)

            if isStandaloneWindow && isNotchCrowded {
                HStack(spacing: 8) {
                    Circle()
                        .fill(DeckPalette.accent)
                        .frame(width: 5, height: 5)
                    Text("菜单栏较满，顶栏图标暂被刘海遮挡，按 ⌘ 拖动或关闭冗余图标即可露出")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DeckPalette.surface)
            }

            Divider().overlay(DeckPalette.hairline)
            footerBar
        }
        .background(DeckPalette.canvas)
    }

    // MARK: - Header & Google M3 Tonal Segmented Pill Tabs

    private var topHeader: some View {
        HStack(alignment: .center) {
            Text("Quota Deck")
                .font(DeckFont.sans(16, weight: .semibold))
                .foregroundStyle(DeckPalette.ink)

            Spacer()

            Button {
                Task { await coordinator.refresh() }
            } label: {
                Text(coordinator.isRefreshing ? "同步中…" : "刷新")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(coordinator.isRefreshing ? DeckPalette.inkMuted : DeckPalette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(DeckPalette.surface)
                    )
            }
            .buttonStyle(.plain)
            .disabled(coordinator.isRefreshing)
        }
        .padding(.horizontal, 20)
        .padding(.top, isStandaloneWindow ? 32 : 14)
        .padding(.bottom, 10)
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
        .background(
            Capsule().fill(DeckPalette.surface)
        )
    }

    // MARK: - Overview Stage (Hero 电子牌 + Flat Google Table + M3 Tonal Chart)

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

        return VStack(alignment: .leading, spacing: 14) {
            // Hero Stage: Signature 64x64 Pixel LED Display ("电子牌") + Clean Editorial Telemetry
            HStack(alignment: .center, spacing: 18) {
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
                        size: 138
                    )
                }
                .buttonStyle(.plain)
                .help("点击电子牌切换监控端，悬停下方任意行可实时预览")

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(focusSnap.kind.displayName)
                                .font(DeckFont.sans(13.5, weight: .semibold))
                                .foregroundStyle(DeckPalette.ink)
                            if !focusSnap.tierLabel.isEmpty {
                                Text(focusSnap.tierLabel)
                                    .font(.system(size: 11))
                                    .foregroundStyle(DeckPalette.inkMuted)
                            }
                        }

                        let resetCopy = (focusReset == "已重置" || focusReset == "满额" || focusReset == "--")
                            ? "周窗口 \(focusReset)"
                            : "\(focusReset)后周重置"
                        Text(resetCopy)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(DeckFormat.usd(telemetry.totalTodayEstimatedUsd))
                            .font(DeckFont.sans(28, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DeckPalette.ink)
                            .tracking(-0.5)
                        Text("今日 \(DeckFormat.compactTokens(telemetry.totalTodayTokens)) tokens")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                    .padding(.top, 2)

                    if let fastest {
                        let ahead = Int(round(fastest.paceAheadPercent))
                        let dep = fastest.projectedDepletionSeconds.map { "预计 \(DeckFormat.duration($0))" } ?? "消耗较快"
                        Text("烧最快 \(fastest.provider.shortName) · 超前 \(ahead)% · \(dep)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.warn)
                            .lineLimit(2)
                    } else if let tightest {
                        Text("最吃紧 \(tightest.provider.shortName) · 周剩 \(DeckFormat.percent(tightest.remainingPercent))")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.accent)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)
            .padding(.bottom, 2)

            // Flat Google Three-Provider Quota List (NO outer border box, tonal hover pill)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("三端额度")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DeckPalette.inkMuted)
                    Spacer()
                    Text("周余量")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 48, alignment: .trailing)
                    Text("重置倒计时")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 108, alignment: .trailing)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

                ForEach(telemetry.allProviders, id: \.kind) { snap in
                    providerFlatRow(snap: snap, now: now, isHighlighted: focusKind == snap.kind)
                }
            }

            // Single Google M3 Tonal Card (20pt radius, zero stroke): 7-Day Stacked Bar Chart
            weeklyTrendCard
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
                        .frame(width: 48, alignment: .trailing)
                } else {
                    Text("--")
                        .font(DeckFont.sans(14))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .frame(width: 48, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)
                    Text(resetStr)
                        .font(.system(size: 12, weight: isSoon ? .medium : .regular).monospacedDigit())
                        .foregroundStyle(isReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                        .frame(width: 56, alignment: .trailing)
                }
                .frame(width: 108, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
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

    private var weeklyTrendCard: some View {
        let points = telemetry.dailyTrend
        let sumCost = points.reduce(0.0) { $0 + $1.totalCostUsd }
        let sumTokens = points.reduce(Int64(0)) { $0 + $1.totalTokens }
        let peakPoint = points.max { a, b in
            trendMetric == .cost ? a.totalCostUsd < b.totalCostUsd : a.totalTokens < b.totalTokens
        }
        let maxVal: Double = {
            if trendMetric == .cost {
                return max(0.01, points.map(\.totalCostUsd).max() ?? 0.01)
            }
            return max(1.0, Double(points.map(\.totalTokens).max() ?? 1))
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("近 7 日用量")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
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
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(active ? DeckPalette.surfaceElevated : Color.clear)
                        )
                    }
                }
                .padding(2)
                .background(Capsule().fill(DeckPalette.canvas.opacity(0.6)))
            }

            HStack(alignment: .firstTextBaseline, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DeckFormat.usd(sumCost))
                        .font(DeckFont.sans(20, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Text("7日等效")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(DeckFormat.compactTokens(sumTokens))
                        .font(DeckFont.sans(20, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Text("Token")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                Spacer()

                if let peakPoint, (peakPoint.totalTokens > 0 || peakPoint.totalCostUsd > 0) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(trendMetric == .cost ? DeckFormat.usd(peakPoint.totalCostUsd) : DeckFormat.compactTokens(peakPoint.totalTokens))
                            .font(DeckFont.sans(15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DeckPalette.ink)
                        Text("峰值 \(peakPoint.label)")
                            .font(.system(size: 11))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                }
            }

            // Rounded Google Material 3 stacked capsule columns
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(points) { pt in
                    let agyVal = trendMetric == .cost ? pt.agyCostUsd : Double(pt.agyTokens)
                    let codexVal = trendMetric == .cost ? pt.codexCostUsd : Double(pt.codexTokens)
                    let claudeVal = trendMetric == .cost ? pt.claudeCostUsd : Double(pt.claudeTokens)
                    let totalVal = agyVal + codexVal + claudeVal
                    let chartH: CGFloat = 66

                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(DeckPalette.track)
                                .frame(width: 14, height: 4)

                            if totalVal > 0 {
                                let barH = max(8, CGFloat(totalVal / maxVal) * chartH)
                                VStack(spacing: 1.5) {
                                    if claudeVal > 0 {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(DeckPalette.seriesClaude)
                                            .frame(width: 14, height: max(3, barH * CGFloat(claudeVal / totalVal)))
                                    }
                                    if codexVal > 0 {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(DeckPalette.seriesCodex)
                                            .frame(width: 14, height: max(3, barH * CGFloat(codexVal / totalVal)))
                                    }
                                    if agyVal > 0 {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(DeckPalette.accent)
                                            .frame(width: 14, height: max(3, barH * CGFloat(agyVal / totalVal)))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: chartH, alignment: .bottom)

                        Text(pt.label)
                            .font(.system(size: 10.5, weight: pt.label == "今天" ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(pt.label == "今天" ? DeckPalette.ink : DeckPalette.inkMuted)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 14) {
                legendDot(label: "Antigravity", color: DeckPalette.accent)
                legendDot(label: "Codex", color: DeckPalette.seriesCodex)
                legendDot(label: "Claude", color: DeckPalette.seriesClaude)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DeckPalette.surface)
        )
    }

    private func legendDot(label: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(DeckPalette.inkSecondary)
        }
    }

    // MARK: - Antigravity Detail Stage (电子牌 + 8-Account Swiss Pool)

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
            HStack(alignment: .center, spacing: 20) {
                PixelLedDialView(
                    weeklyPercent: weeklyPct,
                    fiveHourPercent: fivePct,
                    tag: label.isEmpty ? "AGY" : label,
                    estimated: isReset,
                    size: 146
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(label.isEmpty ? "Antigravity" : label)
                            .font(DeckFont.sans(17, weight: .semibold))
                            .foregroundStyle(DeckPalette.ink)
                        if !tier.isEmpty {
                            Text(tier)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DeckPalette.accent)
                                .padding(.horizontal, 7)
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
                .padding(.horizontal, 10)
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
                                    .font(DeckFont.sans(13, weight: acc.isActive ? .semibold : .regular))
                                    .foregroundStyle(DeckPalette.ink)
                                    .lineLimit(1)
                                if acc.isActive {
                                    Text("当前")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DeckPalette.accent)
                                }
                            }

                            Spacer(minLength: 4)

                            if let pct {
                                Text(DeckFormat.percent(pct, estimated: acc.geminiWeeklyEstimatedReset))
                                    .font(DeckFont.sans(13.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                    .frame(width: 46, alignment: .trailing)
                            } else {
                                Text("--")
                                    .font(DeckFont.sans(13.5))
                                    .foregroundStyle(DeckPalette.inkMuted)
                                    .frame(width: 46, alignment: .trailing)
                            }

                            HStack(spacing: 7) {
                                ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: acc.geminiWeeklyEstimatedReset)
                                Text(rTxt)
                                    .font(.system(size: 11.5, weight: isSoon ? .medium : .regular).monospacedDigit())
                                    .foregroundStyle(acc.geminiWeeklyEstimatedReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                                    .frame(width: 54, alignment: .trailing)
                            }
                            .frame(width: 104, alignment: .trailing)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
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

    // MARK: - Codex / Claude Detail Stage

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
        let u = snap.todayUsage

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 20) {
                PixelLedDialView(
                    weeklyPercent: pPct,
                    fiveHourPercent: sPct,
                    tag: snap.kind.shortName,
                    estimated: primary?.isProjectedReset(at: now) ?? false,
                    size: 146
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(snap.kind.displayName)
                            .font(DeckFont.sans(17, weight: .semibold))
                            .foregroundStyle(DeckPalette.ink)
                        if !snap.tierLabel.isEmpty {
                            Text(snap.tierLabel)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DeckPalette.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DeckPalette.accentContainer))
                        }
                    }

                    if let primary {
                        let tail = (pReset == "已重置" || pReset == "满额") ? "\(primary.label)\(pReset)" : "\(pReset)后\(primary.label)重置"
                        Text(tail)
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)
                    } else if !snap.note.isEmpty {
                        Text(snap.note)
                            .font(.system(size: 12))
                            .foregroundStyle(DeckPalette.inkSecondary)
                    }

                    if let secondary, let sPct {
                        let sReset = DeckFormat.resetSummary(
                            date: secondary.resetsAt,
                            estimatedReset: secondary.isProjectedReset(at: now),
                            remainingPercent: sPct,
                            now: now,
                            includeCountdown: true
                        )
                        Text("\(secondary.label) \(DeckFormat.percent(sPct, estimated: secondary.isProjectedReset(at: now))) · \(sReset)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("今日明细")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DeckPalette.ink)
                    Spacer()
                    Text("等效 \(DeckFormat.usd(u.estimatedApiCostUsd))")
                        .font(DeckFont.sans(14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                }

                metricLine("净输入 Input", DeckFormat.compactTokens(u.inputTokens))
                metricLine("缓存命中 Cache Read", DeckFormat.compactTokens(u.cachedReadTokens))
                if u.cacheWrite5mTokens > 0 {
                    metricLine("缓存写入 5m", DeckFormat.compactTokens(u.cacheWrite5mTokens))
                }
                if u.cacheWrite1hTokens > 0 {
                    metricLine("缓存写入 1h", DeckFormat.compactTokens(u.cacheWrite1hTokens))
                }
                metricLine("输出 Output", DeckFormat.compactTokens(u.outputTokens))
                if u.reasoningTokens > 0 {
                    metricLine("推理 Reasoning", DeckFormat.compactTokens(u.reasoningTokens))
                }
                metricLine("请求轮次", "\(u.requestCount)")
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(DeckPalette.surface)
            )
        }
    }

    private func metricLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(DeckPalette.inkSecondary)
            Spacer()
            Text(value)
                .font(DeckFont.sans(12.5, weight: .medium).monospacedDigit())
                .foregroundStyle(DeckPalette.ink)
        }
    }

    // MARK: - Quiet Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                displayMode = displayMode.next
            } label: {
                Text("顶栏：\(displayMode.title)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DeckPalette.inkSecondary)
            }
            .buttonStyle(.plain)
            .help("点击切换系统菜单栏显示格式")

            if !isStandaloneWindow, let onOpenStandaloneWindow {
                Text("·")
                    .foregroundStyle(DeckPalette.inkMuted)
                Button("独立窗口") {
                    onOpenStandaloneWindow()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(DeckPalette.inkSecondary)
            }

            Spacer()

            Text(timeString(telemetry.updatedAt))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(DeckPalette.inkMuted)

            Text("·")
                .foregroundStyle(DeckPalette.inkMuted)

            Button("退出") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(DeckPalette.inkSecondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
