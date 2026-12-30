# Changelog

All notable changes to the `mage` plugin. Versioning: SemVer. Channel (marketplace) `radicle-engineering` tracks `release/1.x`.
Each entry lists **Action required by projects** (empty for most minor releases).

## 1.9.0 — 2026-12-30
Five points of developer feedback from the pilot, and one fix found while preparing a project config.

- **Only the files of the ticket are checked (`workflow.change_set`, default `ticket`).** Until now every changed and untracked
  file in the working tree counted as part of the change, so a local `app/etc/config.php` edit, a generated theme file or a scratch
  script could fail a gate, raise the risk level, appear as an "unplanned file" review finding and make gate evidence stale.
  A working-tree file now belongs to the change when it is committed on the branch or staged, listed in the spec's plan, written
  by a workflow session for the ticket (audit log), or inside the same module or theme as one of those. Everything else is listed
  as "local files not part of this change" in the gate output, `test-results.md`, `gates.json.local_only`, the review capture
  (`local-only-files.txt`) and the PR preflight. It is not checked, not reviewed and never blocks. To include such a file: stage it
  (`git add <file>`) or add it to the plan. `capture-diff` no longer marks every untracked file as intent-to-add.
  `"worktree"` restores the old behaviour. With no plan and no audit record for the ticket, every file still counts.
- **`/mage:spec` asks blocking questions in the session.** The architect returns each blocking question with answer options; the
  spec phase asks the developer on the spot, records the answers in section 3 and writes the plan in the same run. A question
  stays open in the file only when the developer cannot answer it.
- **Shorter specs for small tickets (`spec.detail`, default `auto`).** A small, low-risk change gets a short spec: requirement,
  acceptance criteria, affected areas, decisions, and a plan with risk level, approach, files, steps, test plan and out of scope.
  Medium and high risk keep the full template. `"full"` always uses the full template.
- **`spec.commit` (default `true`).** `false` keeps the spec on the developer's machine: `/mage:pr` leaves it out of the commits
  and puts its content into the PR description; `ticket.sh start` adds the spec folder to `.git/info/exclude`.
- **No modified spec left behind after a commit.** `/mage:pr` and `/mage:docs` now mark the phase first (that writes the state
  table) and commit afterwards, so the commit holds the spec's final state. `ticket.sh status` and the end of `pr`/`docs` print a
  line when the spec in the working tree is ahead of the committed one, with the command to commit it.
- **`/mage:pr` commits by path.** Only the files of the change are added; never `git add -A`. The local-only files are shown under
  the commit proposal.
- **GitHub CLI is checked, not assumed.** `check-deps.sh` reports `gh` (installed, logged in) for GitHub remotes and says it is not
  needed for other hosts. The PR preflight states whether a draft PR can be opened from the machine; without `gh`, `/mage:pr`
  prints the title, the description file and the compare link. `/mage:onboard` explains the optional tools and asks how ticket text
  reaches `/mage:spec` (GitHub issues, an approved Jira connector, or paste). The workflow still installs nothing by itself.
- **Fix: `{tests}` in a command that starts with `cd <dir> &&`.** A selected test inside `<dir>` is passed relative to that
  directory (`cd tests/e2e && npx playwright test {tests}` gets `checkout.spec.ts`, not `../../tests/e2e/checkout.spec.ts`).
  Playwright treats its file arguments as patterns matched against the file path, so the `../` form may select nothing. Tests
  outside `<dir>` keep the `../` form (`cd dev/tests/integration && ... {tests}`).

**Action required by projects:** none. Optional: set `spec.commit`, `spec.detail` or `workflow.change_set` in
`.claude/magento-workflow.json` if the defaults do not fit. A developer whose hand-made change is no longer checked stages the
file (`git add <file>`).

## 1.8.0 — 2026-12-30
Testing was the slowest part of the workflow: on two real tickets it took 160 and 97 minutes across five `/mage:test` runs each.
The audit logs showed where the time went: repairing a local environment that was not ready, writing and debugging browser tests for
single criteria, and repeating the whole phase (browser suite included) after every review finding or spec change. This release
restructures testing around those causes. Policy changes approved by Magento Leadership.

