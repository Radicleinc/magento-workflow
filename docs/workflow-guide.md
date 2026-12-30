# Workflow guide (developer manual)

This is the manual for the `mage` workflow: how it works, what each command does, how to resume or hand over a ticket,
and what to do when something blocks you. Admins: see [governance.md](governance.md). Design rationale: [architecture.md](architecture.md).

## How it works, on one page
```
 You type                     Claude does (then STOPS)                       You check                     Deterministic guard
 ───────────────────────────  ─────────────────────────────────────────────  ────────────────────────────  ──────────────────────────────
 /mage:spec KEY [ticket]      writes specs/KEY.md: requirement, ACs,          the spec: ACs, open           classify-risk.sh sets the risk
                              analysis, decisions, technical plan;            questions, plan
                              says "spec ready - review, then implement"      (answer: /mage:spec KEY ...)
 /mage:implement KEY [steps]  = your approval: locks the spec, codes the      git diff                      spec lock; hooks: no vendor/
                              plan steps with their unit tests, fast check                                  secrets, php -l
 /mage:test KEY               fast checks: completes unit tests per AC,       AC → test table, gate table   test-readiness.sh first;
                              static gates, build; defers slow tests          (what ran, what is deferred)  run-gates.sh --tier fast
 /mage:review KEY             3 read-only reviewers: spec conformance,        findings + AC coverage        unplanned-files.txt (scope)
                              Magento code quality, security
 /mage:verify KEY             slow checks, once: browser tests per user flow, AC → test table, gate table   test-readiness.sh (store up?);
                              integration/API tests, full gate run                                          run-gates.sh; skipped if nothing deferred
 /mage:pr KEY                 QA handoff into the spec, commits (your OK),    PR text                       pr-preflight.sh go/no-go
                              PR description, optional draft PR
 /mage:docs KEY               README / API / config / ADR where warranted     docs                          ─
```
- **The spec is the memory.** Every phase reads `specs/KEY.md` first and writes its results back. A state table at the top says which
  phases are done and what to run next. The file is committed with the branch, so a new session, machine or developer picks up from it.
- **You drive, by command only.** Claude never starts the next phase, and a phase runs only when you type its `/mage:` command.
  Asking in a normal prompt ("implement it", "write the tests") is refused: Claude tells you the command. The hooks enforce this.
- **Running `/mage:implement` is your approval of the spec.** It locks the spec as it is. If the spec changes afterwards, every later
  phase stops and the flow restarts from `/mage:implement`.
- **Scripts decide pass/fail, not the AI:** risk, spec lock, AC coverage, gate results, stale evidence, open blocking findings, unplanned files.
- **Guards are always on.** Secrets, vendor code, production, merges and force-pushes are blocked for every prompt, not only inside the workflow.

## First time on a project
1. Install Claude Code. IT deploys the company-managed settings.
2. Make sure `bash` and `jq` are available. jq is the only extra tool, and you don't need Python, Node or PHP on your machine.
   - macOS 15+: preinstalled. Older macOS: `brew install jq`.
   - Linux: `sudo apt-get install jq`.
   - Windows: Claude Code uses Git Bash; run `winget install jqlang.jq`.

   Check with `bash ~/.claude/plugins/cache/radicle-engineering/mage/<version>/scripts/check-deps.sh`. `/mage:onboard` runs this check for you.
3. Open the repo and start `claude`. Accept the prompt to install the `mage` plugin, which `.claude/settings.json` requests. To install manually: `/plugin install mage@radicle-engineering`.
4. If your environment differs from the team default (for example DDEV instead of Warden, or PHP on the host), copy `.claude/magento-workflow.local.json.example` to `.claude/magento-workflow.local.json`. Only the `runtime` and `developer` keys are allowed in that file.
5. Run `/mage:status`. The config must validate with 0 errors.

## One command per phase: you review between phases
There is no command that runs the whole cycle. You run each phase yourself, review its output, and then run the next.
Claude stops at the end of every phase with a **checkpoint**: what it did, what you should review, and the next command.

