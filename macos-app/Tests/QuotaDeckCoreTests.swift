import Foundation
import XCTest
@testable import QuotaDeckCore

final class QuotaDeckCoreTests: XCTestCase {
    func testClaudePricingDistinguishes1hCacheAndLongContext() {
        // Opus 4.5+/5.5 standard 1h cache write = $10/M (2x $5), NOT legacy $30/M
        let modern1h = PricingEngine.estimateCostUsd(
            model: "claude-opus-5-5",
            netInput: 10,
            cachedRead: 0,
            cacheWrite5m: 0,
            cacheWrite1h: 100_000,
            totalOutput: 0
        )
        XCTAssertEqual(modern1h, 1.0, accuracy: 0.001)

        // Legacy Opus 4.1 retains $15/$75 base -> 1h cache write = $30/M
        let legacy1h = PricingEngine.estimateCostUsd(
            model: "claude-opus-4-1",
            netInput: 10,
            cachedRead: 0,
            cacheWrite5m: 0,
            cacheWrite1h: 100_000,
            totalOutput: 0
        )
        XCTAssertEqual(legacy1h, 3.0, accuracy: 0.001)

        // >200k total context (mostly cachedRead) must trigger 2x input/cache & 1.5x output multipliers
        let longCtx = PricingEngine.estimateCostUsd(
            model: "claude-sonnet-5-5",
            netInput: 2,
            cachedRead: 250_000,
            cacheWrite5m: 0,
            cacheWrite1h: 10_000,
            totalOutput: 1_000
        )
        // Base sonnet: cacheRead 0.3/M * 2 = 0.6/M -> 0.15; cw1h 6.0/M * 2 = 12/M -> 0.12; out 15/M * 1.5 = 22.5/M -> 0.0225
        XCTAssertEqual(longCtx, 0.15 + 0.12 + 0.0225, accuracy: 0.0005)
    }

    func testClaudeJsonlDeduplicatesStreamingAndParses1hCache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let nowIso = ISO8601DateFormatter().string(from: Date())
        let jsonl = """
        {"type":"assistant","timestamp":"\(nowIso)","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":5,"cache_read_input_tokens":50000,"cache_creation_input_tokens":10000,"cache_creation":{"ephemeral_1h_input_tokens":10000,"ephemeral_5m_input_tokens":0},"output_tokens":100}}}
        {"type":"assistant","timestamp":"\(nowIso)","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":5,"cache_read_input_tokens":50000,"cache_creation_input_tokens":10000,"cache_creation":{"ephemeral_1h_input_tokens":10000,"ephemeral_5m_input_tokens":0},"output_tokens":400}}}
        {"type":"assistant","timestamp":"\(nowIso)","message":{"id":"msg_syn","model":"<synthetic>","usage":{"input_tokens":999,"output_tokens":999}}}
        {"type":"assistant","timestamp":"\(nowIso)","message":{"id":"msg_3p","model":"deepseek-v4-pro","usage":{"input_tokens":999,"output_tokens":999}}}
        """
        let file = dir.appendingPathComponent("session.jsonl")
        try jsonl.write(to: file, atomically: true, encoding: .utf8)

