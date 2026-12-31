# Multi-Agent Healthcheck & Routing Playbook

[![CI](https://github.com/shu0819-sjy/multi-agent-healthcheck/actions/workflows/ci.yml/badge.svg)](https://github.com/shu0819-sjy/multi-agent-healthcheck/actions/workflows/ci.yml)

A lightweight, read-only Windows health check for developers running multiple AI coding CLIs and agent engines. It checks whether configured commands are available, reads their version output with a timeout, and compares configured file pairs by SHA-256 without printing file contents.

## Features

- Runs locally without calling an LLM API.
- Probes `.cmd` and `.bat` shims through `cmd.exe`. For a `.ps1` shim, it prefers a sibling `.cmd` wrapper when one exists.
- Drains standard output and standard error while the version process runs, preventing a full redirected pipe from blocking the probe.
- Stops a timed-out command and its child process tree. The default timeout is 5 seconds and can be changed with `-ProbeTimeoutMs` from 100 to 60000.
- Reads JSON configuration as UTF-8 and compares configured file pairs by SHA-256.
- Keeps sanitized infrastructure debugging notes in [`docs/case-studies.md`](docs/case-studies.md).

## Quick start

Run these commands in Windows PowerShell 5.1 or PowerShell 7:

```powershell
Copy-Item .\engines.example.json .\engines.json
.\healthcheck.ps1 -ConfigPath .\engines.json
```

The script does not create `engines.json`. Edit the copy to match your local commands and paths. Keep private configuration files out of version control.

For structured output, add `-PassThru`. For a shorter probe deadline, add `-ProbeTimeoutMs 1000`.

## Example output

| Engine | Version | ConfigSync | Status |
|---|---|---|---|
| codex | 0.x.x | N/A | OK |
| goose | 1.x.x | OK (config.yaml) | OK |
| missing-cli | NOT_INSTALLED | N/A | ABNORMAL |

A failed command probe, timeout, or file-pair mismatch is reported as `ABNORMAL`.

## Testing and CI

The tests require Pester 5.7.1 and run in both Windows PowerShell 5.1 and PowerShell 7 on `windows-latest`. To run them locally:

```powershell
Import-Module Pester -RequiredVersion 5.7.1
$configuration = New-PesterConfiguration
$configuration.Run.Path = '.\tests\healthcheck.Tests.ps1'
$configuration.Run.Exit = $true
$configuration.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $configuration
```

The workflow parses both PowerShell files, validates `engines.example.json`, and runs the Pester suite on pushes and pull requests.

## License

No license file is present yet.

---

## 简体中文简介

这是一个面向 Windows 本地多 Agent 开发环境的只读健康检查脚本。脚本检查命令是否可用、限时读取版本输出，并通过 SHA-256 比较配置文件副本，不输出配置内容，也不会调用大模型接口。

- 支持 Windows PowerShell 5.1 和 PowerShell 7。
- 同时读取子进程的标准输出和标准错误，避免输出管道写满后阻塞。
- 默认 5 秒超时，可通过 `-ProbeTimeoutMs` 在 100 到 60000 毫秒之间调整。
- JSON 配置按 UTF-8 读取，并支持带空格的路径。
- 脱敏故障案例见 [`docs/case-studies.md`](docs/case-studies.md)。