| # | Command | Produces | You review | Then |
|---|---|---|---|---|
| 1 | `/mage:spec KEY [ticket text or URL]` | `specs/KEY.md`: requirement, ACs, analysis, decisions, technical plan, risk level. Ends with "the spec is ready; review it and, if you approve, run `/mage:implement KEY`" | ACs, the questions it asks you during the run (one left open is answered with `/mage:spec KEY <answers>`), approach, DB, BC, test plan. High risk: have your tech lead read it. Commit the spec | `/mage:implement KEY` |
| 2 | `/mage:implement KEY [steps]` | Spec lock (your approval), code changes with their unit tests (uncommitted), the fast check's result | `git diff` | `/mage:test KEY` |
| 3 | `/mage:test KEY [--include …]` | Fast checks before review: unit tests completed per acceptance criterion, static gates, build. `ac-coverage.json` (each criterion: a test, a deferred slow test, or a manual reason), `test-results.md` | AC → test table; gate table; what is deferred to verify | `/mage:review KEY` |
| 4 | `/mage:review KEY` | `diff-review.md` (spec conformance + AC coverage), `review.md`, `security-review.md` | Triage the findings (fix / accept / false-positive) | `/mage:verify KEY` (or `/mage:pr KEY` when nothing was deferred) |
| 5 | `/mage:verify KEY` | Slow checks, once, after the review passed: browser tests per user flow, integration/API tests, the full gate run. Skipped by the workflow when nothing was deferred | AC → test table; gate table | `/mage:pr KEY` |
| 6 | `/mage:pr KEY [--create-draft]` | Preflight, commits (after your OK), `pr.md` | The PR text | `/mage:docs KEY` |
| 7 | `/mage:docs KEY` | Docs where warranted | The docs | done |

**Changing a phase's output:** run the same command again with feedback, for example `/mage:spec NWO-12 use an observer, not a plugin`.
Claude revises the artifact and marks later phases `stale`, so they must be re-run. If implementation had started, the changed spec
also stops the flow until you run `/mage:implement KEY` again. Ticking implementation steps and the Pending / QA handoff sections
don't count as spec changes.

**Order is enforced.** A phase refuses to start unless you typed its command and the earlier enabled phases are done (`ticket.sh require`):
- `/mage:test`, `/mage:review`, `/mage:pr` and `/mage:docs` also refuse when the spec changed after `/mage:implement` started;
- testing can't be marked done until every acceptance criterion has a test (or a justified manual check);
- testing and review can't be skipped;
- the PR preflight blocks if the gate evidence is stale or blocking findings are still open.

**Commands only.** The `UserPromptExpansion` hook records each `/mage:` command you type as a *phase grant*. `ticket.sh` and the
file and Bash guards check it: code edits need `/mage:implement`, test files `/mage:implement` or `/mage:test`, the spec `/mage:spec`
(later phases may only tick steps or fill Pending / QA handoff), docs `/mage:docs`. Finishing a phase uses up the grant. Without a
grant, Claude can still read, explain and answer questions, but it can't change the project.

**Fix loop after review:** `/mage:implement KEY fix CR-1, SEC-2`, then `/mage:test KEY`, then `/mage:review KEY` (which re-reviews and verifies the fixes), then `/mage:verify KEY` and `/mage:pr KEY`.
The loop is cheap on purpose: `/mage:test` runs only the fast checks, touches only the tests the fix affects, and reuses the result of
every gate whose inputs did not change. The slow tests wait for `/mage:verify`, so they run once, on code the reviewers accepted.

## Why testing is split around the review
A review finding or a spec change sends a ticket back through testing. When testing included the browser suite, each round cost a full
slow run. So the work is split by cost:

| | `/mage:implement` | `/mage:test` (before review) | `/mage:verify` (once, after review) |
|---|---|---|---|
| Tests written | unit tests, with the code | missing unit tests and negative cases | browser tests (one per user flow), integration, API |
| Gates run | fast check, not recorded as evidence | `--tier fast`: lint, XML, secrets, forbidden patterns, phpcs, phpstan, unit, `di_compile` | everything; fast gates with unchanged inputs are reused |
| Environment needed | runtime | runtime | runtime **and** the local store |

Rules that keep it fast:
- **Environment first.** `/mage:test` and `/mage:verify` run `test-readiness.sh` before anything else. If the runtime or the store does
  not answer they stop and tell you what to start. Claude does not repair an environment: no containers, proxies, DNS, certificates,
  database imports or alternative store URLs.
- **Lowest level that proves it.** A criterion proven by a unit test gets no browser test. Browser tests cover user flows
  (`testing.browser.policy: per_flow`), so one test proves all the criteria of a journey.
