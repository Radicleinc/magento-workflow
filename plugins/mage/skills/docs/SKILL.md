---
name: docs
description: Phase 7 of the Magento workflow - update module README, API, configuration, deployment, troubleshooting docs and ADRs where the change warrants it; skips trivial changes.
argument-hint: <TICKET-KEY> [feedback]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *)
---

# Phase 7 — Documentation for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0` first.
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require docs`. If it fails, show the message and stop (for a spec change after
`/mage:implement` started, the flow restarts from `/mage:implement $0`).

Decide first whether documentation is needed. Skip it, and say so, for:
- typo fixes;
- internal refactors with no behaviour change;
- test-only changes;
- small bug fixes with no config, API or ops impact (`docs.skip_for_trivial`).

Otherwise update only what the change affects:

| Change | Document |
|---|---|
| New or changed module behaviour | `app/code/<Vendor>/<Module>/README.md` (purpose, config paths, events, extension points) |
| REST endpoint or service contract | Module README API section: route, method, ACL, request/response example, errors |
| GraphQL | Schema excerpt, example query, auth requirements |
| Admin configuration | Path, scope, default, effect |
| Deployment / ops | Project deployment doc: setup:upgrade, reindex, cron/consumers, env vars, Cloud config |
| Integration | Data flow, auth method (no secrets), retries/timeouts, failure handling, monitoring |
| Architectural decision | Promote `.ai-workflow/$0/adr-draft.md` into `docs.adr_dir` after the human agrees |
| Known failure modes | Troubleshooting: symptom → cause → fix |

Do not commit yet: the commit comes after the phase is marked (see "Mark the phase, then commit").

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/docs.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `docs` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## Mark the phase, then commit
1. Mark the phase with `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage docs done`, or `skipped --note "trivial change"`.
   This writes the final state into the spec, so it comes first.
2. Propose **one** commit (`docs($0): …`) with the documentation files written in this phase and, when `spec.commit` is true,
   `specs/$0.md` in its final state. Add files by path; never `git add -A`. Wait for the developer's OK, then commit.
   With docs skipped and `spec.commit` = true the commit holds only the spec; with `spec.commit` = false and docs skipped there is nothing to commit.
3. `git status --short` must no longer list those files. If the branch was already pushed, say that this commit still has to be pushed.

## STOP — phase checkpoint
List the files updated, or the reason documentation was skipped, and the commit created (or why there is none).
The ticket is complete. `/mage:status $0` shows the final state.
