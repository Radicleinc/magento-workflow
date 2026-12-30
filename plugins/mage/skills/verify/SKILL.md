---
name: verify
description: Phase 5 of the Magento workflow - the slow checks, run once after the review has passed. Checks the environment and the local store first, writes the deferred browser / integration / API tests (browser tests per user flow), runs the full gate set once, completes the AC coverage, then stops. Skipped automatically when nothing was deferred.
argument-hint: <TICKET-KEY> [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/test-readiness.sh *)
---

# Phase 5 — Verification (slow checks, after review) for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

`/mage:test` ran the fast checks and deferred the slow ones. This phase runs them **once**, on code the reviewers have already
accepted, so a review finding no longer costs a second browser or integration run.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require verify`. If it fails, show the message and stop (not typed by the developer,
  an earlier phase missing or stale, or the spec changed after `/mage:implement` started).
- **The review must have passed.** Read the `review-findings` blocks in `.ai-workflow/$0/review.md`, `diff-review.md` and
  `security-review.md`. If any finding at a blocking severity (`review.block_on_severity`) is still `open`, STOP: the code will change
  again, so the slow tests would run twice. Tell the developer to fix it first: `/mage:implement $0 fix <ids>`, `/mage:test $0`,
  `/mage:review $0`, then `/mage:verify $0`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage verify in_progress`
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh status` shows what was deferred ("verify needed"): the slow gates and the acceptance
  criteria whose test is not written yet.
- **Environment check:** `bash ${CLAUDE_PLUGIN_ROOT}/scripts/test-readiness.sh --tier full`.
  If it prints **NOT READY**: show its output and STOP. Do not start containers or proxies, install tools, change DNS or certificates,
  import a database, change the store URL or build a workaround to reach the store. Use only the configured
  `testing.browser.base_url`. Tell the developer what failed and the fix the script printed; they re-run `/mage:verify $0` when the
  environment works. Leave the phase `in_progress`.

## 2. Delegate to the `mage:magento-test-engineer` agent
Pass it:
- **mode: `verify`** (this phase);
- the deferred entries from `.ai-workflow/$0/ac-coverage.json` and the acceptance criteria they belong to;
- the ticket dir and the plugin root `${CLAUDE_PLUGIN_ROOT}`;
- the effective `testing.commands`, `testing.browser` (framework, `base_url`, `test_dir`, `policy`) and `testing.fixtures`;
- `.ai-workflow/$0/test-handoff.md` if it exists, and any feedback from the arguments;
- whether this is a repeat run (tests for the deferred criteria already exist): then only the affected tests change.

### What the agent writes
- **Browser tests: one per user flow** (`testing.browser.policy`, default `per_flow`). Each deferred entry names its flow; the criteria
  of one flow share one test, and the test title names all of them (`test('AC3 AC5: guest sees points in mini-cart and at checkout', …)`).
  With `per_criterion` the project asked for one test per criterion.
  Use the local store URL from `testing.browser.base_url`, stable selectors (roles, `data-testid`), web-first assertions, no sleeps,
  no real customer data, never a production URL. One viewport, unless a criterion is about layout at another size. Reuse the
  project's existing helpers and page objects before writing new ones.
- **Integration tests** for the deferred `integration:` entries (`Test/Integration`, DB isolation, fixtures) and **API-functional
  tests** for the `api:` entries, where the project can run them.
- **Test data** comes from the project's fixtures: `testing.fixtures.setup` when configured, otherwise fixtures inside the tests.
  Never change the development database by hand (no SQL writes, no `config:set`, no imports) to make a test pass. If the data a test
  needs cannot be created by a fixture, stop and report it.
- Each deferred entry in `ac-coverage.json` becomes a real test entry (file, name, type) or, if it truly cannot be automated here, a
  manual check with the reason. Nothing may stay deferred.

### One full gate run
The agent iterates on a failing test by running that one test file. When its tests pass it runs the full gate set **once**:
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh`
- Test gates run the tests of this change (the changed modules' tests and the changed browser specs); whole suites are CI's job.
- Gates that passed in `/mage:test` and whose inputs did not change are reused, not run again.
- A long run should be started in the background and awaited; a gate's output can be followed in `.ai-workflow/$0/logs/<gate>.live.log`.

### Limits
- **Two attempts.** If the same test still fails after two fixes, stop and report it with the log excerpt.
- **Scope.** No mutation testing, no extra proof scripts, no evidence files beyond `ac-coverage.json` and the gate results, unless the spec asks.
- **No production-code changes** and no environment or data repair in this phase.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/verify.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `verify` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 3. Report the evidence honestly
Read `test-results.md` yourself and show the gate table **verbatim**:
- Say PASS only where the table says PASS. Report SKIPPED and ERROR gates as "not executed" with the reason.
- A reused result is a real earlier run on unchanged inputs; say when it ran. Show the "Waived" list; a waived gate was NOT executed.
- State which suites were left to CI (a test gate ran only this change's tests).
- "Local files not part of this change" in `test-results.md` were not checked and block nothing; name them once as information.
- If a slow test fails because of a production-code defect, describe the defect (file, line, failing assertion) and recommend
  `/mage:implement $0 <fix description>`. The fix is then re-tested and re-reviewed before this phase runs again.

Then mark the phase. `ticket.sh` checks the evidence itself and refuses `verify done` when `gates.json` is missing, stale, FAIL or
still has deferred gates, or when a criterion is still deferred:
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage verify done --note "overall=<PASS|PASS_WITH_GAPS>"`
- or, if the overall result is FAIL: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage verify failed --note "<what failed>"`

## 4. STOP — phase checkpoint
Do not prepare the PR. Reply with:
1. The acceptance-criteria coverage table from `ac-coverage.json` (AC, test file and name, type), marking the tests added in this phase.
2. The gate table, verbatim, plus the list of gates not executed.
3. **Next steps:**
   - a slow test found a defect: `/mage:implement $0 <fix>`, then `/mage:test $0`, `/mage:review $0` and `/mage:verify $0` again
   - more or different tests: `/mage:verify $0 <feedback>`
   - to continue: `/mage:pr $0`