- **This change's tests, not the whole suite.** A test gate runs the changed modules' tests and the changed browser specs. Full
  regression suites are CI's job; the PR says so. A project without CI for a suite sets `quality_gates.scope.<gate>: "full"`.
- **No repeated work.** A gate that passed is reused while its inputs are unchanged (the report says "reused" and when it really ran).
- **Stop instead of looping.** After two failed fixes of the same test or gate Claude stops and reports. Gates have time budgets.
- **Reproducible test data.** Tests use fixtures (`testing.fixtures.setup`), never hand edits to the development database.
- `/mage:status KEY` shows where the time went: runs and active minutes per phase, seconds per gate.

**Project add-on steps:** a project can add steps to any phase with `.claude/mage/phases/<phase>.md`, and run project skills in a
phase with `extensions.phase_skills`. The phase runs them after its main work, before it is marked done, and says which ran.
They add steps only; company steps, checks and the checkpoint stay. `/mage:status` lists them.

**Partial use:** on hand-written code you can run just `/mage:review KEY`. It needs the earlier phases marked done, or skipped by project config. If you want only an ad-hoc review without a ticket, ask Claude to "review my diff using the magento-standards skill".

`/mage:status [KEY]` shows each phase's state (pending / in_progress / done / stale / failed), the artifacts, the spec-lock state and the next command.

## The spec file: `specs/KEY.md`
One file per ticket, committed with the branch. It is the source of truth for every phase, for a new session, and for the
next developer if the ticket is handed over.

| Part | Holds | Written by |
|---|---|---|
| State table (top) | Each phase's status, last update, note, and the **Next** command | `ticket.sh` only |
| Header | Source, base branch (used by gates, diff and preflight), creation date | `ticket.sh start` |
| 1. Requirement | Restated requirement, original ticket text, acceptance criteria | `/mage:spec` |
| 2. Analysis | Affected areas with evidence, dependencies, security, performance, complexity | `/mage:spec` |
| 3. Decisions and open questions | Every answer, with who decided and when; blocking questions | `/mage:spec` (your answers) |
| Issue / Technical explanation (bugs only) | Observed vs expected, reproduction; confirmed root cause with evidence | `/mage:spec` |
| 4. Technical plan | Risk, approach, files, steps as checkboxes, DB, BC, test plan, deployment, rollback | `/mage:spec`; `/mage:implement` ticks steps |
| 5. Pending | Non-blocking loose ends: follow-ups, deferred review findings, non-blocking questions | any phase; `/mage:pr` publishes them |
| 6. QA handoff | Summary of changes for testing (product terms) and Gherkin QA scenarios, one per AC | `/mage:pr` writes and publishes it |
| Progress log (last) | One line per phase change, with time, note and git user | `ticket.sh` |

Phase status: `pending` → `in_progress` → `done` \| `failed` \| `skipped`. A `done` phase becomes `stale` when an earlier phase
changes. Don't edit the state table or the progress log by hand.

**Spec lock.** `/mage:implement` locks sections 1–4 (and the bug sections). Changing them afterwards, by hand or with `/mage:spec`,
stops the flow until you run `/mage:implement KEY` again. Sections 5–6, the state table, the progress log and ticked steps are not locked.

## Resuming a ticket
- **Lost session:** start Claude again. The session-start hook prints the active ticket's state table and points Claude to the spec.
- **Handover / another machine:** pull the branch, run `/mage:status KEY`, then the Next command it prints. Any phase command
  makes the ticket active on that machine. Before handing over, commit and push the spec and any work in progress.
- Local evidence is not in git. On a new machine, run `/mage:implement KEY` again (it re-locks the spec), then `/mage:test` and
  `/mage:review` before `/mage:pr`.

## Where things are
- **`specs/KEY.md`:** the spec (committed).
- **`.ai-workflow/KEY/`** (local, gitignored):
  - `spec-lock.json` (written when `/mage:implement` starts: who, when, spec SHA-256);
  - `test-results.md`, `gates.json`, `logs/`, `ac-coverage.json` (acceptance criterion → tests);
  - `diff.patch`, `changed-files.txt`, `unplanned-files.txt`, `diff-review.md`, `review.md`, `security-review.md`;
  - `preflight.json`, `pr.md`.