- **Testing is split around the review.** `/mage:test` runs the fast checks before review (static gates, unit tests, build).
  The new **`/mage:verify`** runs the slow ones once, after the review passed: browser, integration and API tests, and the full gate
  set. Order: spec → implement → test → review → verify → pr → docs. `/mage:test` records slow gates as `DEFERRED` and lets a
  criterion be `"deferred": "browser: <flow>"` (also `integration:`, `api:`) in `ac-coverage.json`. The PR preflight blocks while
  anything is deferred. When nothing was deferred, `ticket.sh` marks verify `skipped` and the next command is `/mage:pr`.
- **Unit tests are written with the code.** The developer agent writes them in `/mage:implement` and ends with a fast check
  (`run-gates.sh --tier fast --no-evidence`). Its hand-off notes go to `.ai-workflow/<KEY>/test-handoff.md`.
- **Browser tests cover user flows, not single criteria** (`testing.browser.policy`, default `per_flow`). A criterion a unit test
  proves gets no browser test.
- **Environment check first.** New `test-readiness.sh` runs before the test agent: runtime, store URL, test database, browser test
  dependencies. NOT READY stops the phase with the fix. The agents no longer repair an environment or change data.
- **A gate runs the tests of the change, not the whole suite.** The changed modules' `Test/Unit`, `Test/Integration`, `Test/Api`
  and the changed browser specs; full suites are CI's job. `{tests}` in the integration, API and browser commands marks where they go.
  `quality_gates.scope.<gate>: "full"` restores the whole suite.
  **Fixed:** the unit gate ran the entire project suite when the change touched no module with a `Test/Unit` directory (for example
  a theme-only change). It is now skipped as not applicable, or reported as a gap when unit tests are required.
- **A passed gate is not run again while its inputs are unchanged.** Inputs are the gate's command, the production files of the
  change and that gate's own test files, so a browser-test edit does not re-run the build. Reused results are labelled with the time
  of the real run. Only PASS/WARN is reused; `--no-cache` runs everything.
- **Limits.** Agents stop after two failed fixes of the same test or gate. `quality_gates.budgets.<gate>` sets a gate's time limit;
  the limit now also holds on stock macOS (no `timeout` binary). A failing Playwright run no longer waits on its HTML report.
  PHP gates run with `XDEBUG_MODE=off` unless the command sets it.
- **Timing.** Every gate result has `seconds`; the audit log records command durations and the (redacted) arguments of each phase
  command; `/mage:status` shows runs and active minutes per phase (`ticket.sh timing`). Gate output is written to
  `logs/<gate>.live.log` while the gate runs.
- New config: `runtime.start_command`, `testing.fixtures.setup`, `testing.browser.policy`, `quality_gates.slow_gates`,
  `quality_gates.scope`, `quality_gates.budgets`, `quality_gates.custom[].tier`. `stages.verify.enabled` is locked on. New company
  trigger: a changed browser test schedules the `frontend` gate (recommended). Project add-ons may use `verify.md`.
- Tests: `tiers_scope_cache`, `verify_phase`, `readiness_timing`.

**Action required by projects:**
- Developers type `/mage:verify KEY` after the review when `/mage:status` shows "verify needed". Tickets in flight: evidence from
  1.7 has nothing deferred, so they continue to `/mage:pr` unchanged.
- Add `{tests}` to `testing.commands.integration`, `api_rest`, `api_graphql` and `frontend` so those gates run the ticket's tests
  (re-run `/mage:onboard` or edit the config). Without it they still run the whole suite, once, in `/mage:verify`.
- A project that relied on the local unit gate to run its whole suite sets `"quality_gates": {"scope": {"unit": "full"}}`.
- Record `runtime.start_command` and, where one exists, `testing.fixtures.setup`.
- Project add-ons in `.claude/mage/phases/test.md` that concern browser, integration or API tests move to `verify.md`.

## 1.7.2 — 2026-11-29
Bug fix from the first real onboarding: large inputs were passed to jq as command-line arguments, which fail above the OS limit
(128 KB per argument on Linux, 1 MB in total on macOS).

- `discover-project.sh` crashed on a 1.5 MB `composer.lock` (onboarding and `--apply`). The lock file now goes to jq on stdin.
- **`run-gates.sh`: `secret_scan` and `forbidden_patterns` reported PASS on a large change** because the failed jq call looked like
  "nothing found". Added lines, the file list and tool reports now go to jq as files (`--slurpfile`), and a scan whose jq fails
  reports ERROR, never PASS.
