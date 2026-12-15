import SwiftUI

private enum DashboardTab: String, CaseIterable {
    case overview = "总览"
    case antigravity = "Antigravity"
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

    @State private var selectedTab: DashboardTab = .overview
    @State private var trendMetric: TrendMetric = .cost

    private var telemetry: DesktopTelemetry { coordinator.telemetry }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topTabBar
            Divider().overlay(DeckPalette.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .overview:
                        overviewContent
                    case .antigravity:
                        antigravityDetailContent
                    case .codex:
                        providerDetailContent(telemetry.codex)
                    case .claude:
                        providerDetailContent(telemetry.claude)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .frame(maxHeight: 540)

            Divider().overlay(DeckPalette.hairline)
            footerBar
        }
        .background(DeckPalette.canvas)
    }

    // MARK: - Top Navigation (Swiss hairline typography, zero plastic icons)

    private var topTabBar: some View {
        HStack(spacing: 14) {
            ForEach(DashboardTab.allCases, id: \.self) { tab in
                let isSel = selectedTab == tab
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: isSel ? .semibold : .regular))
                            .foregroundStyle(isSel ? DeckPalette.ink : DeckPalette.inkSecondary)
                        Rectangle()
                            .fill(isSel ? DeckPalette.ink : Color.clear)
                            .frame(height: 1.5)
                    }
                    .fixedSize()
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 8)

            Button {
                Task { await coordinator.refresh() }
            } label: {
                Text(coordinator.isRefreshing ? "同步中" : "刷新")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkSecondary)
            }
            .buttonStyle(.plain)
            .disabled(coordinator.isRefreshing)
        }
        .padding(.horizontal, 16)
        .padding(.top, 11)
        .padding(.bottom, 7)
    }

    // MARK: - Overview Tab (TokenBar-grade insights + Swiss minimal visual language)

    private var overviewContent: some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 14) {
            insightSummaryCard(now: now)
            providersSummaryTable(now: now)
            weeklyTrendCard
        }
    }

    private func insightSummaryCard(now: Date) -> some View {
        let insights = telemetry.computeWindowInsights(at: now)
        let tightest = telemetry.tightestWindow(at: now)
        let fastest = telemetry.fastestBurnWindow(at: now)
        let othersCount = max(0, insights.count - 1)
        let othersMin = insights
            .filter { $0.window.id != tightest?.window.id || $0.provider != tightest?.provider }
            .map(\.remainingPercent)
            .min()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Text("最吃紧")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .frame(width: 44, alignment: .leading)

                if let tightest {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("\(tightest.provider.displayName) · \(tightest.window.label)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DeckPalette.ink)
                            Spacer()
                            Text(DeckFormat.percent(tightest.remainingPercent, estimated: tightest.window.isProjectedReset(at: now)))
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DeckPalette.barColor(for: tightest.remainingPercent))
                        }
                        let resetTxt = DeckFormat.resetSummary(
                            date: tightest.window.resetsAt,
                            estimatedReset: tightest.window.isProjectedReset(at: now),
                            remainingPercent: tightest.remainingPercent,
                            now: now,
                            includeCountdown: true
                        )
                        Text(resetTxt == "已重置" || resetTxt == "满额" ? "周窗口\(resetTxt)" : "\(resetTxt)后重置")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DeckPalette.inkSecondary)

                        if othersCount > 0, let othersMin {
                            Text("另外 \(othersCount) 个窗口均高于 \(Int(floor(othersMin / 5) * 5))%")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(DeckPalette.inkMuted)
                        }
                    }
                } else {
                    Text("等待三端首次同步")
                        .font(.system(size: 12))
                        .foregroundStyle(DeckPalette.inkSecondary)
                }
            }

            Divider().overlay(DeckPalette.hairline)

            HStack(alignment: .top, spacing: 12) {
                Text("烧最快")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .frame(width: 44, alignment: .leading)

                if let fastest {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(fastest.provider.displayName) · \(fastest.window.label)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeckPalette.ink)
                        let ahead = Int(round(fastest.paceAheadPercent))
                        let depStr = fastest.projectedDepletionSeconds.map { "预计 \(DeckFormat.duration($0))后用尽" } ?? "消耗较快"
                        Text("超前步调 \(ahead)% · \(depStr)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DeckPalette.warn)
                    }
                } else {
                    Text("三端消耗步调平稳")
                        .font(.system(size: 12))
                        .foregroundStyle(DeckPalette.inkSecondary)
                }
            }

            Divider().overlay(DeckPalette.hairline)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("今天")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .frame(width: 44, alignment: .leading)

                HStack(spacing: 6) {
                    Text("\(DeckFormat.compactTokens(telemetry.totalTodayTokens)) tokens")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Text("·")
                        .foregroundStyle(DeckPalette.inkMuted)
                    Text(DeckFormat.usd(telemetry.totalTodayEstimatedUsd))
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                }
                Spacer()
            }
        }
        .padding(12)
        .background(DeckPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DeckPalette.hairline, lineWidth: 1)
        )
    }

    private func providersSummaryTable(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("三端额度")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                Spacer()
                Text("周余量")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .frame(width: 46, alignment: .trailing)
                Text("重置")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkMuted)
                    .frame(width: 102, alignment: .trailing)
            }
            .padding(.bottom, 7)

            Divider().overlay(DeckPalette.hairline)

            ForEach(telemetry.allProviders, id: \.kind) { snap in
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

                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        switch snap.kind {
                        case .antigravity: selectedTab = .antigravity
                        case .codex: selectedTab = .codex
                        case .claude: selectedTab = .claude
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        MiniQuotaRing(remainingPercent: pct, isActive: snap.connected, size: 18, lineWidth: 2.2)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(snap.kind.displayName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(DeckPalette.ink)
                                if !snap.tierLabel.isEmpty {
                                    Text(snap.tierLabel)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DeckPalette.inkMuted)
                                }
                            }
                            if let sec = secondary {
                                let sp = sec.projectedRemainingPercent(at: now)
                                Text("\(sec.label) \(DeckFormat.percent(sp, estimated: sec.isProjectedReset(at: now)))")
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(DeckPalette.inkMuted)
                            } else if !snap.accountLabel.isEmpty && snap.accountLabel != snap.kind.displayName {
                                Text(snap.accountLabel)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DeckPalette.inkMuted)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        if let pct {
                            Text(DeckFormat.percent(pct, estimated: isReset))
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                .frame(width: 46, alignment: .trailing)
                        } else {
                            Text("--")
                                .font(.system(size: 12.5))
                                .foregroundStyle(DeckPalette.inkMuted)
                                .frame(width: 46, alignment: .trailing)
                        }

                        HStack(spacing: 7) {
                            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)
                            Text(resetStr)
                                .font(.system(size: 11.5, weight: isSoon ? .medium : .regular).monospacedDigit())
                                .foregroundStyle(isReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                                .frame(width: 54, alignment: .trailing)
                        }
                        .frame(width: 102, alignment: .trailing)
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if snap.kind != .claude {
                    Divider().overlay(DeckPalette.hairline)
                }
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
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                HStack(spacing: 10) {
                    ForEach(TrendMetric.allCases, id: \.self) { m in
                        let active = trendMetric == m
                        Button(m.rawValue) {
                            trendMetric = m
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? DeckPalette.ink : DeckPalette.inkMuted)
                    }
                }
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DeckFormat.usd(sumCost))
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Text("7日等效")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(DeckFormat.compactTokens(sumTokens))
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Text("Token")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                Spacer()

                if let peakPoint, (peakPoint.totalTokens > 0 || peakPoint.totalCostUsd > 0) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(trendMetric == .cost ? DeckFormat.usd(peakPoint.totalCostUsd) : DeckFormat.compactTokens(peakPoint.totalTokens))
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DeckPalette.ink)
                        Text("最高 \(peakPoint.label)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                }
            }

            HStack(spacing: 12) {
                legendDot(label: "AGY", color: DeckPalette.accent)
                legendDot(label: "Codex", color: DeckPalette.seriesCodex)
                legendDot(label: "Claude", color: DeckPalette.seriesClaude)
            }

            // Stacked minimalist 7-day bar chart
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(points) { pt in
                    let agyVal = trendMetric == .cost ? pt.agyCostUsd : Double(pt.agyTokens)
                    let codexVal = trendMetric == .cost ? pt.codexCostUsd : Double(pt.codexTokens)
                    let claudeVal = trendMetric == .cost ? pt.claudeCostUsd : Double(pt.claudeTokens)
                    let totalVal = agyVal + codexVal + claudeVal
                    let chartH: CGFloat = 68

                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(DeckPalette.hairline)
                                .frame(height: 2)

                            if totalVal > 0 {
                                let barH = max(4, CGFloat(totalVal / maxVal) * chartH)
                                VStack(spacing: 0) {
                                    if claudeVal > 0 {
                                        Rectangle()
                                            .fill(DeckPalette.seriesClaude)
                                            .frame(height: barH * CGFloat(claudeVal / totalVal))
                                    }
                                    if codexVal > 0 {
                                        Rectangle()
                                            .fill(DeckPalette.seriesCodex)
                                            .frame(height: barH * CGFloat(codexVal / totalVal))
                                    }
                                    if agyVal > 0 {
                                        Rectangle()
                                            .fill(DeckPalette.accent)
                                            .frame(height: barH * CGFloat(agyVal / totalVal))
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: chartH, alignment: .bottom)

                        Text(pt.label)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(pt.label == "今天" ? DeckPalette.ink : DeckPalette.inkMuted)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(12)
        .background(DeckPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DeckPalette.hairline, lineWidth: 1)
        )
    }

    private func legendDot(label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(DeckPalette.inkSecondary)
        }
    }

    // MARK: - Antigravity Detail Tab (mirrors the Swiss plugin table 1:1)

    private var antigravityDetailContent: some View {
        let now = Date()
        let snap = telemetry.antigravity
        return VStack(alignment: .leading, spacing: 14) {
            providerHeroHeader(snap: snap, now: now)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("账号池 \(telemetry.agyAccounts.count)")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                    Spacer()
                    Text("\(telemetry.agyHealthyBackupCount) 备用充裕")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }
                .padding(.bottom, 7)

                Divider().overlay(DeckPalette.hairline)

                if telemetry.agyAccounts.isEmpty {
                    Text("打开 Antigravity 中的 Quota Deck 插件后自动同步多账号池")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DeckPalette.inkSecondary)
                        .padding(.vertical, 16)
                } else {
                    ForEach(telemetry.agyAccounts) { acc in
                        let pct = acc.geminiWeeklyPercent
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            now: now
                        )
                        let isSoon = acc.geminiWeeklyResetAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
                        let resetTxt = DeckFormat.resetSummary(
                            date: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            remainingPercent: pct,
                            now: now,
                            includeCountdown: true
                        )

                        HStack(spacing: 10) {
                            MiniQuotaRing(remainingPercent: pct, isActive: acc.isActive, size: 18, lineWidth: 2.2)

                            HStack(spacing: 5) {
                                Text(acc.label)
                                    .font(.system(size: 12.5, weight: acc.isActive ? .semibold : .regular))
                                    .foregroundStyle(DeckPalette.ink)
                                    .lineLimit(1)
                                if acc.isActive {
                                    Text("当前")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DeckPalette.inkMuted)
                                }
                            }

                            Spacer(minLength: 4)

                            if let pct {
                                Text(DeckFormat.percent(pct, estimated: acc.geminiWeeklyEstimatedReset))
                                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                    .frame(width: 46, alignment: .trailing)
                            } else {
                                Text("--")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(DeckPalette.inkMuted)
                                    .frame(width: 46, alignment: .trailing)
                            }

                            HStack(spacing: 7) {
                                ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: acc.geminiWeeklyEstimatedReset)
                                Text(resetTxt)
                                    .font(.system(size: 11.5, weight: isSoon ? .medium : .regular).monospacedDigit())
                                    .foregroundStyle(acc.geminiWeeklyEstimatedReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                                    .frame(width: 54, alignment: .trailing)
                            }
                            .frame(width: 102, alignment: .trailing)
                        }
                        .padding(.vertical, 8)

                        if acc.id != telemetry.agyAccounts.last?.id {
                            Divider().overlay(DeckPalette.hairline)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Codex / Claude Detail Tab

    private func providerDetailContent(_ snap: ProviderSnapshot) -> some View {
        let now = Date()
        let u = snap.todayUsage
        return VStack(alignment: .leading, spacing: 14) {
            providerHeroHeader(snap: snap, now: now)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("今日明细")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DeckPalette.ink)
                    Spacer()
                    Text("等效 \(DeckFormat.usd(u.estimatedApiCostUsd))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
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
            .padding(12)
            .background(DeckPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(DeckPalette.hairline, lineWidth: 1)
            )
        }
    }

    private func providerHeroHeader(snap: ProviderSnapshot, now: Date) -> some View {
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

        return HStack(spacing: 14) {
            DialQuotaRing(
                remainingPercent: pPct,
                secondaryPercent: sPct,
                estimated: primary?.isProjectedReset(at: now) ?? false,
                size: 60
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(snap.accountLabel.isEmpty ? snap.kind.displayName : snap.accountLabel)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DeckPalette.ink)
                    if !snap.tierLabel.isEmpty {
                        Text(snap.tierLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(DeckPalette.inkMuted)
                    }
                    Text(snap.sourceLabel)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                if let primary {
                    let tail = (pReset == "已重置" || pReset == "满额") ? "\(primary.label)\(pReset)" : "\(pReset)后\(primary.label)重置"
                    Text(tail)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                } else if !snap.note.isEmpty {
                    Text(snap.note)
                        .font(.system(size: 11.5))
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
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(DeckPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DeckPalette.hairline, lineWidth: 1)
        )
    }

    private func metricLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(DeckPalette.inkSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(DeckPalette.ink)
        }
    }

    // MARK: - Quiet Footer

    private var footerBar: some View {
        HStack {
            Button {
                displayMode = displayMode.next
            } label: {
                Text("顶栏：\(displayMode.title)")
                    .font(.system(size: 11))
                    .foregroundStyle(DeckPalette.inkSecondary)
            }
            .buttonStyle(.plain)
            .help("点击切换系统菜单栏显示格式")

            Spacer()

            Text(timeString(telemetry.updatedAt))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(DeckPalette.inkMuted)

            Text("·")
                .foregroundStyle(DeckPalette.inkMuted)

            Button("退出") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(DeckPalette.inkSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
