# Architecture — Company AI-assisted Magento workflow

> Principle: **build once at the company level, configure per project, improve centrally without fragmenting standards.**

## 1. Overview

```
┌──────────────────────────── Developer machine ─────────────────────────────┐
│ Managed layer (IT-deployed, cannot be overridden)                          │
│   /etc/claude-code/managed-settings.json (+ .d/), managed CLAUDE.md         │
│   - deny rules for secrets, merges, force-push, Cloud deploys, infra        │
│   - bypass mode disabled; company marketplace registered                    │
├─────────────────────────────────────────────────────────────────────────────┤
│ Company layer = plugin `mage` from marketplace `radicle-engineering`     │
│   context/company-core.md  ← injected at SessionStart (Layer A rules)       │
│   skills/   /mage:spec implement test review pr docs (one per phase)        │
│             onboard status + magento-standards (knowledge, 13 references)   │
│   agents/   architect · developer · test-engineer · code-reviewer · security│
│   hooks/    SessionStart · PreToolUse(Bash, files) · PostToolUse            │
│   scripts/  deterministic: config resolver, guards, risk, gates, preflight, │
│             discovery, ticket workspace, phase grant, spec lock             │
│   config/   company-defaults.json (+ policy) · project-config.schema.json   │
├─────────────────────────────────────────────────────────────────────────────┤
│ Project layer (committed in each client repo)                               │
│   .claude/settings.json            enables plugin (pinned channel), perms   │
│   .claude/magento-workflow.json    Layer B facts + allowed overrides        │
│   CLAUDE.md                        short project narrative                  │
│   .claude/agents|skills/ (optional project extensions)                      │
│   specs/<TICKET>.md                ticket source of truth (on the branch)   │
├─────────────────────────────────────────────────────────────────────────────┤
│ Developer-local (gitignored)                                                │
│   .claude/magento-workflow.local.json  runtime + developer keys only        │
│   .ai-workflow/<TICKET>/               evidence + spec lock + audit.jsonl    │
└─────────────────────────────────────────────────────────────────────────────┘
```

## 2. Why a plugin + marketplace

| Need | Mechanism | Why |
|---|---|---|
| One versioned source of truth | Plugin in a company git repo exposed as a marketplace | Native install/update; projects pin a channel; no copy-paste of prompts into every repo |
| Company rules in every session | `SessionStart` hook prints `company-core.md` + effective project summary | Plugins cannot ship a CLAUDE.md; the hook is versioned with the plugin and adds project facts |
| Hard boundaries | Managed settings deny rules + `disableBypassPermissionsMode` | Enforced by Claude Code, not the model; projects/users can't override |
| Context-aware guardrails | Plugin `PreToolUse` hooks | Need project config (protected branches/paths, phase grant, spec lock) that static permission rules can't express |
| Deterministic decisions | bash scripts + one jq module (`lib/mage.jq`) | Pass/fail, risk, phase grants, spec lock and evidence must not depend on model judgement |
| Specialist reasoning | 5 subagents | Separate context, least-privilege tools, independent review |