        let stats = ClaudeCollector.parseProjectJsonl(
            url: file,
            dayStart: Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        )
        XCTAssertEqual(stats.requestCount, 1)
        XCTAssertEqual(stats.outputTokens, 400)
        XCTAssertEqual(stats.cacheWrite1hTokens, 10_000)
        XCTAssertEqual(stats.cacheWrite5mTokens, 0)
        XCTAssertEqual(stats.cachedReadTokens, 50_000)
    }

    func testCodexModernUsageDeduplicatesAndSubtractsCachedSubset() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let nowIso = ISO8601DateFormatter().string(from: Date())
        let futureEpoch = Int(Date().timeIntervalSince1970) + 3600
        let jsonl = """
        {"type":"token_usage_record","timestamp":"\(nowIso)","payload":{"response_id":"resp_1","model":"gpt-6.3-astra","usage":{"input_tokens":100000,"cached_input_tokens":90000,"cache_write_input_tokens":5000,"output_tokens":1000,"reasoning_output_tokens":300}}}
        {"type":"token_usage_record","timestamp":"\(nowIso)","payload":{"response_id":"resp_1","model":"gpt-6.3-astra","usage":{"input_tokens":100000,"cached_input_tokens":90000,"cache_write_input_tokens":5000,"output_tokens":1000,"reasoning_output_tokens":300}}}
        {"type":"event_msg","timestamp":"\(nowIso)","payload":{"type":"token_count","rate_limits":{"plan_type":"prolite","primary":{"used_percent":22.5,"window_minutes":10080,"resets_at":\(futureEpoch)},"secondary":null}}}
        """
        let file = dir.appendingPathComponent("rollout-test.jsonl")
        try jsonl.write(to: file, atomically: true, encoding: .utf8)

        let res = CodexCollector.parseSessionFile(
            url: file,
            dayStart: Calendar.current.startOfDay(for: Date()).timeIntervalSince1970,
            collectDaily: true
        )
        XCTAssertEqual(res.stats.requestCount, 1)
        XCTAssertEqual(res.stats.inputTokens, 10_000) // 100k - 90k cached subset
        XCTAssertEqual(res.stats.cachedReadTokens, 90_000)
        XCTAssertEqual(res.stats.cacheWrite5mTokens, 5_000)
        XCTAssertEqual(res.stats.outputTokens, 1_000) // includes reasoning, never double-counted
        XCTAssertEqual(res.stats.reasoningTokens, 300)

        XCTAssertEqual(res.rateLimits?.planType, "prolite")
        XCTAssertEqual(res.rateLimits?.windows.count, 1)
        XCTAssertEqual(res.rateLimits?.windows.first?.label, "7天")
        XCTAssertEqual(res.rateLimits?.windows.first?.remainingPercent ?? 0, 77.5, accuracy: 0.01)

        // Verify Codex pricing differentiates Astra ($5/$25/$0.50) vs Sol ($1.25/$10/$0.125)
        let astraCost = PricingEngine.estimateCostUsd(
            model: "gpt-6.3-astra",
            netInput: 1_000_000,
            cachedRead: 10_000_000,
            cacheWrite5m: 0,
            cacheWrite1h: 0,
            totalOutput: 100_000
        )
        XCTAssertEqual(astraCost, 5.0 + 5.0 + 2.5, accuracy: 0.01)

        let solCost = PricingEngine.estimateCostUsd(
            model: "gpt-6.2-sol",
            netInput: 1_000_000,
            cachedRead: 10_000_000,
            cacheWrite5m: 0,
            cacheWrite1h: 0,
            totalOutput: 100_000
        )
        XCTAssertEqual(solCost, 1.25 + 1.25 + 1.0, accuracy: 0.01)
    }

    func testAntigravityProtoParsingDoesNotDoubleCountTotalOutput() {
        func encodeVarint(_ value: UInt64) -> [UInt8] {
            var v = value
            var out: [UInt8] = []
            repeat {
                var byte = UInt8(v & 0x7F)
                v >>= 7
                if v != 0 { byte |= 0x80 }
                out.append(byte)
            } while v != 0
            return out
        }
        func encodeVarintField(_ num: UInt64, _ val: UInt64) -> [UInt8] {
            encodeVarint((num << 3) | 0) + encodeVarint(val)
        }
        func encodeBytesField(_ num: UInt64, _ payload: [UInt8]) -> [UInt8] {
            encodeVarint((num << 3) | 2) + encodeVarint(UInt64(payload.count)) + payload
        }

        // Build usage (#4): #2 newIn=500, #3 totalOut=10180, #5 cacheRead=161928, #9 textOut=6273, #10 reasoning=3907, #11 respId="r1"
        let usage = encodeVarintField(2, 500)
            + encodeVarintField(3, 10180)
            + encodeVarintField(5, 161928)
            + encodeVarintField(9, 6273)
            + encodeVarintField(10, 3907)
            + encodeBytesField(11, Array("r1".utf8))
        let ts = encodeVarintField(1, 1797350000)
        let meta = encodeBytesField(4, ts)
        let chat = encodeBytesField(19, Array("gemini-4-neon".utf8))
            + encodeBytesField(9, meta)
            + encodeBytesField(4, usage)
        let root = Data(encodeBytesField(1, chat))

        let parsed = AntigravityCollector.parseGenMetadataProto(root)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.model, "gemini-4-neon")
        XCTAssertEqual(parsed?.timestampSec, 1797350000)
        XCTAssertEqual(parsed?.newInput, 500)
        XCTAssertEqual(parsed?.totalOutput, 10180)
        XCTAssertEqual(parsed?.cacheRead, 161928)
        XCTAssertEqual(parsed?.textOutput, 6273)
        XCTAssertEqual(parsed?.reasoningOutput, 3907)
        XCTAssertEqual(parsed?.responseId, "r1")
    }

    func testWindowInsightsAndDailyTrendAggregation() {
        let now = Date()
        let codexSnap = ProviderSnapshot(
            kind: .codex,
            connected: true,
            accountLabel: "Codex",
            tierLabel: "Pro",
            sourceLabel: "会话",
            updatedAt: now,
            windows: [
                // 1 day elapsed out of 7 (~14.3%), yet 40% used -> ~25.7% ahead of pace
                QuotaWindow(id: "codex-weekly", label: "7天", remainingPercent: 60, resetsAt: now.addingTimeInterval(6 * 86_400)),
            ]
        )
        let agySnap = ProviderSnapshot(
            kind: .antigravity,
            connected: true,
            accountLabel: "Main",
            tierLabel: "Ultra",
            sourceLabel: "实时",
            updatedAt: now,
            windows: [
                QuotaWindow(id: "gemini-weekly", label: "周", remainingPercent: 95, resetsAt: now.addingTimeInterval(6 * 86_400)),
            ]
        )
        let claudeSnap = ProviderSnapshot(
            kind: .claude,
            connected: true,
            accountLabel: "Claude",
            tierLabel: "Max",
            sourceLabel: "实时",
            updatedAt: now,
            windows: [
                QuotaWindow(id: "claude-7d", label: "7天", remainingPercent: 80, resetsAt: now.addingTimeInterval(4 * 86_400)),
            ]
        )
        let telemetry = DesktopTelemetry(antigravity: agySnap, codex: codexSnap, claude: claudeSnap)

        let tightest = telemetry.tightestWindow(at: now)
        XCTAssertEqual(tightest?.provider, .codex)
        XCTAssertEqual(tightest?.remainingPercent ?? 0, 60, accuracy: 0.1)

        let fastest = telemetry.fastestBurnWindow(at: now)
        XCTAssertEqual(fastest?.provider, .codex)
        XCTAssertGreaterThan(fastest?.paceAheadPercent ?? 0, 20)
        XCTAssertNotNil(fastest?.projectedDepletionSeconds)

        let trend = DesktopTelemetry.buildDailyTrend(
            now: now,
            days: 7,
            agyByDay: [:],
            codexByDay: [:],
            claudeByDay: [:]
        )
        XCTAssertEqual(trend.count, 7)
        XCTAssertEqual(trend.last?.label, "今天")
    }

    func testFullDailyHistoryMonthlyRollupAndDiskCache() throws {
        let now = Date()
        let agyByDay: [String: DailyUsageStats] = [
            "2026-10-12": DailyUsageStats(inputTokens: 1_000, outputTokens: 500, estimatedApiCostUsd: 12.5, requestCount: 3),
            "2026-11-05": DailyUsageStats(inputTokens: 2_000, outputTokens: 1_000, estimatedApiCostUsd: 25.0, requestCount: 5),
        ]
        let claudeByDay: [String: DailyUsageStats] = [
            "2026-11-05": DailyUsageStats(inputTokens: 500, outputTokens: 200, estimatedApiCostUsd: 8.0, requestCount: 2),
        ]

        let full = DesktopTelemetry.buildFullDailyHistory(
            now: now,
            agyByDay: agyByDay,
            codexByDay: [:],
            claudeByDay: claudeByDay
        )
        let snap = ProviderSnapshot(kind: .antigravity, connected: true, accountLabel: "A", tierLabel: "", sourceLabel: "", updatedAt: now, windows: [])
        let telemetry = DesktopTelemetry(
            antigravity: snap,
            codex: ProviderSnapshot(kind: .codex, connected: false, accountLabel: "C", tierLabel: "", sourceLabel: "", updatedAt: nil, windows: []),
            claude: ProviderSnapshot(kind: .claude, connected: false, accountLabel: "CL", tierLabel: "", sourceLabel: "", updatedAt: nil, windows: []),
            dailyHistory: full
        )

        XCTAssertEqual(telemetry.allTimeTotalCostUsd, 45.5, accuracy: 0.01)
        XCTAssertEqual(telemetry.activeDayCount, 2)
        let months = telemetry.monthlyRollup()
        XCTAssertEqual(months.map(\.monthKey), ["2026-10", "2026-11"])
        XCTAssertEqual(months.last?.totalCostUsd ?? 0, 33.0, accuracy: 0.01)
        XCTAssertEqual(telemetry.dailySeries(days: 30, now: now).count, 30)

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qd-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let cache1 = HistoryFileCache(fileURL: tmp)
        cache1.store(path: "k", entry: .init(mtime: 1234.5, size: 99, byDay: agyByDay))
        cache1.flushIfNeeded()

        let cache2 = HistoryFileCache(fileURL: tmp)
        let hit = cache2.lookup(path: "k", mtime: 1234.5, size: 99)
        XCTAssertEqual(hit?.byDay["2026-10-12"]?.estimatedApiCostUsd ?? 0, 12.5, accuracy: 0.001)
        XCTAssertNil(cache2.lookup(path: "k", mtime: 1234.5, size: 100))
    }
}
