# Quota Deck

Multi-account quota dashboard and safe session switcher for **Antigravity 2.40+ / 2.41**, paired with a native **macOS Menu Bar app and WidgetKit desktop widgets** monitoring **Antigravity, Codex, and Claude Code** together.

[中文文档](README.zh-CN.md)

<p align="center">
  <img src="docs/assets/plugin-stage-light.png" width="44%" alt="Quota Deck light studio stage" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/assets/plugin-stage-dark-alert.png" width="44%" alt="Quota Deck dark studio stage with 5h/weekly alert" />
</p>

## Why Quota Deck

- **Restores macOS Antigravity 2.40+ / 2.41 Account Switching**: Antigravity 2.40+ migrated macOS credentials from `gemini / antigravity` to `gemini / antigravity-unified` with the `~/.gemini/antigravity-unified-session` marker and dual-slot `slottedTokenStorage`. Quota Deck mirrors both unified and legacy OAuth slots bidirectionally, merges JSON in-place inside Keychain while preserving client metadata, clears stale `id_token` and session caches (`credential-user-scope`, `needs-auth-cache.json`), verifies readback after every write, and fails closed if credentials are unavailable.
- **Zero-Moiré RGSS 64×64 Pixel LED Circular Dial**: Self-contained local Three.js `64×64` dot-matrix LED display housed in a beveled matte cabinet with dynamic VSM studio lighting, `Day` / `Night` stages, dual concentric rings (Weekly outer arc + 5h inner threshold ring with dynamic blue/amber/red color), and left-to-right column-wipe transitions on hover or `Gemini / 3P` switching — zero external CDN requests under strict CSP.
- **One-Screen Account Pool, 30s Auto-Refresh & Wakeup Queue**: Every account stays visible on one screen with 18px weekly progress rings, 7-day pixel reset pips (`1 pip = 1 day`), and countdown timers. Includes **30s background auto-refresh**, **local Antigravity usage analytics** (`Today / 7d / 30d / All`), and a **one-click wakeup queue** (`agy` CLI 1-token probe to kick off fresh 5h/weekly cycles on reset accounts and return to your active account).
- **Native macOS Menu Bar + WidgetKit + Sculpted Matte 3D Icon**: Lightweight SwiftUI monitor (`~90 MB` steady RSS, `0%` idle CPU) rendered with a Google Material 3 studio palette (`#FFFFFF` / `#F0F4F9` light, `#131314` / `#1E1F20` dark) and native 2× Retina `64×64` CoreGraphics pixel LED dial:
  - Dynamic menu bar dual-ring indicator (`Ring Only / Lowest % / Today's Cost`), launched via a per-user LaunchAgent so **macOS 26 Tahoe** preserves menu bar visibility independently of IDE child processes.
  - Multi-tab overview and analytics (`Today 24h / 7d / 30d / All` stacked bars, 18-week activity heatmap, monthly rollup, top models, and multi-month local history cache with Codex SQLite backfill).
  - Native `Small`, `Medium`, and `Large` macOS desktop widgets sharing the same ring and 7-pip visual language, paired with a sculpted matte 3D AppIcon.
- **Local-First Security**: Credentials remain in a local AES-256-GCM vault with zero raw tokens or full emails exported to the desktop widget telemetry mirror. Autonomous agent switching stays hard-gated behind an explicit opt-in toggle (`autoSwitchEnabled`).

<p align="center">
  <img src="docs/assets/macos-menubar-dashboard.png" width="92%" alt="Quota Deck macOS Menu Bar Material 3 Light & Dark Dashboard" />
</p>

<p align="center">
  <img src="docs/assets/macos-widgets-showcase.png" width="84%" alt="Quota Deck macOS WidgetKit Desktop Widgets and Matte 3D App Icon" />
</p>

## Quick Start

### Option A: Prebuilt Release (`v1.1.0`)

