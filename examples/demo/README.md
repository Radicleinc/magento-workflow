# End-to-end demo — ticket ACME-142, phase by phase

`run_demo.sh` onboards the sample project, then walks through the phases the way a developer would: one command
per phase, with a checkpoint after each. It also runs the review fix loop. It takes a few seconds and needs `bash`, `jq`,
`git` and `php` (lint and the smoke gate).

```
bash examples/demo/run_demo.sh [/tmp/mage-demo]
```
- Last run's output: [TRANSCRIPT.md](TRANSCRIPT.md).
- The ticket's spec (source of truth, committed with the branch): [output/ACME-142.spec.md](output/ACME-142.spec.md).
- Local evidence (gitignored in a real project): [output/ai-workflow/ACME-142](output/ai-workflow/ACME-142).

**Ticket:** VIP customer groups earn a configurable points multiplier. A per-order cap applies after the multiplier.

## Real vs simulated

| Part | How it ran |
|---|---|
| Dependency check, discovery, `--apply`, config validation, session summary | **Executed live** (bash + jq scripts) |
| Phase gates (`ticket.sh require`), stale marking, hook decisions | **Executed live** |
| Risk classification, quality gates (php -l, XML, secret scan, forbidden patterns, project smoke gate), stale-evidence detection, PR preflight, commits | **Executed live** |
| PHPUnit, phpcs, phpstan | **Not executable here.** `vendor/` can't be installed in the sandbox. They are reported as `ERROR`, the overall result is `PASS_WITH_GAPS`, and the gap is disclosed in the PR |
| `setup:di:compile`, browser tests | **Not run.** `bin/magento` is a stub, and the sample has no Playwright suite |
| Spec content (requirement, analysis, decisions, plan), code, tests, reviews, PR prose | **AI-authored** during the build, following the phase skills, and replayed from `artifacts/` |
| Developer typing each phase command | **Simulated.** The script feeds the `UserPromptExpansion` hook the event Claude Code sends when a person types `/mage:<phase>`; the hook writes the phase grant |

## What it shows
1. `/mage:spec` creates `specs/ACME-142.md`. A blocking question holds back the plan and the phase stays `in_progress`. A normal prompt asking Claude to implement is refused: `ticket.sh` has no `/mage:implement` grant, and both the Edit and a `sed -i` on the code are denied.
2. A new session (lost context) is shown the spec's state table and told to read the spec first.
3. The second `/mage:spec` pass records the answer in the spec's Decisions table, writes the plan, and the spec is committed.
4. Claude ends the spec phase with "the spec is ready; review it and, if you approve it, run `/mage:implement ACME-142`". There is no approval script. Attempts to forge the phase grant or the spec lock are denied.
5. `/mage:implement` locks the spec (`spec-lock.json`). The implementation passes the post-edit checks.
5b. The developer edits an acceptance criterion by hand and types `/mage:test`: the phase refuses with "the spec changed after /mage:implement started … run /mage:implement ACME-142 to start again".
5c. `/mage:test` first checks the environment (`test-readiness.sh`), then runs the fast gates (`run-gates.sh --tier fast`). It cannot be marked done until `ac-coverage.json` maps every acceptance criterion to a test that names it (AC6 is a justified manual check). The gates come out PASS_WITH_GAPS.
5d. This ticket triggers no slow gate and defers no criterion, so `ticket.sh` marks `/mage:verify` as skipped after the review. A ticket with storefront criteria would defer them and run the browser tests once in `/mage:verify`.
6. The three reviewers run on the captured diff (no unplanned files). The diff-reviewer's AC coverage table shows AC3
   (cap after the multiplier) is **missing** and **untested** (DR-1, DR-2). The code reviewer independently flags the same defect. PR preflight is BLOCKED.
7. In the fix loop, re-opening implementation marks testing and review as `stale`, and preflight shows STALE evidence. The new smoke case fails against the old code, the gates are re-run, the re-review marks the findings `fixed`, and preflight is READY.
8. `/mage:pr` writes the QA handoff (summary for testing + Gherkin scenarios) and the Pending follow-ups into the spec. The spec
   lock still holds because those sections are outside the locked part of the spec. `pr.md` publishes them.
8. The phase is marked done first, then two commits are made by path after the developer's OK (the last one holds the spec's final state, so the working tree is clean). `--no-verify` is denied, `git push` asks for confirmation, and merge is denied. `pr.md` carries the verbatim gate table.
