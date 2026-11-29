# Adoption & rollout guide

## Phase 0 — Prepare (week 1–2)
- The repo lives at [github.com/Radicleinc/magento-workflow](https://github.com/Radicleinc/magento-workflow); `managed/` and the
  project settings template already point at it. Set the owner email in `.claude-plugin/marketplace.json`, and keep branch
  `release/1.x` (the ref projects install from) in step with tagged releases.
- Add CI: `.github/workflows/validate.yml` (included) runs the test suite and plugin validation.
- Security review of this repo (hooks, deny lists) and legal check of client contracts for AI usage.
- IT ensures `jq` ≥ 1.6 on developer machines (macOS 15+ ships it; otherwise brew/apt/winget) alongside managed settings.
- Pick 2 pilot projects: one Adobe Commerce Cloud + Hyvä, one Open Source + Luma/other infra; 2–3 volunteer developers each.

## Phase 1 — Pilot (week 3–6)
- IT deploys managed settings to pilot machines only.
- Onboard pilots (`docs/onboarding.md`); run 5–10 real tickets each, covering at least: bug fix, feature, schema change, API change.
- Weekly 30-min retro: guard false positives, missing standards, friction (phase-command refusals, spec-lock restarts, gate gaps), token/latency cost.
- Success criteria: no secret exposure; ≥ 80% tickets complete through PR prep; reviewers rate AI PR descriptions useful;
  no increase in post-merge defects.

## Phase 2 — Harden (week 7–8)
- Fix pilot findings; release 1.1.0.
- Write project-specific review rules for pilot projects; capture recurring patterns into `magento-standards` references.
- Train "workflow champions" (one per team).

## Phase 3 — Staged rollout (week 9–16)
- Deploy managed settings to all Magento developers.
- Onboard projects in waves of 3–5, champion-led; each project must pass the onboarding exit criteria.
- Make `/mage:review` mandatory before PRs on all onboarded projects (lightweight entry point even for hand-written code).

## Phase 4 — Operate & improve (ongoing)
- Monthly governance checks (governance.md §5) and metrics review.
- Quarterly standards review: Magento/Adobe release changes (PHP versions, deprecations, GraphQL/REST changes, Hyvä updates).
- Encourage project skills/agents for repeated project tasks (e.g. ERP message debugging) and promote general ones to the company plugin.

## Communication checklist
- Why: consistency, quality, speed — not replacing developer judgement; developers remain authors and accountable.
- What changes for developers: commands only (no phase work from normal prompts), `/mage:implement` approves the spec, a test per acceptance criterion, evidence-based PRs.
- What never changes: no AI merges/deploys/production access; human review of every PR.
- Where to get help: champions channel, standards repo issues.

## Risks during rollout
| Risk | Mitigation |
|---|---|
| Developers bypass the workflow (plain prompts) | guards still apply via plugin + managed settings; make `/mage:review` part of definition of done |
| Too many guard prompts → "approve all" fatigue | tune `ask` patterns using pilot data; keep deny list small and meaningful |
| Projects without working tests | PASS_WITH_GAPS visibility; tickets to fix test infrastructure; required gates once fixed |
| Token cost | ~1k tokens always-on plugin overhead + SessionStart context; phases run only on demand, so small tasks can use just `/mage:review` or `/mage:test` |
| Standards drift between projects | tighten-only policy, central releases, monthly checks |
