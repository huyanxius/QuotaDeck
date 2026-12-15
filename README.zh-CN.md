# Quota Deck

面向 **Antigravity 2.40+ / 2.41** 的多账号配额看板与安全切号插件，配套原生 **macOS 菜单栏状态应用与 WidgetKit 桌面小组件**，一站式实时监控 **Antigravity、Codex 与 Claude Code** 三端剩余额度、消耗步调与周重置倒计时。

[English](README.md)

<p align="center">
  <img src="docs/assets/plugin-stage-light.png" width="44%" alt="Quota Deck 白棚舞台" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/assets/plugin-stage-dark-alert.png" width="44%" alt="Quota Deck 黑棚低额告警舞台" />
</p>

## 核心特性

- **修复 macOS Antigravity 2.40+ / 2.41 统一会话切号**：适配 2.40+ 迁移后的 `gemini / antigravity-unified` 钥匙串凭证、`~/.gemini/antigravity-unified-session` 标记与双槽 `slottedTokenStorage`，支持新旧 OAuth 槽位双向同步、原位 JSON 合并写入、清理过期 `id_token` 与 `credential-user-scope` / `needs-auth-cache.json` 缓存、写后回读强校验与 fail-closed 保护。
- **零摩尔纹 RGSS 64×64 圆形像素 LED 舞台**：纯本地 Three.js `64×64` 物理圆形点阵灯牌与磨砂斜切金属机壳，真实 VSM 柔影与动态棚拍聚光灯，支持纯净**白天 / 夜里**舞台无界切换；外圈主环展示 Weekly 周余量、内圈细环展示 5h 窗口并按阈值动态变色，鼠标扫过账号行或切换 `Gemini / 3P` 时触发自左向右逐列扫描刷新。零外部 CDN，严格通过插件 CSP。
- **一屏账号池、30 秒自动刷新与一键唤醒队列**：左列 18px 微型圆环、中列等宽百分比、右列 **7 格像素回血进度条（1 格 = 1 天）+ 纯倒计时**；内置 30 秒后台静默自刷、本地 Antigravity 用量统计（今日 / 7 天 / 30 天 / 全部），以及基于官方 `agy` CLI 1-token 探针的**一键唤醒队列**（自动唤醒已重置账号开启新周期并切回当前账号）。
- **原生 macOS 菜单栏 + 桌面小组件 + 哑光立体图标**：稳态内存约 `90 MB`、空闲 `0%` CPU，采用 Google Material 3 色调层级与原生 2× Retina `64×64` CoreGraphics 像素电子牌，覆盖 Antigravity / Codex / Claude Code 三端：
  - 系统菜单栏原生双环指示器，支持一键切换「双环 / 最低余量 / 今日费用」；通过独立用户 LaunchAgent 启动，解决 **macOS 26 Tahoe** 继承 IDE 子进程导致的顶栏图标隐藏问题。
  - 看板内置总览与多月统计页（今日 24h / 7 天 / 30 天 / 全部堆叠柱状图、18 周活跃热力图、按月汇总、模型分布，以及多月本地缓存与 Codex SQLite 历史回填）。
  - 原生 Small / Medium / Large 桌面小组件，与哑光雕塑感 3D 应用图标保持同一套设计语言。
- **本地优先与隐私边界**：账号凭证留在本地 AES-256-GCM 加密库，向桌面端导出的快照彻底脱敏（零原邮箱与 Token）；Agent 自动切号受显式开关硬门禁保护。

<p align="center">
  <img src="docs/assets/macos-menubar-dashboard.png" width="92%" alt="Quota Deck macOS 菜单栏浅色总览与深色统计看板" />
</p>

<p align="center">
  <img src="docs/assets/macos-widgets-showcase.png" width="84%" alt="Quota Deck macOS 桌面小组件与哑光立体 3D 图标" />
</p>

## 快速安装

### 方式一：直接下载 `v1.1.0` 预编译安装包

前往 [GitHub Releases](https://github.com/huyanxius/QuotaDeck/releases/latest) 下载对应压缩包：

1. **Antigravity 侧边栏插件（`quota-deck-agy-plugin-v1.1.0.tar.gz`）**：

```bash
mkdir -p ~/.gemini/config/plugins/quota-deck
tar -xzf quota-deck-agy-plugin-v1.1.0.tar.gz --strip-components=1 -C ~/.gemini/config/plugins/quota-deck
```

重启 Antigravity（或重新打开侧边栏 **Quota Deck**）。若本机已有旧版 `antigravity-account-switcher` 加密库，首次启动会自动只读继承已保存账号。

2. **macOS 菜单栏应用（`QuotaDeck-macos-v1.1.0.zip`）**：

解压后将 `QuotaDeck.app` 拖入 `/Applications/`。因预编译发行包采用 ad-hoc 签名，首次打开若触发 macOS 门禁提示，可先清理隔离属性：

```bash
xattr -cr /Applications/QuotaDeck.app
open /Applications/QuotaDeck.app
```

> **WidgetKit 小组件签名说明**：macOS WidgetKit 扩展需通过本机 `Apple Development` 证书签名才能持久化共享 App Group 容器。如需完整使用桌面小组件联动与 LaunchAgent 开机自启，推荐使用下方源码编译脚本一键签名安装。

### 方式二：从源码一键编译安装

```bash
git clone https://github.com/huyanxius/QuotaDeck.git
cd QuotaDeck

# 1. 安装 Antigravity 侧边栏插件并自动重启 sidecar
./scripts/install-agy-plugin.sh

# 2. 编译、由内向外签名（自动探测本机 Apple Development 证书，或传 QUOTADECK_ADHOC=1 匿名签名）、
#    注册 WidgetKit 扩展并通过用户 LaunchAgent 启动菜单栏图标
./scripts/install-macos-app.sh
```

安装完成后右键 macOS 桌面 -> **编辑小组件** -> 搜索 **Quota Deck** 即可添加小、中、大三种尺寸桌面小组件。

## 本地测试与构建

```bash
# Antigravity 插件全量单测（144 项）
node --test agy-plugin/sidecars/switcher/test/*.test.mjs

# macOS 核心采集与定价单测（需 Xcode）
cd macos-app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# 构建无个人 Team ID 残留的可分发匿名签名应用
QUOTADECK_ADHOC=1 ./scripts/build-macos-app.sh
```

## 开源致谢与协议

- Antigravity 插件底层加密库、sidecar 通信框架与 MCP/Hook 守护体系基于 MIT 协议的 [moon16u/antigravity-account-switcher](https://github.com/moon16u/antigravity-account-switcher) 演进而来。
- macOS 2.40+ 统一钥匙串切号细节参考了 [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) 的社区验证。

本项目以 [MIT License](LICENSE) 开源。
