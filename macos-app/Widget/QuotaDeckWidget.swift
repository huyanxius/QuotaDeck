import SwiftUI
import WidgetKit

struct QuotaDeckEntry: TimelineEntry {
    let date: Date
    let telemetry: DesktopTelemetry
}

struct QuotaDeckProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuotaDeckEntry {
        DeckFont.ensureRegistered()
        return QuotaDeckEntry(date: Date(), telemetry: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaDeckEntry) -> Void) {
        DeckFont.ensureRegistered()
        let data = AppGroupStore.load() ?? .placeholder
        completion(QuotaDeckEntry(date: Date(), telemetry: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaDeckEntry>) -> Void) {
        DeckFont.ensureRegistered()
        let now = Date()
        let data = AppGroupStore.load() ?? .placeholder

        var entries: [QuotaDeckEntry] = [QuotaDeckEntry(date: now, telemetry: data)]

        let horizon = now.addingTimeInterval(6 * 3600)
        let resetDates = data.allProviders
            .flatMap(\.windows)
            .compactMap(\.resetsAt)
            .filter { $0 > now && $0 <= horizon }
            .sorted()

        for rd in resetDates.prefix(4) {
            entries.append(QuotaDeckEntry(date: rd.addingTimeInterval(2), telemetry: data))
        }

        let nextRefresh = now.addingTimeInterval(15 * 60)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

struct QuotaDeckWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuotaDeckEntry

    var body: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        default:
            MediumWidgetView(entry: entry)
        }
    }
}

