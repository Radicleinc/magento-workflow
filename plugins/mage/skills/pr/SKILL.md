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
- The `info:` lines say three things this phase must follow: which **local files are not part of this change** (never commit
  them with it), whether the **spec is committed** (`spec.commit`), and whether a **draft PR can be created from here**
  (`gh` installed and logged in on a GitHub remote) or the description is printed for the developer to paste.

`bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage pr in_progress`

## 2. QA handoff in the spec
Fill section 6 of `specs/$0.md` from the final diff and the acceptance criteria:
- **Summary of changes for testing**: what changed for shoppers, admins or integrations, where to see it, and which configuration enables it. Product terms only, no class names.
- **Suggested QA scenarios**: one Gherkin scenario per acceptance criterion, including the negative ones. Mark scenarios that the gates already cover automatically.
Make sure section 5 (Pending) lists every deferred finding and follow-up.

## 3. PR description
Write `.ai-workflow/$0/pr.md` from `${CLAUDE_PLUGIN_ROOT}/templates/artifacts/pr-body.md`:
- Copy the test table **verbatim** from `test-results.md` (with its timestamp/commit line) and list the gates that were not executed.
  Test gates ran the tests of this change, not whole suites: say that full regression suites are left to CI.
- Include the acceptance-criteria → test table from `ac-coverage.json`, the three review verdicts (diff/spec conformance, code, security), the AC coverage from `diff-review.md`, any unplanned
  files from the preflight warning, and the finding counts. Call out accepted-risk items for human sign-off.
- Take the business requirement from section 1 of `specs/$0.md`, key decisions from section 3, migrations, deployment steps,
  rollback and risks from section 4, follow-ups from section 5, and the QA summary and scenarios from section 6.
- With `spec.commit` = true, link the spec file in the PR. With `spec.commit` = false the spec is not in the repository, so the PR
  description carries its content: the acceptance criteria, the decisions and the plan summary in full, not as a link.

## 4. Propose the commits (do not commit yet)
- The branch must match `git.branch_pattern`.
- Propose logical commits in the format set by `git.commit_convention`: `feat(Module): summary`, a body explaining why, and `Refs: $0`.
- The commits hold **only the files of this change** (`changed_files` in `.ai-workflow/$0/preflight.json`). Add files by path;
  never `git add -A`, `git add .` or `git commit -a`. Show the preflight's "local files not part of this change" list under the
  proposal, so the developer sees what is left out. If the developer wants one of them in, they say so.
- `spec.commit` = true: `specs/$0.md` goes into the last commit; it is the ticket's record and travels with the PR.
  `spec.commit` = false: leave the spec out of every commit.
- Never use `--no-verify`. Never commit `.ai-workflow/` (unless `audit.commit_artifacts`) or secrets.
- Show the list and **wait for the developer's OK**.

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/pr.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `pr` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 5. Mark the phase, then commit
The order matters: marking the phase writes the state table and the progress log in the spec. Doing it **before** the commit
means the commit holds the spec's final state and the working tree is clean afterwards.
1. After the developer's OK on the commits: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage pr done --note "prepared"`.
   `ticket.sh` re-runs the preflight and refuses `pr done` unless it is READY. If it refuses, report the blockers; do not commit
   and do not retry with another status.
2. Create the commits as proposed (the spec, when it is committed, in the last one).
3. `git status --short`: none of the files of this change, and not the spec, may still be listed. If one is, commit it now.

## 6. Optional: create a draft PR
Only if `--create-draft` was passed or the developer asks:
- push the feature branch (the hook asks for confirmation);
- when the preflight said `gh` is usable: `gh pr create --draft --title "<title>" --body-file .ai-workflow/$0/pr.md`;
- otherwise (`gh` missing or not logged in, or the host is not GitHub): do not try to install anything. Print the title, say where
  `pr.md` is, and give the page where the developer opens the PR (for GitHub: `https://github.com/<owner>/<repo>/compare/<branch>?expand=1`).

Never merge, approve or enable auto-merge.

## 7. STOP — phase checkpoint
Reply with:
- the preflight result;
- the commits created, and the local files that were left out;
- the location of `pr.md` (or the PR link);
- what the human reviewer should focus on;
- the next step: `/mage:docs $0` (or say it isn't needed for trivial changes).
