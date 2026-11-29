---
name: test
description: Phase 3 of the Magento workflow - write tests for every acceptance criterion (unit, integration, API, browser/Playwright where the project has it), run the project's real quality gates, record evidence and AC coverage, then stop for developer review.
argument-hint: <TICKET-KEY> [--include extra,gates] [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh *)
---

# Phase 3 — Testing for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require testing`. If it fails, show the message and stop. It fails when the developer
  did not type this command, or when the spec changed after `/mage:implement` started; then the flow restarts from `/mage:implement $0`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing in_progress`

## 2. Delegate to the `mage:magento-test-engineer` agent
Pass it:
- the Test plan from section 4 of `specs/$0.md`, the acceptance criteria from section 1, and `git diff --stat`;
- the ticket dir and the plugin root `${CLAUDE_PLUGIN_ROOT}`;
- the effective `testing.commands` from the session summary;
- any extra `--include` gates from the arguments. You do not choose which gates are required: the company/project triggers in `quality_gates.triggers` do that from the changed and deleted files (an API change makes `api_rest` required, a DI change `di_compile`, and so on);
- any feedback.

### Tests come from the acceptance criteria
The agent writes tests **from the acceptance criteria in section 1**, not only from the diff:
- Every criterion (`AC1`, `AC2`, … including negative ones) gets at least one automated test at the lowest level that really proves it
  (unit → integration → API-functional → browser). Each test names its criterion in the test name, a docblock `@ac AC1` tag or a
  Playwright title such as `test('AC1: VIP customer sees points', …)`, so the link can be checked.
- **Storefront criteria** (something a shopper sees or does) get a **browser test** when `testing.browser.framework` is playwright or
  cypress (`testing.commands.frontend`). Use the local store URL from `testing.browser.base_url`, stable selectors (roles,
  `data-testid`), no sleeps, no real customer data, never a production URL.
- A criterion that truly cannot be automated in this project (for example it needs a third-party sandbox) gets a written manual check
  with the reason. Missing tooling is not a reason by itself when the tool is configured.
- The agent writes `.ai-workflow/$0/ac-coverage.json`:
  ```json
  {"criteria": [
    {"ac": "AC1", "tests": [{"file": "app/code/Acme/Loyalty/Test/Unit/Model/PointsCalculatorTest.php", "name": "testAc1VipMultiplier", "type": "unit"}]},
    {"ac": "AC3", "tests": [{"file": "tests/e2e/loyalty-points.spec.ts", "name": "AC3: points shown in mini-cart", "type": "browser"}]},
    {"ac": "AC4", "tests": [], "manual": "Needs the ERP sandbox; covered by QA scenario 4."}
  ]}
  ```
  `ticket.sh stage testing done` refuses unless every criterion in the spec has an entry, and every listed test file exists and names
  its criterion (or the manual reason is given).

The agent writes the tests and runs:
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh [--include extra]`
That writes `.ai-workflow/$0/test-results.md`, `gates.json` and `logs/`.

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
- Show the "Gates this change triggered" and "Waived" lists from `test-results.md`. A waived gate was NOT executed; say so.
- phpcs/phpstan block only on violations in lines this change added; pre-existing ones appear as "debt". Report the debt count; don't fix unrelated legacy code unless the plan says so.
- If a failure comes from pre-existing problems outside the change, show the log evidence and let the developer decide. Do not silence it, and never add or extend a waiver yourself: waivers are the tech lead's decision.
- If the overall result is FAIL because of a production-code defect, describe the defect and recommend `/mage:implement $0 <fix description>`. Don't fix production code in this phase.

Then mark the phase. `ticket.sh` checks the evidence itself and refuses `testing done` when `gates.json` is missing, stale or FAIL:
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing done --note "overall=<PASS|PASS_WITH_GAPS>"`
- or, if the overall result is FAIL: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage testing failed --note "<what failed>"`

## 4. STOP — phase checkpoint
Do not start the review. Reply with:
1. The acceptance-criteria coverage table from `ac-coverage.json` (AC, test file and name, type), then any other tests added.
2. The gate table, verbatim, plus the list of gates not executed.
3. **Next steps:**
   - fix code: `/mage:implement $0 <fix>`, then `/mage:test $0` again
   - more or different tests: `/mage:test $0 <feedback>`
   - to continue: `/mage:review $0`