Rejected alternatives: a custom orchestrator service / external MCP server (unnecessary infrastructure, data-handling
risk), copying `.claude/` folders into every repo (drift), one mega-agent (no independence for review), 10+ agents
(orchestration cost, subagents can't spawn subagents anyway).

## 3. Workflow execution model

```
Developer types each command after reviewing the previous output. Every phase begins with `ticket.sh require <phase>`
(typed by the developer? earlier phases done? spec unchanged since /mage:implement?) and ends at a STOP checkpoint naming the next command.
Typed command ─► UserPromptExpansion hook ─► .ai-workflow/phase-grant.json {phase, ticket, session}. ticket.sh, the file guard and the
Bash write guard require it; a finished phase consumes it. Claude cannot trigger the hook or write the file.

/mage:spec KEY ───── ticket.sh start (creates or resumes specs/KEY.md) ─► mage:magento-architect (read-only)
                        ─► spec sections 1–3 ─► blocking question? ─► STOP (developer answers: /mage:spec KEY <answers>)
                        ─► section 4 Technical plan ─► classify-risk.sh (max(declared, computed))
                        ─► STOP: "spec ready - review it; if you approve, run /mage:implement KEY"
/mage:implement KEY  spec lock (= approval: SHA-256 of sections 1-4, who, when) ─► mage:magento-developer ─► code + unit tests
                        (PostToolUse: php -l, XML/JSON, ObjectManager; audit) ─► run-gates.sh --tier fast --no-evidence
                        ─► test-handoff.md ─► STOP (review diff)
                        spec changed later ─► code edits denied; test/review/pr/docs refuse ─► restart at /mage:implement
/mage:test KEY ───── test-readiness.sh --tier fast (NOT READY ─► STOP, nothing is repaired)
                        ─► mage:magento-test-engineer (mode fast) ─► unit tests completed per acceptance criterion;
                           criteria that need a browser / DB / API are marked deferred
                        ─► run-gates.sh --tier fast (slow gates DEFERRED; unchanged gates reused)
                        ─► test-results.md, gates.json, logs/, ac-coverage.json (checked) ─► STOP
/mage:review KEY ─── capture-diff ─► mage:magento-code-reviewer ‖ mage:security-reviewer (read-only) ─► STOP (triage)
                        └─ fix loop is explicit and cheap: /mage:implement KEY "fix CR-1" → /mage:test → /mage:review
/mage:verify KEY ─── once, after the review passed; skipped by ticket.sh when nothing was deferred
                        test-readiness.sh --tier full (runtime, store URL, test DB) ─► mage:magento-test-engineer (mode verify)
                        ─► browser tests per user flow, integration / API tests for the deferred criteria
                        ─► run-gates.sh (this change's tests; full suites are CI's) ─► evidence checked (nothing deferred) ─► STOP
/mage:pr KEY ─────── pr-preflight.sh (evidence fresh? findings closed? spec lock intact? ACs covered? phases done? branch?) ─► commits (OK'd) ─► pr.md
                        └─ optional `gh pr create --draft` (hook asks); merge is denied
/mage:docs KEY ───── README/API/config/ADR where warranted ─► STOP
Re-running any phase (e.g. `/mage:spec KEY <feedback>`) revises its artifact and marks later phases `stale`.
```

The main session runs one phase per developer command and delegates to the phase's agent (subagents cannot spawn subagents).
There is deliberately no command that runs the whole cycle.

### Agents

| Agent | Tools | Responsibilities | Input → Output |
|---|---|---|---|
| magento-architect | Read, Grep, Glob, Bash (read-only use) | impact analysis, plan, risk, BC | requirement + spec → spec sections 1–4 |
| magento-developer | Read, Grep, Glob, Edit, Write, MultiEdit, Bash | implement the locked plan steps; report deviations | spec plan → code + report |
| magento-test-engineer | Read, Grep, Glob, Edit, Write, Bash | write tests (test dirs only), run gates | spec test plan + diff → tests + evidence |
| magento-code-reviewer | Read, Grep, Glob | independent review, severity-rated JSON findings | diff.patch → review.md |
| security-reviewer | Read, Grep, Glob | OWASP/Magento security review | diff.patch → security-review.md |
| diff-reviewer | Read, Grep, Glob | spec conformance: AC traceability, invented requirements, scope creep / unplanned files, hidden behaviour changes, test theater | spec + diff.patch + unplanned-files.txt → diff-review.md |

Reviewers have no Bash/Edit: they review a diff file captured deterministically, so they cannot change or run code.
Hooks apply to subagent tool calls too (documented Claude Code behaviour), so guards cover every agent.

## 4. Configuration hierarchy

`company-defaults.json` → `.claude/magento-workflow.json` (project) → `.claude/magento-workflow.local.json` (developer).
Deep merge; lists/scalars replace — **except** where company `policy` says otherwise:

| Policy class | Keys (default set) | Rule |
|---|---|---|
| `locked` | `safety.allow_*`, `git.allow_auto_merge`, `git.allow_force_push`, `audit.enabled`, `stages.testing/review.enabled`, `workflow.enforce_phase_commands`, `review.require_executed_test_evidence` | must equal company value; override rejected (error) |
| `superset` | `review.block_on_severity`, `quality_gates.required`, `safety.protected_paths`, `safety.secret_files`, `git.protected_branches`, `risk.high_risk_paths` | projects may add, never remove (removal → warning, items kept) |
| `max` | `risk.high_risk_file_threshold` | projects may lower only |
| `local_allowed_keys` | `runtime`, `developer` | local file may set nothing else |
| everything else | facts, commands, optional stages, data policy, docs | project value wins |

Projects can only tighten safety. Validation (`mage-config.sh validate`) also cross-checks the real Claude Code setup:
unapproved MCP servers in `.mcp.json`, `web_access: deny` without matching permission denies, project agents shadowing
company agent names, missing review-rule files, plugin not enabled.

## 5. Security & governance model

Three action classes:

| Class | Examples | Control |
|---|---|---|
| Read-only | read code, git log/diff, grep, discovery | allowed (except secret files → deny) |
| Development | edit app code, run tests/lint/compile, setup:upgrade locally, create branch | allowed only inside /mage:implement (tests also in /mage:test), within the locked spec's scope; post-edit checks; audit |
| Potentially destructive / external | DB writes/drops, composer changes, config:set, push, PR creation, recursive deletes, volume removal | `ask` (human confirms each time) |
| Never by AI | read secrets, prod/Cloud deploy/merge/sync, infra apply, force-push, push to protected branches, merge PRs, `--no-verify`, starting a phase without the typed command, forging phase grants or spec locks, editing audit log/settings | `deny` (hooks + managed permissions) |

Defence in depth: managed permission rules (hard) → hooks (context-aware) → agent tool restrictions → instructions.
Hooks are guardrails against mistakes, not a sandbox against a determined adversary; the managed deny list is the hard floor.

Audit trail per ticket: the committed spec (requirement, analysis, decisions, plan, phase states, progress log), spec lock (who ran /mage:implement, when, spec hash), AC coverage, gate evidence with raw logs and
diff fingerprint, captured diff, reviews, preflight result, PR body; plus `audit.jsonl` of every edit/command (redacted).

## 6. Key decisions & trade-offs

| # | Decision | Trade-off |
|---|---|---|
| D1 | Plugin + marketplace per **major version** (`radicle-engineering` is the 1.x channel; 2.x would be `radicle-engineering-v2`) | Claude Code registers one marketplace per name per user, so different projects can't pin different refs of the same name; major channels keep projects on compatible 1.x updates and allow a side-by-side v2 |
| D2 | bash + jq for all scripts and hooks; all rules in `lib/mage.jq` | Frontend/HTML developers often have no Python/PHP on the host. bash is everywhere (macOS, Linux, Git Bash, which Claude Code on Windows already uses); jq is one small binary (preinstalled on macOS 15+, `brew`/`apt`/`winget` elsewhere). Pure POSIX shell can't parse the JSON that hooks receive reliably, so jq is the one hard dependency. jq's regex engine supports the lookaheads and word boundaries the guards need, identically on every OS, which plain `grep -E` (BSD vs GNU) does not. Scripts avoid bash 4 features for macOS's bash 3.2. If jq is missing, hooks degrade to "ask" (human confirms) instead of failing open |
| D11 | Browser testing uses the project's Playwright/Cypress suite as a gate; Claude in Chrome is not a gate | Gate evidence must be repeatable and runnable in CI. Claude in Chrome drives the developer's real Chrome with their sign-ins, so runs aren't reproducible and could act on client admin sessions or data. It suits exploratory QA (a possible optional `/mage:browser-qa` phase later), not pass/fail evidence |
| D10 | One command per phase; no full-cycle command | Developers review each phase's artifact before continuing. Phase skills are user-only (`disable-model-invocation`), so Claude cannot chain them. `ticket.sh require` enforces order and approval deterministically. Re-running a phase marks later phases `stale` |
| D3 | Approval = the developer typing `/mage:implement`; the spec is hash-locked at that moment and any later change stops the flow | No separate terminal or script. There is no separate approver: high-risk specs rely on tech-lead review of the spec and the PR review |
| D21 | Phases only from typed commands, enforced by a `UserPromptExpansion` phase grant checked by `ticket.sh` and the file/Bash guards | A normal prompt can't do phase work. Bash write detection is pattern-based (a guardrail, not a sandbox) |
| D22 | Tests derived from acceptance criteria; `ac-coverage.json` checked deterministically (file exists, names the AC) | Proves a test exists per AC, not that it is good: the diff-reviewer still judges test quality |
| D4 | Gates outcome `PASS_WITH_GAPS` | Projects without vendor/QA tooling can still use the workflow; gaps must be disclosed in the PR; projects make gates `required` to forbid gaps |
| D5 | Reviewers read a captured diff, no Bash | Independence and no side effects; they can't run tests (by design — evidence comes from gates) |
| D6 | Risk = max(AI-declared, file-based) and re-checked on the real diff at preflight | Conservative; a diff riskier than its plan blocks the PR until the plan is updated |
| D7 | Company rules injected via SessionStart instead of managed CLAUDE.md | Versioned with the plugin and only active in projects that enable it; managed CLAUDE.md is kept short and generic |
| D8 | Artifacts in gitignored `.ai-workflow/` by default | Local audit trail without polluting repos; `audit.commit_artifacts` lets regulated clients commit them |
| D9 | No custom MCP servers shipped | Ticketing via `gh` or an org-approved Jira MCP; avoids sending client code to new services |
| D12 | One spec file per ticket (`specs/<KEY>.md`), committed, holds the workflow state | Analysis and plan used to be two commands and gitignored files, so state was lost with the session or the machine. The spec is readable by a person, travels with the branch, and is re-read at session start. State is a markdown table written only by `ticket.sh`, so scripts parse it deterministically. The approval hash covers only the Technical plan section (checkbox ticks normalised), and `specs/` is excluded from the diff, so state updates neither void approvals nor make gate evidence stale. Evidence and approvals stay local: they are re-created on a new machine |
| D13 | A dedicated read-only diff-reviewer for spec conformance, plus a deterministic unplanned-files list | The code reviewer asks "is this good Magento code?"; conformance asks "is this exactly what the spec asked for?". Mixing both in one prompt diluted the second into a single checklist bullet. A separate agent with only the spec and the diff gives an independent check and an AC coverage table. The list of changed files missing from the plan is computed by a script, so scope creep can't be argued away; the agent must account for each file, and preflight warns about them. It has no Bash (unlike typical "diff reviewer" agents) because reading the captured diff needs none, and Bash would break the read-only guarantee |
| D14 | Tool headers: agents restrict with `tools:`; skills pre-approve only the workflow's own scripts (`allowed-tools`) and remove edit tools where a phase must not change code (`disallowed-tools`) | For agents, `tools` is a real allowlist, so least privilege belongs there. For skills, `allowed-tools` only *pre-approves* (it doesn't restrict) and both skill fields last only for the turn that invoked the command. So skill headers are convenience and least privilege for that turn, not the security boundary. Path-level rules ("no edits under vendor/", "no spec-lock.json") can't be expressed in frontmatter at all; they stay in hooks and managed/project permission rules, which apply to every prompt. Broad grants such as `allowed-tools: Bash` are never used, because they would silence the per-command confirmations |
| D15 | Spec layout: adopted the parts of the proposed spec layout that fit a Magento team without new commands | Adopted: state model (table + Next), base branch, requirement/context, technical plan with task checkboxes, decisions, **Pending**, **QA handoff** (summary of changes for testing + Gherkin scenarios), bug-only **Issue / Technical explanation**. Not adopted, because each needs a command or a team set-up this workflow doesn't have (`/qa-handoff`, `/impact`, `/wrap`, `/review-comments`, a separate FE team or a second product): Domains, Contract, FE Verification, Browser Verification, Impact on <Product>, Impact analysis record, Release TODOs. Revisit Contract first if a project has a separate PWA/headless frontend team building against GraphQL |
| D16 | Phase "done" is checked by the script that records it | The skill text said "stop if BLOCKED", but the demo once marked the PR phase done anyway, and an AI under pressure can do the same. Recording `done` is now a claim about evidence that `ticket.sh` verifies (fresh non-FAIL gates, review files, a READY preflight). There is no `--force`: a phase that cannot pass is marked `failed`, or the developer changes the inputs |
| D17 | Hooks are guardrails; the OS sandbox and managed permission rules are the boundary | Hooks see tool inputs, not what a program opens. `grep -r x .`, a PHP script, or `composer` can still read `env.php` from Bash. We close the obvious routes (Read/Edit/Grep rules, symlink resolution, a fail-closed guard, more Bash patterns), document the gap, add managed Bash deny rules for the literal forms (any-order force-push, commands naming `env.php`/`auth.json`), and ship the sandbox drop-in with `denyRead` for the same globs **on by default** for macOS, Linux and WSL2 (`failIfUnavailable: true`, registries pre-allowed). Native Windows can't run it, so the drop-in is not deployed there; Windows stays at the weaker layers. Excluded Docker runtime commands remain a gap inside the container. `Write()` rules were removed because Claude Code never matches them: a rule that looks protective but does nothing is worse than none |
| D18 | Required gates follow the change (triggers), not the AI's choice | In 1.3 the AI chose `--include`, so it could leave out the API suite on an API change. Triggers are path globs in config, locked as a superset, evaluated on changed and deleted files. A gate the project cannot run blocks until a human records a named, expiring waiver. The waiver discloses the gap in the evidence and the PR, but never turns FAIL into PASS, so an exception cannot be used to hide a broken build |
| D19 | Legacy violations: block new ones by line, track the rest with a baseline file | A per-violation baseline that suppresses known issues breaks as soon as code moves (line numbers shift) and needs tooling per analyser. Filtering phpcs/phpstan JSON to the lines a change added needs nothing extra, and it works for any project from day one. `baseline.sh` records the totals so debt is visible and reviewed in the PR that introduced it. Trade-off: touching a line that already had a violation makes you fix it, which is the intended "leave it cleaner" rule |
| D20 | PHP lint runs in the project runtime first; a host PHP of another version is not trusted | `php -l` on host PHP 8.3 accepts syntax that fails on a 7.4 or 8.1 runtime, and the other way round. The exec prefix (Warden, DDEV, docker compose) is the truth. Without it, host PHP is accepted only when its major.minor matches `platform.php_version`; otherwise the check reports ERROR. It is never counted as a pass |
| D23 | Projects extend a company phase with an add-on file (`.claude/mage/phases/<phase>.md`) and listed project skills (`extensions.phase_skills`), read at one fixed step after the main work and before the phase is marked done | Claude Code can't override a plugin skill, and copied phase skills drift and can drop checkpoints. Add-ons only add steps; they run under the same phase grant, spec lock and `stage … done` checks, so they can't skip company rules. The add-on text itself is followed by the model, not enforced by a script: the validator checks names and files, the hook asks before Claude edits add-ons, and the phase reports what it ran |

## 7. Assumptions requiring validation

1. Developers run Claude Code ≥ 2.1.x with plugin support; bash ≥ 3.2 and jq ≥ 1.6 on the host.
2. The marketplace repo is reachable from developer machines (GitHub org access) — adjust `source` for GitLab/Bitbucket (`git` source type).
3. Permission rule glob forms used in templates (`Bash(bash *mage*/scripts/ticket.sh *)`, `Read(**/app/etc/env.php)`) behave as expected on your Claude Code version — verify with `/permissions`.
4. Developers have high-risk specs read by their tech lead before running `/mage:implement` (the workflow reminds them; it does not enforce a second person).
5. Clients' AI usage terms permit Claude Code on their code (per-project `data_policy`).
6. `gh` CLI is used for GitHub issues/PRs; Jira via an approved MCP connector or manual paste.