- `run-gates.sh`: a large phpcs/phpstan JSON report (legacy files) could not be split into new violations vs debt, so a new
  violation could pass. Fixed the same way.
- `baseline.sh` and `pr-preflight.sh`: per-file summaries and the spec text are read from files.
- Tests: `large_inputs` (1.5 MB lock file, 1.2 MB change with a secret, 1.5 MB phpcs report, failing scan). Against 1.7.1 these
  fail, including a secret in the change passing the scan.

**Action required by projects:** none. If gates ran on a large change with 1.7.1, re-run `/mage:test` for that ticket.

## 1.7.1 — 2026-11-29
- **Marketplace renamed** from `company-engineering-v1` to `radicle-engineering` (the 1.x channel; a breaking 2.x would ship as
  `radicle-engineering-v2`). Owner: Magento Leadership, magento@radicleinc.com. Install with `/plugin install mage@radicle-engineering`.

**Action required by projects and IT:** in `.claude/settings.json` and managed settings, rename the `extraKnownMarketplaces` key and
`"mage@company-engineering-v1"` in `enabledPlugins` to `radicle-engineering`. Developers who installed the old name:
`/plugin marketplace remove company-engineering-v1`, then reopen the project (or `/plugin install mage@radicle-engineering`).

## 1.7.0 — 2026-11-29
Security hardening from review feedback (managed layer).

- **Managed force-push rules cover every argument order.** Added `Bash(git push *--force*)` (also `--force-with-lease`),
  `Bash(git push * -f)`, `Bash(git push * -f *)` and `Bash(git push * +*)` to managed settings and the project template. The hook
  already denied these; now the managed floor does too.
- **Managed Bash rules for literal secret paths:** `Bash(*app/etc/env.php*)` and `Bash(*auth.json*)`. Claude Code documents Bash
  rules as matching command text only, so they are a floor, not a boundary; the sandbox is the boundary. Side effect: commands that
  name `env.php.sample` or `auth.json.sample` are denied too.
- **`bin/magento app:config:dump` / `app:config:import` now ask** (hook). They rewrite `app/etc/config.php`/`env.php`; they don't print secrets.
- **OS sandbox on by default for macOS, Linux and WSL2.** `managed-settings.d/20-sandbox.json` (was `.optional`) with
  `failIfUnavailable: true`, `allowUnsandboxedCommands: false` and package registries pre-allowed (Packagist, `repo.magento.com`,
  npm, GitHub); other domains prompt. **Not deployed to native Windows** (it can't run there and Claude Code would refuse to start).
- Tests: `managed_floor` checks the managed and template rules against the forms the hook denies (and that normal pushes are
  allowed), using a model of Claude Code's rule matching; and the sandbox settings.

**Action required by IT:** deploy `managed-settings.d/20-sandbox.json` to macOS, Linux and WSL2 machines (install `bubblewrap` and
`socat` on Linux/WSL2 first); do **not** deploy it to native Windows. Redeploy `managed-settings.json`.
**Action required by projects:** copy the new `Bash(...)` deny rules into `.claude/settings.json` (onboarding never overwrites an existing file).
Expect a one-time prompt per new network domain in sandboxed sessions; browser tests against the local store on Linux must run
through the runtime prefix (excluded from the sandbox).

## 1.6.0 — 2026-11-29
- **Project phase add-ons.** An optional `.claude/mage/phases/<phase>.md` (spec, implement, test, review, pr, docs) adds project steps
  to a company phase. Each phase skill reads it at one fixed step, after its main work and before the phase is marked done (so the
  phase grant, spec lock and evidence checks still apply), and reports which add-on steps ran. Add-ons never override company
  steps, checks or the STOP checkpoint; on a conflict the company rule wins and the developer is told.
- **Per-phase project skills.** `extensions.phase_skills` (`{"test": ["acme-erp-check"]}`, default `{}`) lists project skills a phase
  runs at the same step, in order.
- **Validation** (`mage-config.sh validate`, `/mage:onboard`): errors for an unknown phase, a missing `.claude/skills/<name>/SKILL.md`,
  or a company skill name; a warning for an add-on file that is not a known phase.
- `ticket.sh status` / `/mage:status` and the session context list each phase's add-on and phase skills.
- The file hook asks before Claude edits `.claude/mage/phases/*` (like `.claude/skills/` and `.claude/agents/`).
- `discover-project.sh --apply` creates `.claude/mage/phases/README.md` (rules + examples), never phase files.
- Docs: the 1.5.0 decision rows D15/D16 (phase grant, AC tests) are renumbered D21/D22; they clashed with existing IDs.
- Fixed a shellcheck warning in `hooks.sh` (1.5.0).

**Action required by projects:** none. Optional: re-run `/mage:onboard` to get the add-on README (it only creates missing files), then add phase files.

## 1.5.0 — 2026-11-29
Developer-experience release: no approval script, phases only by command, tests from acceptance criteria.

- **No separate approval step.** `approve.sh` is removed. `/mage:spec` ends with "the spec is ready; review it and, if you approve
  it, run `/mage:implement KEY`". Running `/mage:implement` is the approval: it writes `.ai-workflow/KEY/spec-lock.json` (SHA-256 of
  spec sections 1–4, who, when) and a `SpecLocked` audit event.
