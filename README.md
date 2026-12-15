# Quota Deck

Multi-account quota dashboard and safe session switcher for **Antigravity 2.40+**, paired with a native **macOS Menu Bar app and WidgetKit desktop widgets** monitoring Antigravity, Codex, and Claude Code.

[中文文档](README.zh-CN.md)

<p align="center">
  <img src="docs/assets/plugin-stage-light.png" width="44%" alt="Quota Deck white studio stage" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/assets/plugin-stage-dark-alert.png" width="44%" alt="Quota Deck dark studio stage" />
</p>

## Why Quota Deck

- **Restores macOS Antigravity 2.40+ Account Switching**: Antigravity 2.40 migrated macOS credentials from `gemini / antigravity` to `gemini / antigravity-unified` with the `~/.gemini/antigravity-unified-session` marker. Quota Deck performs in-place JSON merging inside the unified Keychain entry, preserves client metadata, clears stale `id_token` and session caches (`credential-user-scope`, `needs-auth-cache.json`), verifies readback after every write, and fails closed if credentials are unavailable.
- **Physical Three.js Pixel LED Ring Stage**: A local self-contained Three.js `64x64` circular dot-matrix LED display housed in a beveled matte cabinet with dynamic VSM studio lighting, seamless pure white (`Day`) and matte black (`Night`) stages, dual concentric rings (Weekly outer arc + 5h inner arc), and column-wipe transitions on hover or `Gemini / 3P` switching — zero external CDN requests under strict CSP.
- **Zero-Clutter Swiss Account Table**: All accounts visible on a single screen with 18px weekly progress rings, 7-day pixel reset progress pips (1 pip = 1 day), and pure countdown timers (`5d 20h`, `4h 47m`, `Reset`). Hovering any row previews its dual rings on the 3D display and reveals inline actions (`Switch / Rename / Remove`).
- **Native macOS Menu Bar + WidgetKit Widgets**: Lightweight SwiftUI monitor (`~90 MB` steady RSS, `0%` idle CPU) tracking **Antigravity + Codex + Claude Code** together:
  - Dynamic template progress ring + today's cost / lowest remaining percentage directly in the macOS menu bar.
  - TokenBar-style overview with tightest window detection, burn-rate pace & projected depletion warnings, and a 7-day stacked bar chart (`Cost / Tokens`).
  - Native `Small`, `Medium`, and `Large` macOS desktop widgets sharing the same ring and 7-pip visual language.
  - Streaming C `fopen`/`getline` + byte prefilter parsing for multi-GB Codex/Claude JSONL logs, read-only SQLite protobuf parsing for Antigravity, and accurate Claude 1h cache-write (`2x`) and `>200k` long-context pricing.
- **Local-First Security**: Saved tokens stay in a local AES-256-GCM vault with zero raw credentials or emails ever exported to the desktop widget telemetry mirror. Autonomous agent switching remains hard-gated behind an explicit opt-in toggle (`autoSwitchEnabled`).

## Quick Start

### 1. Install the Antigravity Plugin

```bash
git clone https://github.com/huyanxius/QuotaDeck.git
cd QuotaDeck
./scripts/install-agy-plugin.sh
```

The script installs the plugin to `~/.gemini/config/plugins/quota-deck` and restarts the sidecar automatically. Existing encrypted accounts from `antigravity-account-switcher` are inherited read-only on first run without modifying legacy data.

Open the **Quota Deck** side pane inside Antigravity.

### 2. Build & Install the macOS Menu Bar App + Desktop Widgets

Requires macOS 14+ and Xcode Command Line Tools (an `Apple Development` certificate in Keychain is auto-detected for WidgetKit App Group signing; override with `QUOTADECK_SIGN_ID` / `QUOTADECK_TEAM_ID` if needed).

```bash
./scripts/install-macos-app.sh
```

This compiles `QuotaDeck.app` and `QuotaDeckWidget.appex`, signs inside-out, registers the WidgetKit extension with `lsregister` and `pluginkit`, and launches **Quota Deck** in your menu bar. Right-click your macOS desktop -> **Edit Widgets** -> search **Quota Deck** to add Small, Medium, or Large widgets.

### 3. Optional: Claude Code Live Rate-Limit Mirror

To stream official Claude Code 5h / 7-day rate limits into the macOS monitor, mirror `rate_limits` from your Claude Code `statusline` hook into `~/.local/share/quota-deck/claude-live.json` (see [docs/design.md](docs/design.md) for the exact schema).

## Repository Layout

```text
QuotaDeck/
├── agy-plugin/                 # Antigravity 2.40+ sidecar plugin, MCP server & vault
│   ├── sidecars/switcher/
│   │   ├── public/             # Strict-CSP web dashboard & bundled Three.js stage
│   │   ├── stage-src/          # Three.js LED shader, pixel font & studio lighting source
│   │   ├── token-store.mjs     # macOS antigravity-unified & legacy Keychain store
│   │   ├── vault.mjs           # AES-256-GCM vault & read-only legacy migration
│   │   ├── telemetry.mjs       # Sanitized telemetry exporter for macOS widget
│   │   └── test/               # 139 unit & integration tests (node --test)
│   └── scripts/                # MCP server & pre-turn quota guard hooks
├── macos-app/                  # Native SwiftUI menu bar host & WidgetKit extension
│   ├── Shared/                 # Models, App Group store, rings & 7-pip SwiftUI kit
│   ├── Core/                   # Antigravity, Codex, Claude collectors & PricingEngine
│   ├── App/                    # MenuBarExtra host & TokenBar-style dashboard popover
│   ├── Widget/                 # Small / Medium / Large WidgetKit views
│   └── Tests/                  # Swift XCTest suite
├── scripts/                    # Build, bundle & one-command install scripts
└── docs/                       # Architecture notes & demo assets
```

## Development & Testing

```bash
# Antigravity plugin & sidecar tests (139 tests)
node --test agy-plugin/sidecars/switcher/test/*.test.mjs

# Rebuild the bundled Three.js stage runtime (requires three + rolldown)
node scripts/build-stage.mjs

# macOS core & pricing tests
cd macos-app && swift test
```

## Acknowledgments

- The Antigravity plugin infrastructure (AES-256-GCM vault, sidecar HTTP framework, MCP server, and pre-turn guard hooks) builds upon the MIT-licensed [moon16u/antigravity-account-switcher](https://github.com/moon16u/antigravity-account-switcher).
- Unified macOS 2.40 Keychain behavior informed by community findings in [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager).

## License

[MIT](LICENSE)
