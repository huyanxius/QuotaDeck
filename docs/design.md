# QuotaDeck 设计文档

## 1. 目标与范围

QuotaDeck 由两个职责分离、共享同一份本地脱敏快照契约的子系统组成：

1. **`agy-plugin/`（Antigravity 专属多账号监控与自动切号侧栏插件）**
   - 基于 MIT 协议的 `antigravity-account-switcher` v0.8.1 加密底座与 Hook/MCP/Worker 框架二次开发。
   - **修复 Antigravity 2.40.0+ `antigravity-unified` 切号失效**：适配 macOS Keychain `gemini / antigravity-unified` 与 `~/.gemini/antigravity-unified-session` 标记，保留客户端自有元数据与 `go-keyring-base64:` 编码，写后回读校验，缺失时 fail-closed，并清理 `credential-user-scope` 与 `needs-auth-cache.json`。
   - **一屏监控看板**：服务端提供单次聚合并行投影接口 `POST /api/dashboard`，前端按 Google 新设计主义与 `jiemian` 规范重做——无需逐号点击两次，首屏直接展示活跃号四桶进度与重置倒计时、全部备用号余量条/倒计时、排序切换、一键按余量切号与明面自动切号开关。
   - **零敏感脱敏导出**：每次状态更新原子落盘 `~/.local/share/quota-deck/agy-telemetry.json`（`0600`），不含任何 OAuth Token、密钥或完整邮箱。
   - **无缝继承旧账号库**：首次启动时若自身数据目录无 `vault.enc.json`，自动从旧版 `antigravity-account-switcher` 数据目录只读复制加密库与快照。

2. **`macos-app/`（macOS 原生轻量菜单栏宿主 + WidgetKit 桌面小组件）**
   - 纯 Swift + SwiftUI + WidgetKit（`QuotaDeck.app` + `QuotaDeckWidget.appex`），无 Electron、内存轻量。
   - 覆盖 **Antigravity + Codex + Claude Code** 三家：
     - **主展示**：各家真实剩余额度百分比 + SwiftUI 原生零耗电倒计时（`.relative`），绝不将订阅配额与虚拟 API 美元混同。
     - **次级明细**：按真实口径增量计算今日 Token 与 API 等效估值：
       - **Antigravity**：主读 `agy-telemetry.json`（脱离插件时直连 `daemon/hub_*.json` 调本地 `RetrieveUserQuotaSummary`）；只读 SQLite 增量扫 `~/.gemini/antigravity/conversations/*.db` 与 `antigravity-cli/conversations/*.db` 的 `gen_metadata`（解析 protobuf `#2/#3/#5/#9/#10/#11`，不重复累加 `#3` 与 `#9+#10`）。
       - **Codex**：读取 `~/.codex/sessions/**/rollout-*.jsonl` 最新 `rate_limits`（自适配单 7 天窗或双窗）并支持按需短跑 `codex app-server` 的 `account/rateLimits/read`；Token 优先解析 `token_usage_record`（`response_id` 去重），严格扣减 `cached_input` / `reasoning` 子集重叠。
       - **Claude Code**：通过 `~/.claude/statusline-command.sh` 旁路落盘官方注入的 `rate_limits.{five_hour, seven_day}` 到 `~/.local/share/quota-deck/claude-live.json`（零风控）；本地增量扫 `~/.claude/projects/**/*.jsonl`（过滤 `<synthetic>`，按 `message.id` 去重），精确区分 `ephemeral_1h_input_tokens`（2.0x）与 `ephemeral_5m_input_tokens`（1.25x），并按总上下文 `>200k` 正确触发长上下文阶梯价。

## 2. 共享脱敏快照契约（`~/.local/share/quota-deck/agy-telemetry.json`）

```json
{
  "v": 1,
  "updatedAt": "2026-12-15T10:00:00.000Z",
  "lsConnected": true,
  "activeAccountId": "uuid",
  "poolSummary": {
    "totalAccounts": 8,
    "healthyBackupCount": 6,
    "bestBackupId": "uuid",
    "earliestResetAt": "2026-12-15T12:30:00.000Z"
  },
  "accounts": [
    {
      "id": "uuid",
      "label": "20X",
      "maskedEmail": "wo***@example.com",
      "tierName": "Google AI Ultra",
      "isActive": true,
      "lastUsedAt": "2026-12-15T09:38:46.000Z",
      "source": "live",
      "capturedAt": "2026-12-15T10:00:00.000Z",
      "isStale": false,
      "estimatedAnyReset": false,
      "groups": [
        {
          "displayName": "Gemini Models",
          "buckets": [
            {
              "bucketId": "gemini-5h",
              "window": "5h",
              "remainingFraction": 0.993,
              "resetTime": "2026-12-15T14:00:00.000Z",
              "disabled": false,
              "estimatedReset": false
            }
          ]
        }
      ]
    }
  ]
}
```

## 3. 视觉设计原则（Google 新设计主义 × `jiemian`）

- 中性白/深灰层次表面 + 唯一强调色 Google Blue（`#1A73E8` / `#8AB4F8`），语义色仅用于进度条与低额告警。
- 零无意义装饰：无英文全大写眉标、无 emoji、无发光光晕、无容器套容器、无毛玻璃铺满。
- 读数为王：`Google Sans` + `PingFang SC`，所有数字统一 `tabular-nums`，三档清晰字阶，主角数字字重 `600`。
- 深浅色同步设计，自动跟随宿主与系统外观。