- **Spec lock.** If sections 1–4 of the spec change after `/mage:implement` started, the flow stops: code edits are denied,
  `implementation done` is refused, and `/mage:test`, `/mage:review`, `/mage:pr` and `/mage:docs` refuse with "run /mage:implement KEY
  to start again from implementation". PR preflight blocks too. Ticked steps, Pending (5), QA handoff (6), the state table and the
  progress log are not locked.
- **Phases only from typed commands.** A new `UserPromptExpansion` hook writes `.ai-workflow/phase-grant.json` when the developer types a
  plugin `/mage:` command (Claude cannot trigger it or write the file). `ticket.sh start/require/stage/capture-diff`, the file guard and
  a new Bash write guard (`sed -i`, redirects, `tee`, `git apply/restore`…) refuse phase work without the matching grant. Each phase
  may write only its own areas (code: implement; tests: implement/test; spec: spec, plus ticks/sections 5–6 later; docs: docs).
  A finished phase consumes the grant; a grant from another Claude session does not count.
- **Tests from acceptance criteria.** `/mage:test` writes at least one test per AC, named after it, and `ac-coverage.json`.
  `stage testing done` and PR preflight refuse while any AC lacks a test that exists and names it (or a justified manual check).
  The PR body gets an AC → test table.
- **Browser testing at onboarding.** `/mage:onboard` confirms an existing Playwright/Cypress setup, or asks the developer to choose
  Playwright (recommended), Cypress or "not now", shows the install commands and runs them only after OK. Stored in `testing.browser`.
- Config: `approvals` replaced by `workflow` (`enforce_phase_commands` locked true; `test_paths` superset; `setup_paths`).
  `classify-risk.sh` no longer prints `approval_required`.

**Action required by projects:** delete `approvals` from `.claude/magento-workflow.json` (the validator warns). Tell developers:
type the phase commands (normal prompts no longer run phases), and running `/mage:implement` is their approval of the spec.
Tickets in flight: run `/mage:implement KEY` once to create the spec lock. Projects with storefront code: re-run `/mage:onboard --check-only`
to settle the browser-testing decision.

## 1.4.0 — 2026-11-27
Hardening release from an external review of 1.1.0. Each item is enforced by scripts and covered by tests.

- **Phase completion is enforced by `ticket.sh`, not only by skill text.** `stage testing done` refuses missing, stale or FAIL
  gate evidence. `stage review done` refuses when `review.md`, `diff-review.md` or (when required) `security-review.md` is missing.
  `stage pr done` re-runs `pr-preflight.sh` and refuses unless it is READY. The demo stops on any BLOCKED preflight or refused transition.
- **Release-grade tests:** `tests/run-tests.sh --strict` (or `MAGE_STRICT=1`) turns every skipped check into a failure. CI runs
  strict mode with PHP (dom), xmllint and shellcheck installed, and runs `tests/live-guard-check.sh` against real Claude Code on pushes.
