---
name: status
description: Show the Magento AI workflow status - active ticket, phase progress from specs/<KEY>.md, local evidence, spec-lock state, config validity and the next command to run. Use with a KEY to resume a ticket on a new machine or after a handover.
argument-hint: "[TICKET-KEY]"
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/mage-config.sh *)
disallowed-tools: Edit Write MultiEdit NotebookEdit
---

Run these and show their output:

1. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh status $ARGUMENTS`
2. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/mage-config.sh validate`
3. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh timing $ARGUMENTS` (where the time went: runs and active minutes per phase, seconds per gate)

Then state the next command exactly as `ticket.sh status` prints it. If the `spec:` line says the spec changed after
`/mage:implement` started, say the flow is stopped and the next command is `/mage:implement <KEY>`.
If a phase is `stale` (an earlier phase was re-run after it), explain that it must be run again.
If a "verify needed" line is shown, the slow tests and gates named there run in `/mage:verify <KEY>` after the review. If `verify` is
`skipped`, nothing was deferred and it is not needed.
If the ticket is not active on this machine (a handover or a fresh clone), say that its next phase command makes it active and resumes
from `specs/<KEY>.md`. Local evidence (gate results, reviews, spec lock) is not in git, so on a new machine `/mage:implement` must be run
again (it re-locks the spec), followed by `/mage:test`, `/mage:review` and (when something is deferred) `/mage:verify` before `/mage:pr`.
Do not run any phase yourself.
