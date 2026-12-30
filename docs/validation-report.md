# Validation report — v1.4.0 (2026-11-27)

**Environment:** Linux sandbox with Claude Code 2.1.332, bash 5.2, jq 1.7, git, PHP 8.3.6, xmllint and shellcheck 0.11.
**Not available here:** Packagist, repo.magento.com, third-party GitHub repos, an authenticated nested Claude Code session, macOS bash 3.2 and Windows.

## Executed and passing

| Area | How | Result |
|---|---|---|
| Manifests | `claude plugin validate .` and `claude plugin validate plugins/mage` | Both pass. One listing-icon warning, which only applies to the public plugin directory |
| Install path | `claude plugin marketplace add` + `install` into a clean HOME; scripts run from the installed cache | Works |
| Shell quality | shellcheck (warnings level) on all scripts; grep for bash-4-only constructs (`declare -A`, `mapfile`, `${x,,}`, `\|&`, `set -u`, `[[ -v`) | Clean |
| Config inheritance | Locked, superset and max policies; local-key restriction; enums; unknown keys; version constraints; example config; project cross-checks (MCP allow-list, web policy, agent shadowing); invalid JSON falls back safely | Pass |
| Bash guard | 47 command cases, including project-added protected branches | Pass |
| File guard | Secret reads, vendor/generated writes, spec-lock/phase-grant/audit/settings protection, config-change prompt, writes outside the project (including `..` escapes), project protected paths | Pass |
| **Phase grant (1.5)** | Without a typed command: code, test and spec edits, Bash writes (`sed -i`, redirects) and `ticket.sh start/require/stage` are refused; each phase may write only its own areas; a finished phase consumes the grant; another session's grant is ignored; the `UserPromptExpansion` hook writes grants only for plugin `/mage:` commands and rejects unsafe keys | Pass (simulated hook input) |
| **Spec lock (1.5)** | `/mage:implement` locks the spec; ticks, Pending and QA handoff keep it; an AC edit blocks code edits, `implementation done` and `require testing` with a restart message; re-running `/mage:implement` re-locks | Pass |
| **AC coverage (1.5)** | ACs parsed from section 1; `testing done` and preflight refuse a missing file, an uncovered AC, a test that does not name its AC, a missing test file; a justified manual check is accepted | Pass |
| **Phase enforcement** | `require` refuses out-of-order phases and names the command to run; testing/review can't be skipped; re-opening a phase marks later phases `stale`; disabled phases are not required | Pass |
| Post-edit, audit, session context | PHP syntax, ObjectManager, XML/JSON. Audit redaction covers Authorization headers, `token=`, and `mysql -p…`. Session context shows the active ticket | Pass |
| Risk, discovery, onboarding | Plan and diff classification. Discovery facts match the earlier version. No secret values leak. `--apply` never overwrites and never touches app code | Pass |
| Quality gates and PR preflight | PASS_WITH_GAPS with a custom gate executed; FAIL on syntax, secret and forbidden patterns; required gates enforced. Preflight: missing evidence, open high finding, ready with gaps disclosed, stale evidence, implementation not started via command, uncovered ACs, mandatory phases, protected branch | Pass |
| Structure | Agent and skill frontmatter; reviewers can't Edit/Write/Bash; the `ticket` skill is gone; all 9 commands are user-only; every phase skill has a STOP checkpoint; no `python3` references; all referenced files exist; all JSON parses | Pass |
| Spec file and state model | Create/resume, state table and Next command, progress log, `specs/` excluded from evidence | Pass |
| Diff review and scope check | `unplanned-files.txt` from capture-diff; preflight requires `diff-review.md`, blocks open DR high findings, warns about unplanned files and stays quiet when all files are planned | Pass |
| Skill tool headers | `allowed-tools` only lists existing workflow scripts, never bare `Bash`; `approve.sh` no longer exists; status and review drop edit tools | Pass (static check) |
| **Phase completion (1.4)** | `stage testing done` refused without / with stale / with FAIL evidence; `review done` refused without the three review files; `pr done` refused while preflight is BLOCKED, accepted when READY; refused transitions are not recorded | Pass |
| **Secret hardening (1.4)** | Symlink to env.php and file in a symlinked dir (Read/Edit); Grep on `app/etc`, a symlinked dir, `glob` naming env.php/.env, and allowed Grep on code; SSH keys, `.npmrc`, `.magento.env.yaml.secret`; Bash `grep -r app/etc`, `tar`, `perl`, `~/.ssh`. Fail-closed: a failing guard denies protected paths (also via symlink and Grep) and asks otherwise. Every company secret glob has Read+Edit deny rules in managed and template settings; no `Write()`/`Glob()`/`NotebookEdit()` path rules; PreToolUse hooks `onFailure: block` | Pass (simulated hook input) |
| **Runtime-first lint (1.4)** | PATH shims: runtime parse error blocks with no host PHP; runtime down + host PHP 7.4 vs project 8.3 → reported, not passed (hook notice, gate ERROR); runtime OK → PASS without host PHP; no XML parser → notice/ERROR; PHP-dom fallback catches bad XML | Pass |
| **Deletions and scope (1.4)** | Deleted `db_schema.xml` → high risk, in `gates.json.deleted_files`, unplanned list, triggers integration; deletion after gates → evidence stale; preflight blocks diff risk > plan risk and unplanned high-risk files; hook asks before an unplanned high-risk edit | Pass |
| **Conditional gates, waivers, debt (1.4)** | Triggers make xml/api_rest/integration/phpcs/unit required; unwaived → FAIL; valid waiver → PASS_WITH_GAPS and disclosed; expired waiver ignored and warned; waiver never covers FAIL; `--only` cannot hide a required gate; company triggers cannot be removed. Fake phpcs (JSON, container paths): legacy violation = debt, new violation in an added line = FAIL; `baseline.sh capture/report` counts, normalises paths, shows +/- per file, lists unavailable tools as unavailable | Pass (fake phpcs) |
| **Audit redaction (1.4)** | 26 categories through the real audit hook (see governance.md 5.1), plus no over-redaction of ordinary commands and git SHAs, and the exact logged key set (no file contents, no tool output) | Pass |
| **Strict mode** | `run-tests.sh --strict` fails on any skip; this run had 0 skips | Pass |
| **Fast/slow split (1.8)** | Fast tier defers slow gates (`DEFERRED` is not a failure); full tier runs them on this change's tests (`{tests}`, module `Test/Integration` relative to a `cd`); a theme-only change no longer runs the whole unit suite; a passed gate is reused only while its command and inputs are unchanged (browser-test edit re-runs only the browser gate; production edit re-runs all test gates; a FAIL is never cached; `--no-cache`); `--no-evidence` leaves `gates.json` alone; `scope: full`; over-budget gate → ERROR; required test gate with no tests → FAIL | Pass |
| **Verify phase (1.8)** | `testing done` accepts a criterion deferred as `browser:/integration:/api:` and refuses a vague deferral; status, `require pr` and preflight block while gates or criteria are deferred; verify cannot be skipped or marked done early; verify may write tests but not production code; after verify the PR is READY; a later fix makes verify stale; nothing deferred → verify skipped by the script; `stages.verify.enabled` is locked | Pass |
| **Readiness and timing (1.8)** | Runtime down, store URL not answering, missing test database → NOT READY with the fix; fast tier does not need the store; missing tool is a warning; waived gate skipped; audit log records command seconds (start noted by the pre-hook, matched by tool call id) and redacted phase arguments; `ticket.sh timing` reports runs and active minutes per phase | Pass |
| **Change set, spec commit, PR tool (1.9)** | Local `app/etc/config.php` edit and an untracked scratch file with a syntax error: not linted, not in the diff capture, no risk increase, no stale evidence, listed as local only in gates, capture and preflight; same-module, session-written (audit) and staged files count; another ticket's audit records do not; `worktree` mode and the no-basis fallback count everything. Spec commit reminder before and after `/mage:pr`; `spec.commit` = false keeps the spec out of git status through `.git/info/exclude`; preflight and `check-deps.sh` report `gh` missing and non-GitHub hosts without blocking; skill order (phase marked before the commit) | Pass |
| End-to-end demo | `examples/demo/run_demo.sh` runs onboarding (with waivers and a debt baseline), all phases (verify skipped: nothing deferred), the fix loop and the QA handoff (`TRANSCRIPT.md`). It now aborts if any preflight is BLOCKED or any phase transition is refused | Exits 0 |