- **`.ai-workflow/phase-grant.json`:** the `/mage:` command you typed last (written by the hook only).
- **`.ai-workflow/audit.jsonl`:** every phase command you typed, the spec lock, and every edit and command run by Claude or its agents, with secrets redacted.

## Approving the spec
There is no separate approval step and no script to run. When `/mage:spec` says the spec is ready, read `specs/KEY.md`. If you
agree, run `/mage:implement KEY`: that is your approval, and it is recorded (who, when, spec hash) in `spec-lock.json` and the
audit log. For a high-risk spec, have your tech lead read it first; the PR review is the formal second pair of eyes.

## Browser / storefront testing
- `/mage:onboard` checks for Playwright or Cypress. If it finds one, it asks you to confirm the run command and the local store URL.
  If it finds none, it asks you to choose: **Playwright (recommended)**, Cypress, or not now. It shows the install commands and runs
  them only after your OK. The decision is stored in `testing.browser`, the command in `testing.commands.frontend`.
- Tests come **from the acceptance criteria**: every criterion gets a test that names it (`AC1: …`), at the lowest level that proves it.
  A criterion that needs a browser is marked `"deferred": "browser: <flow>"` in `ac-coverage.json` by `/mage:test`, and `/mage:verify`
  writes one browser test per user flow after the review. Testing can't be marked done until every criterion has a test, a deferred
  slow test or a written reason why it is checked manually; verify and the PR preflight accept no remaining deferral.
- `/mage:verify` uses only the configured `testing.browser.base_url`. If the store does not answer there, it stops.
- If the project declined browser testing, storefront criteria get manual QA steps (in `ac-coverage.json` and the PR).
- Claude in Chrome is **not** used as a test gate (see `docs/architecture.md` for why).

## When a hook blocks something
Messages start with `[mage-guard]` and explain why.
- `deny` is policy. Don't try to work around it. If the action is legitimate and within your own authority, do it yourself; for example, a production deploy goes through the release process.
- `ask` means you decide in the permission prompt.
- If jq is missing, every guarded action becomes `ask` until you install it.
- Report false positives to the standards team (see governance.md).

## Truthfulness rules you can rely on
- "Tests passed" only appears with evidence from `run-gates.sh` in this ticket. `ERROR` and `SKIPPED` gates are listed as not run.
- Preflight blocks PRs with stale evidence, open critical/high findings, a spec changed after implementation started, acceptance criteria without tests, or testing/review phases that aren't done.
- You remain the author: review every diff before committing.

## Scenario playbooks
See [usage-examples.md](usage-examples.md).

## Tips
- The base branch is `origin/main` unless the project sets `git.base_branch`, or you set `developer.base_branch` locally or `MAGE_BASE_BRANCH`.
- For long plans, run `/mage:implement KEY 1-3` and then `/mage:implement KEY 4-6` to keep diffs reviewable. The phase stays `in_progress` until all steps are done.
- Projects can disable the optional phases (spec, implementation, pr, docs) in config. The spec file is still created, because it holds the state.
- The spec folder is `specs/` unless the project sets `spec.dir`. Testing and review can't be disabled.
- **Only the ticket's files are checked.** Gates, reviewers and the risk check look at the files committed on the branch or staged,
  the files in the spec's plan, the files the workflow wrote for the ticket, and other files in the same module or theme. Your other
  working-tree files (a local `app/etc/config.php` edit, generated files, scratch files) are listed as "local files not part of
  this change" and block nothing. If you changed a file by hand and it belongs to the ticket, stage it: `git add <file>`.
- **The spec and git.** Each phase updates the state table in the spec, so the file shows as modified until `/mage:pr` commits it
  with the code. `/mage:pr` and `/mage:docs` write the state first and commit afterwards; `/mage:status KEY` says when the spec
  still has to be committed. A project that does not want specs in the repository sets `spec.commit` to `false`.
- **GitHub CLI.** `gh` is optional and only used on GitHub remotes (draft PR, reading issues). Without it `/mage:pr` prints the PR
  title and description to paste. The workflow never installs tools; `/mage:onboard` shows the install commands.

## Troubleshooting and FAQ

