---
name: quota-deck
description: >-
  Inspect Antigravity 2.40+ multi-account quota dashboard, reset countdowns, and
  safely switch accounts (including macOS `antigravity-unified` sessions) via
  the bundled MCP server (`quota-deck_switcher`). `switch_account` is hard-gated
  by the Agent Autonomous Switch toggle (`autoSwitchEnabled`). Never read or
  print raw OAuth token files directly.
---

# Quota Deck Account Switching Workflow

- Read-only tools (`get_switcher_status`, `list_accounts`, `get_quota`) are always available for monitoring account quota and reset times.
- `switch_account` requires **Agent Autonomous Switch** (`autoSwitchEnabled`) to be enabled in Quota Deck; when disabled it fails closed with `AGENT_SWITCH_DISABLED`. Never attempt to bypass the gate.
- On macOS with Antigravity 2.40.0+, switching updates `gemini / antigravity-unified` in-place while preserving client-owned metadata, verifies readback, clears stale `credential-user-scope` caches, and performs a full relaunch.
- When `switch_account` reports `ACTIVE_WORK_RUNNING`, inform the user before forcing.
- After `switch_account` succeeds, stop calling tools and output a brief closing summary so the detached worker can restart Antigravity cleanly.
