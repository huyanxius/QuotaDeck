import SwiftUI
import WidgetKit

struct QuotaDeckEntry: TimelineEntry {
    let date: Date
    let telemetry: DesktopTelemetry
}

struct QuotaDeckProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuotaDeckEntry {
        QuotaDeckEntry(date: Date(), telemetry: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaDeckEntry) -> Void) {
        let data = AppGroupStore.load() ?? .placeholder
        completion(QuotaDeckEntry(date: Date(), telemetry: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaDeckEntry>) -> Void) {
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

private struct SmallWidgetView: View {
    let entry: QuotaDeckEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quota Deck")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                Text(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(DeckPalette.inkSecondary)
            }

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                ForEach(entry.telemetry.allProviders, id: \.kind) { snap in
                    let win = snap.primaryWindow
                    let pct = win?.projectedRemainingPercent(at: entry.date)
                    let isReset = win?.isProjectedReset(at: entry.date) ?? false
                    let cd = DeckFormat.resetSummary(
                        date: win?.resetsAt,
                        estimatedReset: isReset,
                        remainingPercent: pct,
                        now: entry.date,
                        includeCountdown: true
                    )

                    HStack(spacing: 8) {
                        MiniQuotaRing(remainingPercent: pct, isActive: snap.connected, size: 17, lineWidth: 2.1)
                        Text(snap.kind.shortName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DeckPalette.ink)
                        Spacer(minLength: 2)
                        if let pct {
                            Text(DeckFormat.percent(pct, estimated: isReset))
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(pct <= 40 ? DeckPalette.barColor(for: pct) : DeckPalette.ink)
                        } else {
                            Text("--")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DeckPalette.inkMuted)
                        }
                        Text(cd)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(isReset ? DeckPalette.accent : DeckPalette.inkMuted)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .containerBackground(DeckPalette.canvas, for: .widget)
    }
}

private struct MediumWidgetView: View {
    let entry: QuotaDeckEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quota Deck")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                Text("今日 \(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(DeckPalette.inkSecondary)
            }

            HStack(spacing: 10) {
                ForEach(entry.telemetry.allProviders, id: \.kind) { snap in
                    MediumDialCard(snapshot: snap, now: entry.date)
                }
            }
        }
        .padding(14)
        .containerBackground(DeckPalette.canvas, for: .widget)
    }
}

private struct MediumDialCard: View {
    let snapshot: ProviderSnapshot
    let now: Date

    var body: some View {
        let primary = snapshot.primaryWindow
        let secondary = snapshot.secondaryWindow
        let pct = primary?.projectedRemainingPercent(at: now)
        let secPct = secondary?.projectedRemainingPercent(at: now)
        let isReset = primary?.isProjectedReset(at: now) ?? false
        let elapsed = DeckFormat.elapsedDays(
            resetsAt: primary?.resetsAt,
            estimatedReset: isReset,
            now: now,
            windowSeconds: primary?.windowDurationSeconds ?? 7 * 86_400
        )
        let isSoon = primary?.resetsAt.map { $0.timeIntervalSince(now) > 0 && $0.timeIntervalSince(now) < 86_400 } ?? false
        let cd = DeckFormat.resetSummary(
            date: primary?.resetsAt,
            estimatedReset: isReset,
            remainingPercent: pct,
            now: now,
            includeCountdown: true
        )

        VStack(spacing: 6) {
            Text(snapshot.kind.shortName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DeckPalette.ink)

            DialQuotaRing(
                remainingPercent: pct,
                secondaryPercent: secPct,
                estimated: isReset,
                size: 48
            )

            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: isReset)

            Text(cd)
                .font(.system(size: 10, weight: isSoon ? .medium : .regular).monospacedDigit())
                .foregroundStyle(isReset ? DeckPalette.accent : (isSoon ? DeckPalette.ink : DeckPalette.inkSecondary))
                .lineLimit(1)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DeckPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DeckPalette.hairline, lineWidth: 1)
        )
    }
}

private struct LargeWidgetView: View {
    let entry: QuotaDeckEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Quota Deck")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DeckPalette.ink)
                Spacer()
                Text("\(DeckFormat.compactTokens(entry.telemetry.totalTodayTokens)) · \(DeckFormat.usd(entry.telemetry.totalTodayEstimatedUsd))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(DeckPalette.inkSecondary)
            }

            HStack(spacing: 10) {
                ForEach(entry.telemetry.allProviders, id: \.kind) { snap in
                    MediumDialCard(snapshot: snap, now: entry.date)
                }
            }
            .frame(height: 116)

            Divider().overlay(DeckPalette.hairline)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Antigravity 账号池")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeckPalette.inkSecondary)
                    Spacer()
                    Text("\(entry.telemetry.agyHealthyBackupCount) 备用充裕")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(DeckPalette.inkMuted)
                }

                if entry.telemetry.agyAccounts.isEmpty {
                    Text("打开 Quota Deck 侧栏插件后自动同步账号池")
                        .font(.system(size: 11))
                        .foregroundStyle(DeckPalette.inkMuted)
                } else {
                    ForEach(entry.telemetry.agyAccounts.prefix(5)) { acc in
                        let gw = acc.geminiWeeklyPercent
                        let elapsed = DeckFormat.elapsedDays(
                            resetsAt: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            now: entry.date
                        )
                        let isSoon = acc.geminiWeeklyResetAt.map { $0.timeIntervalSince(entry.date) > 0 && $0.timeIntervalSince(entry.date) < 86_400 } ?? false
                        let cd = DeckFormat.resetSummary(
                            date: acc.geminiWeeklyResetAt,
                            estimatedReset: acc.geminiWeeklyEstimatedReset,
                            remainingPercent: gw,
                            now: entry.date,
                            includeCountdown: true
                        )

                        HStack(spacing: 8) {
                            MiniQuotaRing(remainingPercent: gw, isActive: acc.isActive, size: 15, lineWidth: 1.9)
                            Text(acc.label)
                                .font(.system(size: 11.5, weight: acc.isActive ? .semibold : .regular))
                                .foregroundStyle(DeckPalette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let gw {
                                Text(DeckFormat.percent(gw, estimated: acc.geminiWeeklyEstimatedReset))
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(gw <= 40 ? DeckPalette.barColor(for: gw) : DeckPalette.ink)
                                    .frame(width: 38, alignment: .trailing)
                            }
                            ResetPipsBar(elapsedDays: elapsed, isSoon: isSoon, isReady: acc.geminiWeeklyEstimatedReset)
                            Text(cd)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(acc.geminiWeeklyEstimatedReset ? DeckPalette.accent : DeckPalette.inkSecondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .containerBackground(DeckPalette.canvas, for: .widget)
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
        .configurationDisplayName("Quota Deck")
        .description("实时监控 Antigravity、Codex 与 Claude Code 剩余额度及重置倒计时。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
