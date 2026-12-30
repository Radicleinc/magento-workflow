---
name: test
description: Phase 3 of the Magento workflow - the fast checks before review. Checks the environment first, completes the unit tests so every acceptance criterion is covered or explicitly deferred, runs the static gates, unit tests and build once, records evidence and AC coverage, then stops for developer review. Slow tests (browser, integration, API) run once in /mage:verify, after review.
argument-hint: <TICKET-KEY> [--include extra,gates] [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/test-readiness.sh *)
---

# Phase 3 — Testing (fast checks, before review) for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

This phase is the cheap, repeatable part of testing: unit tests, static analysis and the build. It runs again after every fix, so it
must stay short. The slow tests (browser, integration, API) run **once**, in `/mage:verify`, after the review has passed.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require testing`. If it fails, show the message and stop. It fails when the developer
  did not type this command, or when the spec changed after `/mage:implement` started; then the flow restarts from `/mage:implement $0`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing in_progress`
- **Environment check:** `bash ${CLAUDE_PLUGIN_ROOT}/scripts/test-readiness.sh --tier fast`.
  If it prints **NOT READY**: show its output and STOP. Do not start containers, install tools, edit configuration, import data or
  look for another way to reach the project runtime. Repairing a machine is the developer's job and is not testing. Tell the developer
  what failed and the fix the script printed, and that they re-run `/mage:test $0` when it is fixed. Leave the phase `in_progress`.

## 2. Delegate to the `mage:magento-test-engineer` agent
Pass it:
- **mode: `fast`** (this phase);
- the acceptance criteria from section 1 of `specs/$0.md`, the Test plan from section 4, and `git diff --stat`;
- the ticket dir and the plugin root `${CLAUDE_PLUGIN_ROOT}`;
- the effective `testing.commands`, `testing.browser` and `quality_gates.slow_gates` from the session summary, so it does not rediscover them;
- `.ai-workflow/$0/test-handoff.md` if it exists (the developer agent's notes on what to cover);
- **whether this is a re-test.** If `.ai-workflow/$0/ac-coverage.json` already exists, say so and pass the developer's feedback from the
  arguments. On a re-test the agent only touches the tests of the criteria and files that changed since the last run. It does not
  rewrite, re-read or re-prove tests that are unaffected;
- any extra `--include` gates from the arguments. You do not choose which gates are required: the company/project triggers in
  `quality_gates.triggers` do that from the changed and deleted files.

### Which test proves which criterion
Tests come **from the acceptance criteria in section 1**, at the lowest level that really proves each one:
- **Unit first.** `/mage:implement` already wrote unit tests with the code. The agent checks that every criterion that can be proven
  by a unit test has one that names it (method name, `@ac AC1` docblock tag), and adds the missing ones and the negative cases.
- **Slow tests are deferred, not skipped.** A criterion that needs a browser, the database or an HTTP API (a shopper-visible flow,
  schema or repository behaviour, a REST/GraphQL contract) gets `"deferred": "browser: <flow>"`, `"integration: <case>"` or
  `"api: <case>"`. Its test is written and run in `/mage:verify`. Do not write or run browser, integration or API tests in this phase.
- **Browser tests cover user flows, not single criteria** (`testing.browser.policy`, default `per_flow`): group the storefront criteria
  into the few journeys a shopper actually takes, and give every criterion of one journey the same flow name. One browser test per
  flow then proves several criteria.
- A criterion that truly cannot be automated in this project (for example it needs a third-party sandbox) gets a written manual check
  with the reason. A manual check is only for a criterion with no automated test; never add one on top of a test.
- The agent writes `.ai-workflow/$0/ac-coverage.json`:
  ```json
  {"criteria": [
    {"ac": "AC1", "tests": [{"file": "app/code/Acme/Loyalty/Test/Unit/Model/PointsCalculatorTest.php", "name": "testAc1VipMultiplier", "type": "unit"}]},
    {"ac": "AC3", "tests": [], "deferred": "browser: guest sees points in the mini-cart and at checkout"},
    {"ac": "AC4", "tests": [], "manual": "Needs the ERP sandbox; covered by QA scenario 4."}
  ]}
  ```
  `ticket.sh stage testing done` refuses unless every criterion in the spec has an entry: a test file that exists and names the
  criterion, a deferred slow test, or the manual reason.

### One gate run
The agent iterates on a failing test with the test command itself, on that one file (for example the unit command with the test
file's path). When its tests pass it runs the gates **once**:
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh --tier fast [--include extra]`
That writes `.ai-workflow/$0/test-results.md`, `gates.json` and `logs/`. Slow gates appear as `DEFERRED`. A gate whose inputs did
not change since it last passed is reported as reused instead of being run again.

### Limits
- **Two attempts.** If the same test or gate still fails after two fixes, stop and report it. Do not keep trying.
- **Scope.** Do what the test plan says. No mutation testing, no extra proof scripts, no evidence files beyond the ones named here,
  unless the spec asks for them.
- **No environment or data changes.** No database writes, no `config:set`, no containers. If a test needs data, it uses fixtures or mocks.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/test.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `test` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 3. Report the evidence honestly
Read `test-results.md` yourself and show the gate table **verbatim**:
- Say PASS only where the table says PASS.
- Report SKIPPED and ERROR gates as "not executed" with the reason. Never describe them as passing.
- Report **DEFERRED** gates as "not executed yet: they run in `/mage:verify` after review". A reused result is a real earlier run; say when it ran.
- Show the "Gates this change triggered" and "Waived" lists from `test-results.md`. A waived gate was NOT executed; say so.
- If `test-results.md` lists "Local files not part of this change", name them once as information: they were not checked and
  block nothing. Do not fix, lint, delete or stash them. A file that does belong to the ticket is included by staging it
  (`git add <file>`) or by adding it to the plan.
- phpcs/phpstan block only on violations in lines this change added; pre-existing ones appear as "debt". Report the debt count; don't fix unrelated legacy code unless the plan says so.
- If a failure comes from pre-existing problems outside the change, show the log evidence and let the developer decide. Do not silence it, and never add or extend a waiver yourself: waivers are the tech lead's decision.
- If the overall result is FAIL because of a production-code defect, describe the defect and recommend `/mage:implement $0 <fix description>`. Don't fix production code in this phase.

Then mark the phase. `ticket.sh` checks the evidence itself and refuses `testing done` when `gates.json` is missing, stale or FAIL:
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing done --note "overall=<PASS|PASS_WITH_GAPS>; deferred: <gates and criteria, or none>"`
- or, if the overall result is FAIL: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing failed --note "<what failed>"`

## 4. STOP — phase checkpoint
Do not start the review. Reply with:
1. The acceptance-criteria coverage table from `ac-coverage.json` (AC, test file and name or the deferred flow, type), then any other tests added.
2. The gate table, verbatim, plus the list of gates not executed and the list deferred to `/mage:verify`.
3. **Next steps:**
   - fix code: `/mage:implement $0 <fix>`, then `/mage:test $0` again (only the affected tests and gates run again)
   - more or different tests: `/mage:test $0 <feedback>`
   - to continue: `/mage:review $0`; after the review passes, `/mage:verify $0` runs the deferred tests and gates once
