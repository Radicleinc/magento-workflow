---
name: implement
description: Phase 2 of the Magento workflow - running it approves and locks the spec; implements the plan (all steps or the given step numbers) with its unit tests via the magento-developer agent, runs the fast check, then stops for developer review.
argument-hint: <TICKET-KEY> [step numbers, e.g. 1-3] [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh *)
---

# Phase 2 — Implementation for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- Read `specs/$0.md`: section 3 (decisions), section 4 (the plan; ticked steps are already done) and the Progress log.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require implementation`. This checks that the developer typed this command and that the spec phase is done. If it fails, show the message and stop. Do not attempt edits; the hooks would block them anyway.
- Confirm you are on a feature branch, not a protected one. If you are on a protected branch, propose a name per `git.branch_pattern` and create it once the developer agrees. (`/mage:spec` normally created it.)
- Unrelated uncommitted files in the working tree are fine: leave them alone (do not stash, revert or tidy them). The gates and
  reviewers only look at the files of this ticket and list the others as "local files not part of this change". Ask only when one
  of them is a file the plan is about to edit.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation in_progress`. The developer running this command is their
  approval of the spec: this call records the spec lock (`.ai-workflow/$0/spec-lock.json`, the SHA of the spec's requirement,
  analysis, decisions and plan). From now on, any change to those sections stops the flow: code edits are blocked and
  `/mage:test`, `/mage:review`, `/mage:pr` and `/mage:docs` refuse until `/mage:implement $0` is run again.
- Do not edit `specs/$0.md` yourself in this phase, except to tick finished steps.

## 2. Delegate to the `mage:magento-developer` agent
Pass it:
- the spec path `specs/$0.md` and the steps to do (the given numbers, otherwise all unticked steps in section 4);
- the project facts (PHP version, frontend, exec prefix, conventions, strict_types);
- the references dir `${CLAUDE_PLUGIN_ROOT}/skills/magento-standards/references/`, the plugin root and the effective `testing.commands`;
- the acceptance criteria from section 1 (the agent names them in the unit tests it writes);
- any developer feedback from the arguments.

The agent writes the **unit tests with the code** (it has the context; a separate cold start in `/mage:test` costs more) and ends with
the fast check `bash ${CLAUDE_PLUGIN_ROOT}/scripts/run-gates.sh --tier fast --no-evidence`: static gates, unit tests and, when DI
changed, the build. It fixes what the check reports in lines it added. Browser, integration and API tests are not written here.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/implement.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `implement` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 3. Check the result
- If the report contains a **Plan deviation**, stop and present it. The plan must be revised with `/mage:spec $0 <feedback>`; the flow then restarts from `/mage:implement $0`.
- If `ticket.sh` or a hook says **STOP: the spec changed after /mage:implement started**, stop at once. Show the message and tell the
  developer to review the spec change and run `/mage:implement $0` again. Do not try to restore the spec yourself.
- `git status --short`: every changed file must be in the spec's "Files likely to change" list or explained.
- Tick each finished step in section 4 (`- [ ]` → `- [x]`). Ticking does not count as a spec change. Change nothing else in the spec.
- Post-edit hook failures must be fixed before you finish.
- Show the result of the agent's fast check (`run-gates.sh --tier fast --no-evidence`), or "NOT RUN: <reason>". If it was not run, run it now.
  A gate that fails on this change's own lines is fixed in this phase. The check is not evidence: `/mage:test` records the evidence.
- Save the agent's hand-off notes for the test engineer to `.ai-workflow/$0/test-handoff.md` (criteria without a unit test, which
  need a browser / integration / API test, the user flows and the test data). `/mage:test` and `/mage:verify` read it.
- If all steps are done: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation done --note "<n> files"`.
  If only some steps were done: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation in_progress --note "steps <done> of <total>; next: <step>"`, so the next session or developer knows where to continue.

## 4. STOP — phase checkpoint
Do not complete the test coverage or run the review. Reply with:
1. **Summary:** steps completed, files changed (`git diff --stat`), unit tests written, the fast check's result, commands run with their exit codes.
2. **Please review:** the diff (`git diff`), especially anything outside the plan. Don't commit yet; commits happen in `/mage:pr`.
3. **Next steps:**
   - more steps or fixes: `/mage:implement $0 <steps or feedback>`
   - to continue: `/mage:test $0`

Report the fast check as a check, not as test evidence: the evidence is recorded by `/mage:test`.