- **Secret protection:**
  - One secret list for company config, managed settings and the project template: env.php, auth.json, `.env*`, keys/certs,
    SSH keys, `.npmrc`, `.netrc`, `.magento.env.yaml.secret`. Home credential dirs are also denied
    (`~/.ssh`, `~/.aws`, `~/.magento-cloud`, Composer auth, Docker, kube, gh).
  - `Write(...)` deny rules removed: Claude Code never matches them. `Edit(...)` rules cover all writes.
  - The file hook now also guards **Grep** (path, cwd and `glob`) and resolves **symlinks**, denying if either side is protected.
  - It **fails closed**: a guard error denies protected paths and asks for everything else. PreToolUse hooks use `onFailure: block`.
  - Bash rules catch more readers (`tar`, `zip`, `perl`, `source`, `openssl`…) and recursive searches of `app/etc`.
  - Optional OS sandbox drop-in `managed/managed-settings.d/20-sandbox.json.optional`: the real boundary for Bash.
  - `tests/live-guard-check.sh` checks in a real headless Claude Code session that a fake secret never reaches the transcript.
- **Runtime-first PHP lint:** the hook and the `php_lint` gate lint inside `runtime.exec_prefix` first. Host PHP is used only when
  its major.minor matches `platform.php_version`; otherwise the result is ERROR / a notice, never a silent pass. XML uses xmllint,
  then PHP with the dom extension (host or runtime), else reports that it could not check.
- **Deletions count:** deleted (and renamed-away) files are part of risk classification, the gate fingerprint, `gates.json`,
  the unplanned-files list and triggers. Deleting `db_schema.xml` is a high-risk change.
- **Scope vs approval:** preflight blocks when the diff is HIGH risk but the plan was assessed lower, or when high-risk files changed
  outside the plan. The file hook asks before an unplanned high-risk file is edited. Updating the plan re-runs the approval rules.
- **Conditional required gates** (`quality_gates.triggers`, company triggers locked as a superset): XML → xml_wellformed, PHP →
  phpcs_magento2, business logic → unit, DI/module → di_compile, schema/data access → integration, API → api_rest/api_graphql;
  phpstan and frontend recommended. The AI no longer decides which gates count. `--only` cannot hide a required gate.
- **Technical debt:** phpcs/phpstan block only on violations in added lines (`new_violations_only`, locked); existing ones are reported as
  debt. New `scripts/baseline.sh capture|report` records and compares the debt (`.claude/mage-baseline.json`).
  Time-boxed waivers `quality_gates.exceptions` disclose a gate the project cannot run yet; a waiver never covers a FAIL.
- **Audit redaction** extended and tested per category: auth headers, URL credentials (DB/Redis/AMQP/git), query tokens, password/token
  flags, `mysql -p`, AWS keys, crypt keys, token formats, JWTs, PEM blocks, a high-entropy catch-all. What is logged, where it is
  kept and who can read it: governance.md 5.1.
- Fixed: a required gate skipped as "no changed files" counted against the overall result.

Action required by projects:
- **Any PHP change now requires phpcs, and business-logic changes require unit tests.** If the project cannot run them yet,
  the tech lead adds waivers (`quality_gates.exceptions`, max ~90 days) or the gates FAIL. Run `/mage:onboard --check-only` to see which.
- Managed settings now deny reading `.env.*` files, including `.env.example`; Claude can no longer read them. Copy needed non-secret keys into docs.
- `.magento.env.yaml` is no longer treated as a secret file (it is config, still high-risk). `.magento.env.yaml.secret` is.
- Roll out the updated `managed-settings.json`. Consider enabling the sandbox drop-in on macOS/Linux/WSL2 machines.
- Claude Code ≥ 2.1.295 is needed for `onFailure: "block"` on the PreToolUse hooks. On older versions, a crashed or timed-out hook does not block the tool call; the managed deny rules still apply.
- Optional: run `scripts/baseline.sh capture` and commit `.claude/mage-baseline.json`.

## 1.3.0 — 2026-11-27
- **New `mage:diff-reviewer` agent** (read-only: Read, Grep, Glob) runs in `/mage:review` alongside the code and security reviewers.
  It checks that the diff matches the spec: AC traceability with a coverage table, invented requirements, scope creep,
  hidden behaviour changes, missing work and test theater. Its findings (`DR-n`) block the PR like the others.
- **Deterministic scope check:** `ticket.sh capture-diff` writes `unplanned-files.txt` (changed files missing from the spec's
  "Files likely to change"). The diff-reviewer must account for each one, and `pr-preflight.sh` warns about them.
  `diff-review.md` is required by preflight. The code reviewer no longer duplicates scope checks.
- **Spec additions:** `## 5. Pending` (non-blocking follow-ups), `## 6. QA handoff` (summary of changes for testing + Gherkin
  scenarios, written by `/mage:pr` and published in the PR), and bug-only *Issue* / *Technical explanation* sections. Sections 5–6 are
  outside the approved Technical plan, so editing them never voids an approval.
