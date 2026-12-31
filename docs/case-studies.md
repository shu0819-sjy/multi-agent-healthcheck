# Sanitized Engineering Case Studies

These postmortems summarize real infrastructure debugging patterns from running a multi-engine LLM/Agent workflow across Windows and a low-memory Linux VPS (2 vCPU / ~1.7 GiB RAM). All private paths, tokens, and hostnames have been removed.

---

## Case 1: Nested `.ps1` Shim Hang Returning False `TIMEOUT`

- **Symptom:** A health-check script spawning `powershell.exe -NoProfile -NonInteractive -File codex.ps1 --version` timed out after 5,000 ms, even though calling `codex.ps1 --version` interactively returned in ~144 ms.
- **Root Cause:** Nested PowerShell process invocation combined with synchronous `WaitForExit()` before draining redirected stdout/stderr streams caused the version probe to stall.
- **Fix:** When probing a `.ps1` shim, check if a sibling `.cmd` wrapper exists and invoke it via `cmd.exe /d /s /c ""path\to\tool.cmd" --version"`.
- **Result:** Version probe dropped from `TIMEOUT` (>5,000 ms) to **~165 ms**, with zero false positives.

---

## Case 2: Python `urllib.request` ~50% `RemoteDisconnected` Behind a Proxy

- **Symptom:** An agent fetching Hugging Face model metadata intermittently failed behind a local rule-mode proxy, making it look like the proxy rule was broken.
- **Evidence:** Direct comparison showed `curl`, `requests`, `huggingface_hub`, and MCP tools all returned HTTP 200 consistently (0.3–1.1 s), while Python's stdlib `urllib.request` failed roughly 50% of the time with `RemoteDisconnected`.
- **Fix:** Kept global proxy settings untouched. Built a minimal metadata helper that uses `requests`/`huggingface_hub` with automatic fallback to `hf-mirror.com` (and `HF_ENDPOINT` override).
- **Takeaway:** Always isolate HTTP client behavior from network routing before modifying system proxy rules.

---

## Case 3: Non-Interactive SSH `opencode run` Hanging at `init`

- **Symptom:** Running `opencode run` remotely over non-interactive SSH hung for 90–100 s (exit code 124) during `init` and sent **zero** HTTP requests to the local model gateway.
- **Investigation:** Ruled out memory exhaustion (~893 MiB free), zombie processes, SQLite corruption (`quick_check = ok`), plugins (`--pure`), and outbound network fetches (`strace` showed no `connect`).
- **Root Cause & Fix:** Non-interactive stdin remained open, blocking the CLI waiting for EOF. Explicitly closing stdin (`< /dev/null`) or running under a pseudo-TTY (`script -qec`) resolved the hang immediately across repeated smoke tests (exit code 0).
- **Takeaway:** When wrapping interactive CLIs in SSH automation, always test with `< /dev/null` first before debugging upstream APIs.

---

## Case 4: Daemonized SQLite Gateway Inheriting Ephemeral Worker `TEMP`

- **Symptom:** After restoring an agent runtime from exact commit and passing CLI smoke tests, the host IDE's bot integration reported `unable to open database file` on `session.create`.
- **Root Cause:** The earlier CLI smoke test had auto-spawned a background daemon process that inherited a short-lived worker's ephemeral `TEMP` directory. Once the worker exited and that folder was cleaned up, SQLite could no longer create temporary files for WAL writes.
- **Fix:** Verified the stale daemon PID command line, stopped it cleanly, and sent a fresh turn to let the host spawn a new gateway with a valid `TEMP` path. Verified round-trip messaging succeeded.
- **Takeaway:** Always verify the real caller integration path after CLI recovery ("Done != Working").

## Case 5: Version Probe Blocked by Full Redirected Pipes

- **Symptom:** A version check appeared to time out when a command wrote enough output to both standard output and standard error.
- **Root Cause:** The parent process waited for the child to exit before reading either redirected stream. Once a pipe buffer filled, the child blocked on its write and could not exit.
- **Fix:** Start asynchronous reads for both streams before waiting for the child. On timeout, stop the command process tree and return the existing `TIMEOUT` status.
- **Validation:** A local test shim writes more than a pipe buffer to each stream and confirms the version is still detected. A separate slow shim confirms timeout handling.