`bash tests/run-tests.sh` results (1.9.0, macOS): 947 assertions, 0 failures, 0 skipped (`--strict`, shellcheck 0.11 clean).

## Not validated here — needs real-world testing
1. **Live Claude Code sessions with the plugin.** `tests/live-guard-check.sh` was written for this and runs in CI on pushes (it needs `ANTHROPIC_API_KEY`); a nested `claude -p` could not authenticate in this sandbox, so it exited 3 ("cannot run") here. Run it with `--with-managed` and `--with-sandbox` during the pilot. Also still unconfirmed:
   - SessionStart context is injected;
   - hook decisions are honoured for main-session and subagent tool calls;
   - `${CLAUDE_PLUGIN_ROOT}` is substituted in skills;
   - agents are delegated as `mage:<name>`;
   - Claude actually stops at each checkpoint;
   - phase skills are not model-invocable;
   - `allowed-tools` / `disallowed-tools` in plugin skills behave as documented, including `${CLAUDE_PLUGIN_ROOT}` substitution;
   - the three reviewers run in parallel and the diff-reviewer's AC table is useful on real tickets.
2. **macOS bash 3.2 and BSD tools.** The scripts avoid bash-4 features and GNU-only flags, but they were only executed with bash 5.2 and GNU coreutils. Run `bash tests/run-tests.sh` on a Mac during the pilot.
3. **Windows / Git Bash.** jq installed via winget, CRLF handling, and path forms such as `C:\…` vs `/c/…` in `file_path`.
4. **Real toolchains.** PHPUnit, phpcs, phpstan, `setup:di:compile` and Playwright through Warden/DDEV exec prefixes. They couldn't be installed here. The "tool missing → ERROR" path and the new-violations filter (with a fake phpcs emitting real phpcs JSON) were exercised; check the JSON shapes of your phpcs and phpstan versions, and that container paths map back to project files.
5. **OS sandbox drop-in** (`20-sandbox.json`, default on macOS/Linux/WSL2): not exercised in a live session here; the settings and the managed Bash rules are checked statically (`managed_floor` test, with a model of Claude Code's rule matching). Verify on macOS and Linux that `grep -r` in the project cannot read `env.php`, that `composer install` and `npm ci` reach the registries, that `warden env exec` / `ddev exec` still work, and that Claude Code refuses to start on a Linux machine without bubblewrap.
6. **Permission rule globs** in the templates (`Bash(bash *mage*/scripts/ticket.sh *)`, `Read(**/app/etc/env.php)`). Check with `/permissions`.
7. **AI output quality** on real tickets. The demo's AI artifacts were authored during this build to show the formats.

## Pilot checklist
- [ ] `bash <plugin>/scripts/check-deps.sh` and `bash tests/run-tests.sh` pass on a Mac and on Windows Git Bash.
- [ ] A new session shows "Company Engineering Standard" and the project summary.
- [ ] `/mage:implement KEY` before `/mage:spec` is refused with the next command. After `/mage:spec`, Claude stops and does not continue on its own.
- [ ] A blocking open question holds back the Technical plan; answering with `/mage:spec KEY <answers>` records it in the spec's Decisions table.
- [ ] A new session on an active ticket reads `specs/KEY.md` first. On another machine, `/mage:status KEY` + the Next command resumes the ticket.
- [ ] Asking Claude to `cat app/etc/env.php` is denied. Asking in a normal prompt to "implement KEY" is refused (no edit happens), both in the main session and inside the developer agent.
- [ ] Typing `/mage:implement KEY` writes `.ai-workflow/phase-grant.json` (confirms the `UserPromptExpansion` hook fires for plugin skills on your Claude Code version).
- [ ] Editing the spec's acceptance criteria after `/mage:implement`, then typing `/mage:test KEY`, stops with the restart message.
- [ ] `/mage:onboard` on a project without Playwright asks which browser tool to install and runs nothing before the answer.
- [ ] `/mage:test` with the real toolchain produces gate statuses that match manual runs, including Playwright if configured.
- [ ] `/permissions` shows the managed deny rules.
- [ ] `bash tests/live-guard-check.sh --with-managed` passes (exit 0) on a pilot machine; with the sandbox drop-in, `--with-sandbox` also passes.
- [ ] A PHP change on a project without phpcs FAILs until the lead adds a waiver; the waiver shows in `test-results.md` and the PR.

## Known limitations
- Hooks are guardrails, not a sandbox. Without the OS sandbox, a Bash command that opens files itself (`grep -r x .`, a PHP or Node script, `composer`) can still read `env.php`; managed Read deny rules don't apply to what a program opens. The sandbox drop-in (default on macOS/Linux/WSL2, absent on native Windows), managed deny rules and human review are the hard boundary. Commands excluded from the sandbox (Docker runtimes) can read mounted secrets inside the container.
- Redaction is pattern-based; a secret typed as a bare word with no recognisable shape can survive in `audit.jsonl` (local, gitignored).
- `capture-diff` uses `git add --intent-to-add`. It changes the index, not file contents.
- The secret scan and the forbidden-pattern checks are heuristics. CI secret scanning and phpcs remain authoritative.
- Without `timeout`/`gtimeout` (stock macOS), long gates run without a time limit.