- **Skill tool headers:** phase skills now declare `allowed-tools` (only the workflow scripts they run) and, for review and
  status, `disallowed-tools` for edit tools. Agents keep their `tools:` allowlists. Rationale in architecture.md D14.
- Docs: `developer-guide.md` is now `workflow-guide.md` (the manual), with a one-page "how it works" section and a troubleshooting/FAQ
  section. The README has a documentation index.
- Fixed: the root `.claude-plugin/marketplace.json`, `.github/` and `.gitignore` were missing from the 1.2.0 package; one shellcheck warning (SC2120).

Action required by projects: none. Tickets in review on 1.2.0 must re-run `/mage:review KEY` so `diff-review.md` exists before `/mage:pr`.

## 1.2.0 — 2026-11-27
- **`/mage:spec` replaces `/mage:analyze` and `/mage:plan`.** Six phases: spec → implement → test → review → pr → docs.
  A blocking open question holds back the plan; the developer answers with `/mage:spec KEY <answers>`.
- **`specs/<KEY>.md` is the ticket's source of truth**, committed with the branch: state table (the workflow state model),
  requirement, analysis, decisions, technical plan (steps as checkboxes) and progress log. It replaces `requirement.md`,
  `analysis.md`, `decisions.md`, `plan.md` and `meta.json`. Folder configurable with `spec.dir`.
- Resume: `ticket.sh start` is idempotent and resumes from an existing spec. Every phase command runs it, so any phase resumes
  a ticket on a new machine. The SessionStart hook prints the active ticket's state and points Claude to the spec, and on a
  fresh clone it names the spec that matches the branch.
- The approval hash now covers only the spec's Technical plan section (checkbox ticks normalised). `specs/` is excluded from
  gate fingerprints, risk classification and the captured diff. The spec's `Base branch:` line is used by the scripts.
- Fixed: on macOS, the BSD `script` approval driver in the tests and demo ended the session at stdin EOF.

Action required by projects:
- Rename `stages.analysis` / `stages.planning` in `.claude/magento-workflow.json` to `stages.spec` if you disabled them.
- Make sure `specs/` is not gitignored. Tickets in flight on 1.1: run `/mage:spec KEY`; it carries the old analysis and plan into the spec.

## 1.1.0 — 2026-11-26
- **Scripts rewritten in bash + jq.** Developer machines need no Python, Node or PHP; requirements are bash 3.2+ (macOS default) and jq 1.6+.
  All decision rules now live in `scripts/lib/mage.jq`. New `scripts/check-deps.sh`. If jq is missing, hooks degrade to "ask".
- **One command per phase.** `/mage:ticket` is removed. Every phase skill is user-only (Claude cannot chain phases) and ends at a STOP checkpoint naming the next command.
  `ticket.sh require <phase>` enforces order and approval. Re-running a phase marks later phases `stale`. Testing/review can't be skipped. Preflight checks that testing/review are done.
- The test engineer writes browser tests with the project's Playwright/Cypress (`testing.commands.frontend`). Discovery prefers Playwright and notes when no browser framework exists.
- Validation suite ported to `tests/run-tests.sh`, with shellcheck and bash-3.2 construct checks.

Action required by projects:
- `.claude/settings.json` permission allow-rules: replace `python3 *mage*/scripts/*.py` entries with the `bash *mage*/scripts/*.sh` entries from `templates/project/.claude/settings.json`.
- Install jq ≥ 1.6 on developer machines.

## 1.0.0 — 2026-11-26
Initial release.
- Lifecycle skills (ticket, analyze, plan, implement, test, review, pr, docs), onboarding and status.
- Five agents with least-privilege tools; read-only reviewers on a captured diff.
- Hooks: SessionStart context, Bash/file guards, plan-approval gate (hash-bound, human-only), post-edit checks, audit log.
- Config resolver with locked / superset / max policy and project cross-checks (MCP allow-list, web policy, agent shadowing).
- Quality gates with PASS / PASS_WITH_GAPS / FAIL, evidence files and diff fingerprint; PR preflight.
- Magento standards: 13 references incl. security, frontend (Luma/Hyvä/PWA), Cloud deployment, anti-patterns.

Action required by projects: none (new).
