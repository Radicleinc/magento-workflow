---
name: implement
description: Phase 2 of the Magento workflow - running it approves and locks the spec; implements the plan (all steps or the given step numbers) via the magento-developer agent, then stops for developer review.
argument-hint: <TICKET-KEY> [step numbers, e.g. 1-3] [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *)
---

# Phase 2 — Implementation for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- Read `specs/$0.md`: section 3 (decisions), section 4 (the plan; ticked steps are already done) and the Progress log.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require implementation`. This checks that the developer typed this command and that the spec phase is done. If it fails, show the message and stop. Do not attempt edits; the hooks would block them anyway.
- Confirm you are on a feature branch, not a protected one. If you are on a protected branch, propose a name per `git.branch_pattern` and create it once the developer agrees. (`/mage:spec` normally created it.)
- If there are unrelated uncommitted changes, ask before continuing.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation in_progress`. The developer running this command is their
  approval of the spec: this call records the spec lock (`.ai-workflow/$0/spec-lock.json`, the SHA of the spec's requirement,
  analysis, decisions and plan). From now on, any change to those sections stops the flow: code edits are blocked and
  `/mage:test`, `/mage:review`, `/mage:pr` and `/mage:docs` refuse until `/mage:implement $0` is run again.
- Do not edit `specs/$0.md` yourself in this phase, except to tick finished steps.

## 2. Delegate to the `mage:magento-developer` agent
Pass it:
- the spec path `specs/$0.md` and the steps to do (the given numbers, otherwise all unticked steps in section 4);
- the project facts (PHP version, frontend, exec prefix, conventions, strict_types);
- the references dir `${CLAUDE_PLUGIN_ROOT}/skills/magento-standards/references/`;
- any developer feedback from the arguments.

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
- If DI or constructors changed, run the configured `di_compile` command through the exec prefix. Report the real result, or "NOT RUN: <reason>".
- If all steps are done: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation done --note "<n> files"`.
  If only some steps were done: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage implementation in_progress --note "steps <done> of <total>; next: <step>"`, so the next session or developer knows where to continue.

## 4. STOP — phase checkpoint
Do not write tests or run the review. Reply with:
1. **Summary:** steps completed, files changed (`git diff --stat`), commands run with their exit codes.
2. **Please review:** the diff (`git diff`), especially anything outside the plan. Don't commit yet; commits happen in `/mage:pr`.
3. **Next steps:**
   - more steps or fixes: `/mage:implement $0 <steps or feedback>`
   - to continue: `/mage:test $0`

Never claim that tests pass in this phase.
