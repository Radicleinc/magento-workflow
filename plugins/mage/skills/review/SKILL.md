---
name: review
description: Phase 4 of the Magento workflow - three independent read-only reviews of the captured diff (spec conformance, Magento code quality, security) with Critical/High/Medium/Low/Informational findings, then stop for developer triage.
argument-hint: <TICKET-KEY> [notes for reviewers]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/classify-risk.sh *)
disallowed-tools: Edit MultiEdit NotebookEdit
---

# Phase 4 — Review for `$0`

Arguments: `$ARGUMENTS`. Run **this phase only**.

## 1. Preconditions
- If `.ai-workflow/current` is not `$0`, run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0`. It resumes from the committed `specs/$0.md`.
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh require review`. If it fails, show the message and stop (not typed by the developer,
  earlier phase missing, or the spec changed after `/mage:implement` started; then the flow restarts from `/mage:implement $0`).
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage review in_progress`
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh capture-diff`. The reviewers are read-only and only see the captured files:
  `diff.patch`, `changed-files.txt` and `unplanned-files.txt` (changed files the spec's plan doesn't list).
  Working-tree files that are not part of this change (a local `app/etc/config.php` edit, generated files, scratch files) are
  left out of the capture and listed in `local-only-files.txt`. They are not reviewed and are never a finding. Name them once in
  the checkpoint as information; if one of them does belong to the ticket, the developer stages it (`git add <file>`) or adds it
  to the plan, and runs `/mage:test $0` and `/mage:review $0` again.

## 2. Run the three reviewers in parallel
None of them sees the others' output.
- **`mage:diff-reviewer`** (spec conformance): give it `specs/$0.md`, `diff.patch`, `changed-files.txt`, `unplanned-files.txt`,
  `test-results.md`, `ac-coverage.json`, and the previous `diff-review.md` if any (say "re-review"). It checks that every change traces to the spec and
  looks for invented requirements, scope creep, hidden behaviour changes, missing work and test theater.
  Tell it that gates marked `DEFERRED` and criteria marked `deferred` are not gaps: the slow tests (browser, integration, API) run in
  `/mage:verify` after this review. It should judge whether each deferral is justified (the criterion really needs a slow test) and
  flag a criterion deferred to a browser test that a unit test could prove.
- **`mage:magento-code-reviewer`**: give it `diff.patch`, `changed-files.txt`, `specs/$0.md` (acceptance criteria, decisions, plan), `test-results.md`, the references dir `${CLAUDE_PLUGIN_ROOT}/skills/magento-standards/references/`, the project facts, and every file in `extensions.review_rules`. If a previous `review.md` exists, include it and say "re-review".
- **`mage:security-reviewer`**: give it the diff, the changed files, `references/security.md`, the project's `compliance` and data policy, and the previous `security-review.md` if any.
  - If `review.security_review` is `on_risk`, run it only when `classify-risk.sh diff` returns medium or high, or when the diff touches controllers, webapi/graphql, templates, payment/checkout, customer data or uploads.

Save the outputs verbatim to `.ai-workflow/$0/diff-review.md`, `.ai-workflow/$0/review.md` and `.ai-workflow/$0/security-review.md`.
Never edit severities or statuses yourself.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/review.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `review` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 3. Finish
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage review done --note "DR: <counts>; CR: <counts>; SEC: <counts>"` (refused unless all three review files exist)

## 4. STOP — phase checkpoint
Do not fix anything in this phase. Reply with:
1. The three verdicts, the diff-reviewer's AC coverage table, and one findings table (id, severity, title, file:line).
2. **Triage options for the developer:**
   - Open critical or high findings block the PR. Fix them with `/mage:implement $0 fix DR-1, CR-1, SEC-2`, then `/mage:test $0` and `/mage:review $0` (a re-review verifies the fixes).
   - Alternatively, a **human** may mark a finding `accepted-risk` (with a justification naming the person) or `false-positive`. When they tell you to, record it in the finding's JSON and note who decided.
   - Scope findings (DR) have two legitimate fixes: remove the unplanned change, or, if it is really needed, update the spec
     with `/mage:spec $0 <why>`; the flow then restarts from `/mage:implement $0`, as intended.
   - Medium and low findings: fix them if cheap and in scope, otherwise add them to the spec's **Pending** section as follow-ups.
3. **Next steps:** once no open blocking findings remain: `/mage:verify $0` (runs the deferred slow tests and gates once), then
   `/mage:pr $0`. If `ticket.sh status` shows nothing was deferred, verify is skipped and the next step is `/mage:pr $0`.
