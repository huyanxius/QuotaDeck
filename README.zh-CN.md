# Quota Deck

面向 **Antigravity 2.40+** 的多账号配额看板与安全切号插件，配套原生 **macOS 菜单栏状态应用与 WidgetKit 桌面小组件**，一站式实时监控 **Antigravity、Codex 与 Claude Code** 三端剩余额度、消耗步调与周重置倒计时。

[English](README.md)

<p align="center">
  <img src="docs/assets/plugin-stage-light.png" width="44%" alt="Quota Deck 白棚舞台" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/assets/plugin-stage-dark-alert.png" width="44%" alt="Quota Deck 黑棚舞台" />
</p>

## 核心特性

- **修复 macOS Antigravity 2.40+ 统一会话切号**：适配 2.40 迁移后的 `gemini / antigravity-unified` 钥匙串凭证与 `~/.gemini/antigravity-unified-session` 标记，采用原位 JSON 合并写入、清理过期 `id_token` 与 `credential-user-scope` / `needs-auth-cache.json` 缓存、写后回读强校验与 fail-closed 保护。
- **纯本地 Three.js 圆形像素 LED 舞台**：`64×64` 物理圆形点阵灯牌与磨砂斜切金属机壳，真实 VSM 柔影与动态棚拍聚光灯，支持纯净**白天 / 夜里**舞台无界切换；外圈主环展示 Weekly 周余量、内圈细环展示 5h 窗口，鼠标扫过账号行或切换 `Gemini / 3P` 时触发干脆的自左向右逐列扫描刷新。零外部 CDN，严格通过插件 CSP。
- **瑞士极简一屏账号表**：去冗余进度条与常驻按钮噪音，一屏直接看全账号池——左列 18px 微型周余量圆环、中列等宽百分比、右列 **7 格像素回血进度条（1 格 = 1 天）+ 纯倒计时**（鼠标悬停查看精确时刻）。
- **原生 macOS 菜单栏 + 桌面小组件**：稳态内存约 `90 MB`、空闲 `0%` CPU，覆盖 Antigravity / Codex / Claude Code 三端：
  - 系统菜单栏动态绘制模板圆环，一键切换显示「今日等效费用 / 最低余量 % / 仅圆环」。
  - 弹窗提供最吃紧窗口提示、消耗步调与预计用尽预警、近 7 日分端堆叠柱状图（支持切换费用 / Token），以及各端 Token 明细与 AGY 多账号池。
  - 原生 Small / Medium / Large 桌面小组件，采用同一套圆环与 7 格像素视觉语言。
  - 流式 C `fopen`/`getline` + 字节预过滤轻松处理数 GB 级 Codex / Claude 会话日志，准确区分 Claude 1h 缓存写入（`2×`）与 `>200k` 长上下文阶梯定价。
- **本地优先与隐私边界**：账号凭证留在本地 AES-256-GCM 加密库，向桌面端导出的快照彻底脱敏（零原邮箱与 Token）；Agent 自动切号受显式开关硬门禁保护。

## 快速安装

### 1. 安装 Antigravity 侧边栏插件

```bash
git clone https://github.com/huyanxius/QuotaDeck.git
cd QuotaDeck
./scripts/install-agy-plugin.sh
```

脚本会将插件安装到 `~/.gemini/config/plugins/quota-deck` 并自动重启 sidecar；若本机已有旧版 `antigravity-account-switcher` 加密库，首次启动会自动只读继承已保存账号。安装完成后在 Antigravity 侧边栏打开 **Quota Deck** 即可。

### 2. 编译安装 macOS 菜单栏应用与桌面小组件

需 macOS 14+ 与 Xcode 命令行工具（脚本会自动探测本机钥匙串中的 `Apple Development` 证书用于 WidgetKit App Group 签名，也可通过环境变量 `QUOTADECK_SIGN_ID` / `QUOTADECK_TEAM_ID` 指定）：

```bash
./scripts/install-macos-app.sh
```

脚本会编译并由内向外签名 `QuotaDeck.app` 与 `QuotaDeckWidget.appex`，注册 WidgetKit 扩展并自动启动菜单栏图标。随后右键 macOS 桌面 -> **编辑小组件** -> 搜索 **Quota Deck** 即可添加小、中、大三种尺寸桌面小组件。

## 本地测试

```bash
# Antigravity 插件全量单测（139 项）
node --test agy-plugin/sidecars/switcher/test/*.test.mjs

# macOS 核心采集与定价单测
cd macos-app && swift test
```

## 开源致谢与协议

- Antigravity 插件底层加密库、sidecar 通信框架与 MCP/Hook 守护体系基于 MIT 协议的 [moon16u/antigravity-account-switcher](https://github.com/moon16u/antigravity-account-switcher) 演进而来。
- macOS 2.40 统一钥匙串切号细节参考了 [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) 的社区验证。

本项目以 [MIT License](LICENSE) 开源。