**"Refusing testing -> done" / "review -> done" / "pr -> done".** `ticket.sh` checks the evidence before it records a phase as done. Testing needs a fresh, non-FAIL `gates.json` (re-run `/mage:test` after any code change, including deletions). Review needs `review.md`, `diff-review.md` and `security-review.md`. PR needs a READY preflight. There is no override: fix the cause, or mark the phase `failed`.

**"phpcs required: PHP changed" but phpcs isn't installed.** Company triggers decide which gates a change requires (see configuration-reference.md, "Company gate triggers"). Install the tool, or ask the tech lead to add a time-boxed waiver in `quality_gates.exceptions`. Claude must not add waivers. A waiver shows the gap in the evidence and the PR; it never turns a FAIL into a pass.

**phpcs reports violations I didn't write.** Only violations in lines your change added block. Older ones in the same files are reported as debt. Ask Claude to run `baseline.sh report` to see whether the project's debt went up or down since onboarding.

**"The change is HIGH risk but the spec plan was assessed as LOW" / "High-risk files changed outside the plan".** The diff grew beyond what was planned. Add the files to "Files likely to change" with `/mage:spec KEY <what changed>`, then run `/mage:implement KEY` again.

**"PHP lint not run … host PHP 8.3 differs from the project's PHP 7.4".** Linting with the wrong PHP version can pass code that breaks on the server. Start the project's runtime (Warden/DDEV/docker) so `runtime.exec_prefix` works, or install the matching PHP.

| Symptom | Cause | What to do |
|---|---|---|
| "Cannot start 'X' … earlier phase(s) not complete" | Phases run in order | Run the command it names. `/mage:status KEY` shows the state |
| "Refusing: this phase was not started by a typed command" | You asked in a normal prompt, or typed a different phase | Type the command it names, e.g. `/mage:test KEY` |
| "STOP: the spec changed after /mage:implement started" | Sections 1–4 of the spec changed after implementation began | Check the change, then run `/mage:implement KEY` to restart from implementation |
| "Refusing testing -> done: acceptance criteria not covered" | An AC has no test naming it, or the test file is missing | `/mage:test KEY <which AC is missing>` |
| Preflight: evidence is STALE | Code changed after `/mage:test` | Run `/mage:test KEY` again, then `/mage:review KEY` |
| "Test environment … NOT READY" | The runtime, the store URL, the test database or the browser test dependencies are not available | Do what the `fix:` line says (usually start the environment), then type the phase command again. Claude will not repair it |
| Preflight: "Gates deferred to after review have not run" / "its test is still deferred" | `/mage:verify` has not run since the last `/mage:test` | `/mage:verify KEY` |
| A gate shows `DEFERRED` | It is a slow gate and this was the fast run | Nothing to fix: it runs in `/mage:verify KEY` |
| A gate says "required, but this change has no … tests to run" | The change triggers that gate but its modules have no such tests | Add the tests (`/mage:test KEY` for unit, `/mage:verify KEY` for the others), or a waiver from the tech lead |
| A gate shows `ERROR … timeout` | It ran longer than its budget | Look at `logs/<gate>.log`; if the time is legitimate, the lead raises `quality_gates.budgets.<gate>` |
| Preflight warns about unplanned files | Files changed that the spec's plan doesn't list | Either remove the change, or update the plan with `/mage:spec KEY <why>` and restart from `/mage:implement KEY` |
| A phase shows `stale` | An earlier phase was re-run | Re-run it; its old output may no longer match |
| Gate shows `ERROR` | The tool isn't installed or reachable (e.g. no `vendor/`, container not running) | Fix the environment, or accept it as a gap that the PR states |
| `[mage-guard] … jq is not installed` | jq missing | Install jq (see "First time on a project") |
| Lost session / new laptop / handed-over ticket | Local state is gone | Pull the branch, `/mage:status KEY`, run the Next command. Run `/mage:implement KEY` (re-locks), then test and review before PR |
| Claude says "type /mage:… " instead of doing what you asked | Phase work is only done inside phase commands | Type the command. Questions and explanations work in normal prompts |

**Can I skip phases?** Projects can disable the optional ones (spec, implementation, pr, docs) in config. Testing and review always run.
**Can I just review my own hand-written change?** Yes: create the spec with `/mage:spec KEY`, then run `/mage:review KEY`. The diff-reviewer checks the change against that spec.
**Where do I change what the workflow does for my project?** `.claude/magento-workflow.json`, see [configuration-reference.md](configuration-reference.md).
