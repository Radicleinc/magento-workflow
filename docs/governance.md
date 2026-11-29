# Administrator & AI governance guide

Audience: engineering leadership, the Engineering Standards group (owners of this repo), IT/endpoint admins, security.

## 1. Ownership
| Asset | Owner | Change process |
|---|---|---|
| This repo (plugin, standards, scripts) | Engineering Standards group | PR + CODEOWNERS approval; CI (tests + `claude plugin validate`) must pass; CHANGELOG entry |
| Managed settings (`managed/`) | IT + Security | Change ticket; staged rollout via MDM; verify with `/status` on a pilot machine |
| Project config (`.claude/*` in client repos) | Project tech lead | PR review in the project repo |
| Spec approval | Developer running `/mage:implement` (high risk: after tech-lead review) | `spec-lock.json` + `SpecLocked` audit event |

## 2. Deploying managed settings
1. Copy `managed/managed-settings.json` to:
   - macOS `/Library/Application Support/ClaudeCode/managed-settings.json`
   - Linux/WSL `/etc/claude-code/managed-settings.json`
   - Windows `C:\Program Files\ClaudeCode\managed-settings.json`
   Drop-ins go to the sibling `managed-settings.d/` (merged alphabetically). Alternatively use server-managed settings in the
   Claude admin console (Admin Settings › Claude Code › Managed settings).
2. **OS sandbox drop-in `20-sandbox.json` (default):**
   - **macOS, Linux, WSL2: deploy it.** Linux and WSL2 first need `bubblewrap` and `socat` (`sudo apt-get install bubblewrap socat`).
     It sets `failIfUnavailable: true`, so Claude Code refuses to start when the sandbox can't run instead of silently running without it.
   - **native Windows: do not deploy it.** Native Windows can't run the sandbox, and with `failIfUnavailable: true` Claude Code would not
     start. Windows developers who handle client credentials should work in WSL2, where the drop-in applies. WSL1 is not supported.
   - Network: only package registries (Packagist, `repo.magento.com`, npm, GitHub) are pre-allowed; other domains prompt on first use.
     Docker runtime commands (`warden env exec`, `ddev exec`, `docker compose exec`) are excluded because Docker can't run sandboxed;
     inside the container they can still read mounted files such as `app/etc/env.php`.
3. Optional drop-ins: `30-marketplace-allowlist.json` (restrict plugin sources), `40-client-restricted.json` (no web access).
4. Deploy `managed/CLAUDE.md` to the managed CLAUDE.md location for your OS (organisation-wide instructions).
5. Verify on a pilot machine: `/status` shows managed settings; `/sandbox` shows the sandbox active (macOS/Linux/WSL2); `/permissions` lists the deny rules; bypass mode unavailable.

What managed settings enforce (cannot be overridden by users or projects): secret-file reads/writes denied (plus Bash commands that name `app/etc/env.php`
or `auth.json`), PR merges, force-push in any argument order (`--force`, `--force-with-lease`, `-f`, `+refspec`), Cloud deploy/merge/push/sync and Terraform apply/destroy denied, `bypassPermissions` disabled, company
marketplace registered.

## 3. Policy model
- **Mandatory (locked):** see `policy.locked` in `plugins/mage/config/company-defaults.json`. Changing them is a governance decision.
- **Tighten-only:** `policy.superset` and `policy.max` — projects can add protections, never remove.
- **Configurable:** everything else (facts, commands, optional stages, data policy, docs settings).
Rule for adding a new locked key: it must be enforceable deterministically (hook, script, or permission rule) — not only via prompts.

## 4. Data handling & client policies
- Client code is processed by Claude through the company's approved Claude Code setup only. No other AI tools, no new MCP servers
  without approval (`data_policy.allowed_mcp_servers`; validator fails on unlisted servers in `.mcp.json`).
- Per client: record the AI usage agreement (`data_policy.client_ai_policy_doc`), set `web_access`, and add compliance tags (PCI-DSS, GDPR, HIPAA…).
- If a client prohibits AI use, do not onboard; if they restrict it (e.g. no external web), use the restricted managed drop-in for those machines.
- Secrets never enter AI context: managed deny + hook deny for env.php/auth.json/.env/keys; discovery reads `.env` only via an allow-list of non-secret keys.
- Layers, weakest to strongest: hook guards (Read/Edit/Grep, symlinks, Bash patterns; fail closed) → managed `Read()`/`Edit()` deny rules (also applied to Grep/Glob and symlink targets) → managed Bash deny rules (command text only; Claude Code documents them as not a boundary) → the **OS sandbox** (`managed-settings.d/20-sandbox.json`, default on macOS, Linux and WSL2: `denyRead` for the same globs plus home credential dirs). Only the sandbox stops a program that opens files itself (`grep -r`, a PHP script). It is not available on native Windows, which stays at the weaker layers; use WSL2 for client code with credentials. Check machines with `tests/live-guard-check.sh --with-sandbox`.

## 5. Audit
Per ticket: the committed spec `specs/<KEY>.md` (requirement, analysis, decisions, plan, phase states, progress log); locally in `.ai-workflow/<KEY>/`: spec lock (who ran /mage:implement, when, spec SHA-256) and the typed phase commands (`PhaseCommand` audit events) → gate evidence (commands,
exit codes, logs, diff fingerprint) → reviews (findings with status) → preflight → PR body. `audit.jsonl` logs every edit and
command by Claude and its agents with session and agent IDs (credentials redacted; details in 5.1). By default artifacts stay local (gitignored);
for regulated clients set `audit.commit_artifacts: true` or attach `pr.md` + `test-results.md` to the PR (the PR body already
contains the evidence table and the spec-lock record).

