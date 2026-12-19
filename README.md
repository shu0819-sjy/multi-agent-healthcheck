# Multi-Agent Healthcheck & Routing Playbook

[![CI](https://github.com/shu0819-sjy/multi-agent-healthcheck/actions/workflows/ci.yml/badge.svg)](https://github.com/shu0819-sjy/multi-agent-healthcheck/actions/workflows/ci.yml)

A lightweight, **zero-token** local health-check tool and engineering playbook for developers running multiple AI coding CLIs / agent engines side by side on Windows.

> **Why this exists:** Before spending expensive LLM tokens debugging "why an agent broke," deterministic local checks (binary resolution, shim timeouts, config hash sync across drives, junction integrity, and minimal smoke tests) catch ~80% of real-world failures in under 2 seconds.

## Features

- **Zero-token deterministic checks** — never invokes an LLM API, never prints config contents or secrets.
- **Safe `.ps1` shim handling** — prefers sibling `.cmd` wrappers on Windows to avoid nested PowerShell hangs during version probes.
- **Dual-drive config drift detection** — compares SHA-256 hashes of primary vs. synced config files purely in memory.
- **Junction / symlink verification** — catches broken reparse points after disk cleanups or directory migrations.
- **Real-world engineering postmortems** — see [`docs/case-studies.md`](docs/case-studies.md) for sanitized debugging notes covering proxy `RemoteDisconnected`, non-interactive SSH `stdin` EOF hangs, and ephemeral `TEMP` SQLite failures.

## Quick Start (Windows PowerShell)

```powershell
# 1. Copy the sample config and adjust paths for your own machine
Copy-Item .\engines.example.json .\engines.json

# 2. Run the read-only, zero-token check
powershell -ExecutionPolicy Bypass -File .\healthcheck.ps1 -ConfigPath .\engines.json
```

### Example Output

| Engine | Version | CoreConfig | ConfigSync | Junction | Status | Reason |
|---|---|---|---|---|---|---|
| codex | 0.x.x | OK (1 found) | N/A | N/A | OK | passed |
| opencode | 2.x.x | OK (2 found) | N/A | OK | OK | passed |
| goose | 1.x.x | OK (1 found) | OK: matched | N/A | OK | passed |

## Design Principles

1. **Done != Working** — validate end-to-end with a minimal real smoke test, not just file existence.
2. **Deterministic Gate First** — run local tests, hashes, and syntax checks before escalating to higher-cost models.
3. **Zero Secret Exposure** — hash bytes in memory; never echo tokens, cookies, env values, or raw auth configs.
4. **Scene-Based Routing** — match model tiers to task roles (scouting/compression, routine coding, cross-family review, deep debugging) rather than defaulting every call to the most expensive model.

## Testing & CI

Run the Pester 5 test suite locally:

```powershell
Import-Module Pester -MinimumVersion 5.0 -MaximumVersion 5.99
Invoke-Pester -Path .\tests\healthcheck.Tests.ps1 -Output Detailed
```

GitHub Actions (`.github/workflows/ci.yml`) automatically runs PowerShell AST syntax checks, validates `engines.example.json`, and executes the Pester tests on `windows-latest` for every push and pull request.

## License

MIT *(placeholder — choose your license before publishing)*

---

## 简体中文简介

面向 Windows 本地多引擎 AI Agent 开发者（如 Codex、OpenCode、Hermes、Pi、OMP、Goose 等）的**零 Token 确定性健康巡检脚本与故障复盘手册**：

- 不调用任何大模型接口、不打印任何密钥或配置明文；
- 修复 Windows 下嵌套调用 `.ps1` shim 导致的版本探测假死（优先走同级 `.cmd`）；
- 支持主/备配置目录 SHA-256 哈希一致性校验（只比哈希，不读出内容）；
- 支持 Junction / 软链接完整性检查，防止清理磁盘后悄悄断链；
- 附 3 份脱敏后的真实故障复盘（见 [`docs/case-studies.md`](docs/case-studies.md)），适合作为工程作品集或团队运维基线。