Download the latest release assets from [GitHub Releases](https://github.com/huyanxius/QuotaDeck/releases/latest):

1. **Antigravity Plugin (`quota-deck-agy-plugin-v1.1.0.tar.gz`)**:

```bash
mkdir -p ~/.gemini/config/plugins/quota-deck
tar -xzf quota-deck-agy-plugin-v1.1.0.tar.gz --strip-components=1 -C ~/.gemini/config/plugins/quota-deck
```

Restart Antigravity (or reopen the **Quota Deck** side pane). Existing encrypted accounts from `antigravity-account-switcher` are inherited read-only on first run without modifying legacy data.

2. **macOS Menu Bar App (`QuotaDeck-macos-v1.1.0.zip`)**:

Unzip `QuotaDeck-macos-v1.1.0.zip` and drag `QuotaDeck.app` to `/Applications/`. Because the prebuilt release binary is ad-hoc signed, clear the quarantine attribute before first launch if macOS Gatekeeper prompts:

```bash
xattr -cr /Applications/QuotaDeck.app
open /Applications/QuotaDeck.app
```

> **Note on WidgetKit & App Groups**: macOS WidgetKit extensions share App Group containers only when signed with an `Apple Development` certificate. If you want desktop widgets synced via App Group or LaunchAgent auto-start on macOS 26 Tahoe, build from source with `./scripts/install-macos-app.sh` below.

### Option B: Build & Install from Source

```bash
git clone https://github.com/huyanxius/QuotaDeck.git
cd QuotaDeck

# 1. Install the Antigravity sidebar plugin & restart sidecar
./scripts/install-agy-plugin.sh

# 2. Compile, sign (auto-detects local Apple Development cert, or set QUOTADECK_ADHOC=1),
#    register WidgetKit extension, and launch via user LaunchAgent
./scripts/install-macos-app.sh
```

Right-click your macOS desktop -> **Edit Widgets** -> search **Quota Deck** to add Small, Medium, or Large widgets.

### Optional: Claude Code Live Rate-Limit Mirror

To stream official Claude Code 5h / 7-day rate limits into the macOS monitor, mirror `rate_limits` from your Claude Code `statusline` hook into `~/.local/share/quota-deck/claude-live.json` (`resetsAt` accepts Unix epoch seconds or milliseconds):

```json
{
  "updatedAt": "2026-12-16T03:00:00Z",
  "model": "claude-sonnet-4",
  "fiveHour": { "usedPercent": 16, "resetsAt": 1797396000 },
  "sevenDay": { "usedPercent": 38, "resetsAt": 1797741600 }
}
```

## Repository Layout

```text
QuotaDeck/
├── agy-plugin/                 # Antigravity 2.40+/2.41 sidecar plugin, MCP server & vault
│   ├── sidecars/switcher/
│   │   ├── public/             # Strict-CSP web dashboard & bundled Three.js stage
│   │   ├── stage-src/          # Three.js RGSS LED shader, pixel font & studio lighting
│   │   ├── token-store.mjs     # macOS antigravity-unified & slottedTokenStorage store
│   │   ├── vault.mjs           # AES-256-GCM vault & read-only legacy migration
│   │   ├── local-usage.mjs     # Read-only Antigravity conversation DB usage aggregator
│   │   ├── telemetry.mjs       # Sanitized telemetry exporter for macOS widget
│   │   └── test/               # 144 unit & integration tests (node --test)
│   └── scripts/                # MCP server & pre-turn quota guard hooks
├── macos-app/                  # Native SwiftUI menu bar host & WidgetKit extension
│   ├── Shared/                 # Models, App Group store, Material 3 tokens & LED dial
│   ├── Core/                   # Antigravity, Codex, Claude collectors & PricingEngine
│   ├── App/                    # MenuBarExtra / NSStatusItem host & studio dashboard
│   ├── Widget/                 # Small / Medium / Large WidgetKit views
│   ├── Resources/              # Sculpted matte 3D AppIcon source artwork
│   └── Tests/                  # Swift XCTest suite
├── scripts/                    # Build, bundle & one-command install scripts
└── docs/                       # Architecture notes & sanitized demo assets
```

## Development & Testing

```bash
# Antigravity plugin & sidecar tests (144 tests)
node --test agy-plugin/sidecars/switcher/test/*.test.mjs

# Rebuild the bundled Three.js stage runtime (requires three + rolldown)
node scripts/build-stage.mjs

# macOS core & pricing tests (requires Xcode)
cd macos-app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# Reproducible ad-hoc macOS release build (zero local Team ID embedded)
QUOTADECK_ADHOC=1 ./scripts/build-macos-app.sh
```

## Acknowledgments

- The Antigravity plugin infrastructure (AES-256-GCM vault, sidecar HTTP framework, MCP server, and pre-turn guard hooks) builds upon the MIT-licensed [moon16u/antigravity-account-switcher](https://github.com/moon16u/antigravity-account-switcher).
- Unified macOS 2.40+ Keychain behavior informed by community findings in [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager).

## License

[MIT](LICENSE)