### 5.1 What the audit log records, where, and who can read it

| | |
|---|---|
| **Written by** | the `audit` PostToolUse hook only (`hooks.sh audit`). Claude is denied writing it; it is append-only by convention (the hook only appends). |
| **Where** | `<project>/.ai-workflow/audit.jsonl` on the developer's machine. Gitignored, so it is not pushed, not in the PR, not sent anywhere. No network call is made by any hook. |
| **One line per tool call** | `ts`, `session`, `event`, `agent` (`main` or the `mage:*` agent), `tool`, `ticket`, `target` (project-relative file path, for file tools), `command` (Bash only, **redacted**, max 500 chars), `exit_code`. Human approvals add `approved_by` and `plan_sha256`. |
| **Never recorded** | file contents (Write/Edit bodies), tool output (command stdout/stderr, Read results), prompts, model responses, environment variables. The test suite asserts the exact key set. |
| **Redaction** (`redact` in `lib/mage.jq`, tested per category in `audit_redaction`) | Authorization/Bearer/Basic headers; `user:pass@` in any URL (DB, Redis, AMQP, git); query tokens (`token`, `access_token`, `key`, `sig`, `code`…); `--password`/`--db-password`/`--admin-password`/`--token`/`--key`… flags, quoted or not; `mysql`/`mysqldump -p…`; `curl -u user:pass`; `*_PASSWORD=`/`*SECRET*=`/`*TOKEN=`/`*_KEY=` assignments and `'key'/'password' => '…'` arrays; AWS key IDs and `aws_secret_access_key`; GitHub/GitLab/Slack/Stripe/npm token formats; JWTs; PEM private-key blocks (multi-line); a catch-all for long random-looking strings (≥ 32 chars with mixed case and ≥ 3 digits, or 32 hex such as a Magento crypt key). Redaction runs before truncation. Git SHAs (40 hex) are kept on purpose. |
| **Limits** | Redaction is pattern-based. A secret typed as a bare positional word with no recognisable shape can survive. That is why secrets must not be typed into AI sessions at all, and why secret files are denied at the source. |
| **Who can read it** | Anyone with access to that working copy (the developer, and whoever they share the machine or a backup with). For a review or an incident the developer attaches it, or `audit.commit_artifacts: true` commits the ticket artifacts (not `audit.jsonl`) for regulated clients. |
| **Retention** | Lives as long as the working copy; delete `.ai-workflow/` when the project ends, or per the client's data-retention terms. |
| **Not a security control** | The log is local and the developer can edit it. It is evidence for review and incident analysis, not tamper-proof logging. If a client requires tamper-evident logs, ship them to the client's SIEM from the CI side (PR evidence), not from developer laptops. |

Periodic checks (monthly, by Standards group):
- Sample 5 merged AI-assisted PRs per active project: evidence present, no "passed" claims without gates, spec lock present and tech-lead review evident for high-risk specs.
- Review hook false-positive reports; tune patterns.
- Check projects' `workflow_version` constraints vs current release; follow up on stragglers.

## 6. Releasing workflow changes
- SemVer on `plugins/mage/.claude-plugin/plugin.json`. Branch `release/1.x` is the `company-engineering-v1` channel.
- **Every merge to a release branch must bump the version.** Claude Code caches installed plugins per version: during validation,
  `claude plugin update` reported "already at the latest version" and kept the old cached files after the marketplace changed
  without a version bump. CI should fail if plugin files changed but the version did not.
- **Patch/minor:** new rules, new references, new optional keys, bug fixes → merge to `release/1.x`; projects receive updates on plugin update.
- **Major:** removing/renaming config keys, changing defaults that tighten in a way that breaks existing project configs, changing artifact formats →
  new branch `release/2.x` + marketplace name `company-engineering-v2`; projects opt in by editing `.claude/settings.json`; v1 supported for a stated period.
- Before release: `bash tests/run-tests.sh`, `claude plugin validate .`, run `examples/demo/run_demo.sh`, and validate 2–3 real project configs
  (`mage-config.sh validate --project <path>`) to ensure changes don't break existing projects.
- Every release: CHANGELOG with "Action required by projects" section (usually empty for minor releases).

## 7. Exceptions & incidents
- **Exception requests** (e.g. a project needs to edit a vendor file temporarily): not via config — locked keys can't be overridden. Use a composer patch, or the developer performs the action manually outside the AI session; record the decision in an ADR.
- **Incident** (secret exposed to AI context, AI-caused production issue, policy bypass): treat as a security incident; rotate credentials; collect `audit.jsonl` and ticket artifacts; root-cause; add a deterministic guard + test to this repo.
- **False positive in a guard:** developer reports with the `[mage-guard]` message; Standards group fixes the pattern and adds a test case to `tests/run-tests.sh` (BASH_CASES).

## 8. Metrics (suggested)
Adoption (projects onboarded, % tickets with all phases run via `/mage:*` commands), lead time per ticket, PR review iterations, defects found by AI review vs
after merge, gate gaps (% PRs with PASS_WITH_GAPS — target down over time), guard denials by category, phase-command refusals (prompts that tried to run a phase without the command).
