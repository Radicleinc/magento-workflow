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
                              plan steps, ticks them                                                        secrets, php -l
 /mage:test KEY               writes a test per acceptance criterion          AC → test table, gate table   run-gates.sh records evidence;
                              (browser tests for storefront ACs), runs gates  (what didn't run)             ac-coverage.json is checked
 /mage:review KEY             3 read-only reviewers: spec conformance,        findings + AC coverage        unplanned-files.txt (scope)
                              Magento code quality, security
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

   Check with `bash ~/.claude/plugins/cache/company-engineering-v1/mage/<version>/scripts/check-deps.sh`. `/mage:onboard` runs this check for you.
3. Open the repo and start `claude`. Accept the prompt to install the `mage` plugin, which `.claude/settings.json` requests. To install manually: `/plugin install mage@company-engineering-v1`.
4. If your environment differs from the team default (for example DDEV instead of Warden, or PHP on the host), copy `.claude/magento-workflow.local.json.example` to `.claude/magento-workflow.local.json`. Only the `runtime` and `developer` keys are allowed in that file.
5. Run `/mage:status`. The config must validate with 0 errors.

## One command per phase: you review between phases
There is no command that runs the whole cycle. You run each phase yourself, review its output, and then run the next.
Claude stops at the end of every phase with a **checkpoint**: what it did, what you should review, and the next command.

| # | Command | Produces | You review | Then |
|---|---|---|---|---|
| 1 | `/mage:spec KEY [ticket text or URL]` | `specs/KEY.md`: requirement, ACs, analysis, decisions, technical plan, risk level. Ends with "the spec is ready; review it and, if you approve, run `/mage:implement KEY`" | ACs, open questions (answer with `/mage:spec KEY <answers>`), approach, DB, BC, test plan. High risk: have your tech lead read it. Commit the spec | `/mage:implement KEY` |
| 2 | `/mage:implement KEY [steps]` | Spec lock (your approval), code changes (uncommitted) | `git diff` | `/mage:test KEY` |
| 3 | `/mage:test KEY [--include …]` | A test per acceptance criterion (`ac-coverage.json`), `test-results.md` (real gate evidence) | AC → test table; gate table; which gates didn't run | `/mage:review KEY` |
| 4 | `/mage:review KEY` | `diff-review.md` (spec conformance + AC coverage), `review.md`, `security-review.md` | Triage the findings (fix / accept / false-positive) | `/mage:pr KEY` |
| 5 | `/mage:pr KEY [--create-draft]` | Preflight, commits (after your OK), `pr.md` | The PR text | `/mage:docs KEY` |
| 6 | `/mage:docs KEY` | Docs where warranted | The docs | done |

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

**Fix loop after review:** `/mage:implement KEY fix CR-1, SEC-2`, then `/mage:test KEY`, then `/mage:review KEY` (which re-reviews and verifies the fixes), then `/mage:pr KEY`.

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
- `/mage:test` writes tests **from the acceptance criteria**: at least one per criterion, named after it (`AC1: …`). Criteria a shopper
  sees get a browser test when the project has a browser framework. The result is `ac-coverage.json`, and testing can't be marked done
  until every criterion is covered (or has a written reason why it is checked manually).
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
| Preflight warns about unplanned files | Files changed that the spec's plan doesn't list | Either remove the change, or update the plan with `/mage:spec KEY <why>` and restart from `/mage:implement KEY` |
| A phase shows `stale` | An earlier phase was re-run | Re-run it; its old output may no longer match |
| Gate shows `ERROR` | The tool isn't installed or reachable (e.g. no `vendor/`, container not running) | Fix the environment, or accept it as a gap that the PR states |
| `[mage-guard] … jq is not installed` | jq missing | Install jq (see "First time on a project") |
| Lost session / new laptop / handed-over ticket | Local state is gone | Pull the branch, `/mage:status KEY`, run the Next command. Run `/mage:implement KEY` (re-locks), then test and review before PR |
| Claude says "type /mage:… " instead of doing what you asked | Phase work is only done inside phase commands | Type the command. Questions and explanations work in normal prompts |

**Can I skip phases?** Projects can disable the optional ones (spec, implementation, pr, docs) in config. Testing and review always run.
**Can I just review my own hand-written change?** Yes: create the spec with `/mage:spec KEY`, then run `/mage:review KEY`. The diff-reviewer checks the change against that spec.
**Where do I change what the workflow does for my project?** `.claude/magento-workflow.json`, see [configuration-reference.md](configuration-reference.md).
