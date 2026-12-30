---
name: pr
description: Phase 6 of the Magento workflow - deterministic PR preflight, branch check, conventional commits (with confirmation) and a complete PR description with verbatim test evidence; optional draft PR. Never merges.
argument-hint: <TICKET-KEY> [--create-draft]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/pr-preflight.sh *)
---

# Phase 6 — Pull request preparation for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

## 1. Preflight (deterministic go/no-go)
If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0` first.
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/pr-preflight.sh`
- **BLOCKED** → show the blockers and the command that fixes each one, then STOP. For example:
  - stale evidence → `/mage:test $0`
  - open findings → `/mage:implement $0 …`, then test and review again
  - spec changed after implementation started, or implementation not started → `/mage:implement $0` (the flow restarts there)
  - acceptance criteria without tests → `/mage:test $0`
  - gates or tests still deferred to after review → `/mage:verify $0`
  - change exceeds the plan's risk, or high-risk files outside the plan → update the spec's plan (`/mage:spec $0`), then restart from `/mage:implement $0`
- **READY** → continue, and carry every WARNING into the PR description.

`bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage pr in_progress`

## 2. QA handoff in the spec
Fill section 6 of `specs/$0.md` from the final diff and the acceptance criteria:
- **Summary of changes for testing**: what changed for shoppers, admins or integrations, where to see it, and which configuration enables it. Product terms only, no class names.
- **Suggested QA scenarios**: one Gherkin scenario per acceptance criterion, including the negative ones. Mark scenarios that the gates already cover automatically.
Make sure section 5 (Pending) lists every deferred finding and follow-up. The spec is committed with the code in the next step.

## 3. Branch and commits
- The branch must match `git.branch_pattern`.
- Propose logical commits in the format set by `git.commit_convention`: `feat(Module): summary`, a body explaining why, and `Refs: $0`. Show the list and **wait for the developer's OK** before committing.
- Include `specs/$0.md` in the commits: it is the ticket's record and travels with the PR.
- Never use `--no-verify`. Never commit `.ai-workflow/` (unless `audit.commit_artifacts`) or secrets.

## 4. PR description
Write `.ai-workflow/$0/pr.md` from `${CLAUDE_PLUGIN_ROOT}/templates/artifacts/pr-body.md`:
- Copy the test table **verbatim** from `test-results.md` (with its timestamp/commit line) and list the gates that were not executed.
  Test gates ran the tests of this change, not whole suites: say that full regression suites are left to CI.
- Include the acceptance-criteria → test table from `ac-coverage.json`, the three review verdicts (diff/spec conformance, code, security), the AC coverage from `diff-review.md`, any unplanned
  files from the preflight warning, and the finding counts. Call out accepted-risk items for human sign-off.
- Take the business requirement from section 1 of `specs/$0.md`, key decisions from section 3, migrations, deployment steps,
  rollback and risks from section 4, follow-ups from section 5, and the QA summary and scenarios from section 6. Link the spec file in the PR.

## 5. Optional: create a draft PR
Only if `--create-draft` was passed or the developer asks:
- push the feature branch (the hook asks for confirmation);
- `gh pr create --draft --title "<title>" --body-file .ai-workflow/$0/pr.md`.

For non-GitHub hosts, print the title and body for the developer to paste. Never merge, approve or enable auto-merge.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/pr.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `pr` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## Mark the phase
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage pr done --note "<prepared | draft PR #n>"`
`ticket.sh` re-runs the preflight and refuses `pr done` unless it is READY. If it refuses, report the blockers; do not retry with another status.

## 6. STOP — phase checkpoint
Reply with:
- the preflight result;
- the commits created;
- the location of `pr.md` (or the PR link);
- what the human reviewer should focus on;
- the next step: `/mage:docs $0` (or say it isn't needed for trivial changes).