/// Small (164x164): Signature 电子牌 as unmistakable hero object on a pure Google studio tile.
struct SmallWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuotaDeckEntry

    var body: some View {
        let isGlass = renderingMode != .fullColor
        let now = entry.date
        let tightest = entry.telemetry.tightestWindow(at: now)
        let focusKind = tightest?.provider ?? .antigravity
        let snap = entry.telemetry.snapshot(for: focusKind)
        let pPct = snap.primaryWindow?.projectedRemainingPercent(at: now)
        let sPct = snap.secondaryWindow?.projectedRemainingPercent(at: now)
        let isReset = snap.primaryWindow?.isProjectedReset(at: now) ?? false
        let resetStr = DeckFormat.resetSummary(
            date: snap.primaryWindow?.resetsAt,
            estimatedReset: isReset,
            remainingPercent: pPct,
            now: now,
            includeCountdown: true
        )

        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Quota Deck")
                    .font(DeckFont.sans(10.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.inkSecondary)
                Spacer(minLength: 4)
                Text(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))
                    .font(DeckFont.sans(10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(DeckPalette.ink)
            }

            Spacer(minLength: 0)

            PixelLedDialView(
                weeklyPercent: pPct,
                fiveHourPercent: sPct,
                tag: focusKind.shortName,
                estimated: isReset,
                size: 100,
                monochromeGlass: isGlass
            )

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Text(focusKind.shortName)
                    .font(DeckFont.sans(10, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Text("·")
                    .foregroundStyle(DeckPalette.inkMuted)
                Text(resetStr == "已重置" || resetStr == "满额" ? resetStr : "\(resetStr)重置")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(isReset ? DeckPalette.accent : DeckPalette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .containerBackground(DeckPalette.canvas, for: .widget)
    }
}

/// Medium (344x164): Left physical 电子牌 + Right Google Material 3 flat 3-provider telemetry.
struct MediumWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuotaDeckEntry

    var body: some View {
        let isGlass = renderingMode != .fullColor
        let now = entry.date
        let tightest = entry.telemetry.tightestWindow(at: now)
        let focusKind = tightest?.provider ?? .antigravity
        let focusSnap = entry.telemetry.snapshot(for: focusKind)
        let pPct = focusSnap.primaryWindow?.projectedRemainingPercent(at: now)
        let sPct = focusSnap.secondaryWindow?.projectedRemainingPercent(at: now)

        HStack(spacing: 14) {
            PixelLedDialView(
                weeklyPercent: pPct,
                fiveHourPercent: sPct,
                tag: focusKind.shortName,
                estimated: focusSnap.primaryWindow?.isProjectedReset(at: now) ?? false,
                size: 110,
                monochromeGlass: isGlass
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))
                        .font(DeckFont.sans(18, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                    Spacer(minLength: 4)
                    Text("今日")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                VStack(spacing: 7) {
                    ForEach(entry.telemetry.allProviders, id: \.kind) { snap in
                        let win = snap.primaryWindow
                        let pct = win?.projectedRemainingPercent(at: now)
                        let isReset = win?.isProjectedReset(at: now) ?? false
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: win?.resetsAt,
                            estimatedReset: isReset,
                            now: now,
                            windowSeconds: win?.windowDurationSeconds ?? 7 * 86_400
                        )
                        let isSoon = win?.resetsAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
                        let cd = DeckFormat.resetSummary(
                            date: win?.resetsAt,
                            estimatedReset: isReset,
                            remainingPercent: pct,
                            now: now,
                            includeCountdown: true
                        )

                        HStack(spacing: 5) {
                            MiniQuotaRing(remainingPercent: pct, isActive: snap.kind == focusKind, size: 14, lineWidth: 2.0)
                            Text(snap.kind.shortName)
                                .font(DeckFont.sans(11.5, weight: .medium))
                                .foregroundStyle(DeckPalette.ink)
                                .frame(width: 39, alignment: .leading)
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            if let pct {
                                Text(DeckFormat.percent(pct, estimated: isReset))
                                    .font(DeckFont.sans(11.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                                    .frame(minWidth: 32, alignment: .trailing)
                                    .fixedSize(horizontal: true, vertical: false)
                            } else {
                                Text("--")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DeckPalette.inkMuted)
                                    .frame(minWidth: 32, alignment: .trailing)
                            }

                            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)

                            Text(cd)
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(isReset ? DeckPalette.accent : DeckPalette.inkSecondary)
                                .frame(minWidth: 46, alignment: .trailing)
                                .fixedSize(horizontal: true, vertical: false)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .containerBackground(DeckPalette.canvas, for: .widget)
    }
}

/// Large (344x344): Top Hero 电子牌 + Google summary, Bottom tonal Antigravity & 3-provider pool tray.
struct LargeWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: QuotaDeckEntry

    var body: some View {
        let isGlass = renderingMode != .fullColor
        let now = entry.date
        let tightest = entry.telemetry.tightestWindow(at: now)
        let fastest = entry.telemetry.fastestBurnWindow(at: now)
        let focusKind = tightest?.provider ?? .antigravity
        let focusSnap = entry.telemetry.snapshot(for: focusKind)
        let pPct = focusSnap.primaryWindow?.projectedRemainingPercent(at: now)
        let sPct = focusSnap.secondaryWindow?.projectedRemainingPercent(at: now)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                PixelLedDialView(
                    weeklyPercent: pPct,
                    fiveHourPercent: sPct,
                    tag: focusKind.shortName,
                    estimated: focusSnap.primaryWindow?.isProjectedReset(at: now) ?? false,
                    size: 112,
                    monochromeGlass: isGlass
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text("Quota Deck")
                        .font(DeckFont.sans(11.5, weight: .semibold))
                        .foregroundStyle(DeckPalette.inkMuted)

                    Text(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))
                        .font(DeckFont.sans(25, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DeckPalette.ink)
                        .tracking(-0.4)

                    Text("今日 \(DeckFormat.compactTokens(entry.telemetry.totalTodayTokens)) tokens")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkSecondary)

                    if let fastest {
                        Text("烧最快 \(fastest.provider.shortName) · 超前 \(Int(round(fastest.paceAheadPercent)))%")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.warn)
                            .padding(.top, 2)
                    } else if let tightest {
                        Text("最吃紧 \(tightest.provider.shortName) · 剩 \(DeckFormat.percent(tightest.remainingPercent))")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DeckPalette.accent)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Three-provider quick strip
            HStack(spacing: 8) {
                ForEach(entry.telemetry.allProviders, id: \.kind) { snap in
                    let pct = snap.primaryWindow?.projectedRemainingPercent(at: now)
                    let isReset = snap.primaryWindow?.isProjectedReset(at: now) ?? false
                    let cd = DeckFormat.resetSummary(
                        date: snap.primaryWindow?.resetsAt,
                        estimatedReset: isReset,
                        remainingPercent: pct,
                        now: now,
                        includeCountdown: true
                    )
                    HStack(spacing: 6) {
                        MiniQuotaRing(remainingPercent: pct, isActive: snap.kind == focusKind, size: 15, lineWidth: 2.0)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(snap.kind.shortName)
                                .font(DeckFont.sans(10.5, weight: .semibold))
                                .foregroundStyle(DeckPalette.ink)
                            Text(pct.map { DeckFormat.percent($0, estimated: isReset) } ?? cd)
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(DeckPalette.inkSecondary)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(widgetSurface(cornerRadius: 12, isGlass: isGlass))
                }
            }

            // Tonal Antigravity Account Pool Tray (zero stroke border)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Antigravity 账号池")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeckPalette.inkSecondary)
                    Spacer()
                    Text("\(entry.telemetry.agyHealthyBackupCount) 备用充裕")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                if entry.telemetry.agyAccounts.isEmpty {
                    Text("打开 Antigravity 插件后自动同步账号池")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                        .padding(.vertical, 8)
                } else {
                    ForEach(entry.telemetry.agyAccounts.prefix(5)) { acc in
                        let gw = acc.geminiWeeklyPercent
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            now: now
                        )
                        let isSoon = acc.geminiWeeklyResetAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
                        let cd = DeckFormat.resetSummary(
                            date: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            remainingPercent: gw,
                            now: now,
                            includeCountdown: true
                        )

                        HStack(spacing: 6) {
                            MiniQuotaRing(remainingPercent: gw, isActive: acc.isActive, size: 15, lineWidth: 2.0)
                            Text(acc.label)
                                .font(DeckFont.sans(11.5, weight: acc.isActive ? .semibold : .regular))
                                .foregroundStyle(DeckPalette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let gw {
                                Text(DeckFormat.percent(gw, estimated: acc.geminiWeeklyEstimatedReset))
                                    .font(DeckFont.sans(11.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(gw <= 40 ? DeckPalette.barColor(for: gw) : DeckPalette.ink)
                                    .frame(minWidth: 34, alignment: .trailing)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: acc.geminiWeeklyEstimatedReset)
                            Text(cd)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(acc.geminiWeeklyEstimatedReset ? DeckPalette.accent : DeckPalette.inkSecondary)
                                .frame(minWidth: 50, alignment: .trailing)
                                .fixedSize(horizontal: true, vertical: false)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(widgetSurface(cornerRadius: 16, isGlass: isGlass))
        }
        .padding(16)
        .containerBackground(DeckPalette.canvas, for: .widget)
    }

    @ViewBuilder
    private func widgetSurface(cornerRadius: CGFloat, isGlass: Bool) -> some View {
        if isGlass {
            // Low-alpha translucent tray for macOS Tinted/Clear/Monochrome desktop widgets so nested content stays crisp.
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 0.75)
                )
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(DeckPalette.surface)
        }
    }
}

@main
struct QuotaDeckWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuotaDeckWidget()
    }
}

struct QuotaDeckWidget: Widget {
    let kind = AppGroupStore.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuotaDeckProvider()) { entry in
            QuotaDeckWidgetEntryView(entry: entry)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("Quota Deck")
        .description("像素电子牌实时监控 Antigravity、Codex 与 Claude Code 剩余额度与重置倒计时。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
