# Company engineering standards (Layer A — all Magento projects)

## General development
- Read before writing: understand the module, its neighbours and existing patterns; reuse; match local style.
- Small, reviewable changes (target < 400 changed lines per PR excluding generated/test fixtures). Split otherwise.
- No speculative abstraction; no dead code; no commented-out code; no TODO without a ticket key.
- Strict typing in new code when the project uses PHP ≥ 7.4 and `strict_types` (follow project config `code.strict_types`).
- Configuration over hardcoding: store-scoped values in `system.xml`/`config.xml`, never magic constants for business rules.
- Multi-store aware: consider website/store scope, currency, locale, and translation (`__()` for user-facing strings; `i18n/*.csv`).
- Logging: PSR-3, meaningful context arrays, no PII/secrets; custom log files via virtualType handler only when justified.

## Git & branching
- Branch: `{type}/{TICKET}-{short-slug}`; types: feature, bugfix, hotfix, chore, security, perf. Never commit directly to protected branches.
- Commits: Conventional Commits — `type(scope): summary` (scope = module, e.g. `feat(Acme_Loyalty): add points expiry cron`), body explains *why*, footer `Refs: TICKET`.
- One logical change per commit; no "wip" commits in PRs (squash locally if needed); never rewrite shared history; never force-push.
- `.gitignore` must exclude: `app/etc/env.php`, `auth.json`, `.env`, `generated/`, `var/`, `pub/static/`, `pub/media/` (except placeholders), `vendor/` (unless the project vendors deliberately — check project config), `.ai-workflow/`.
- PRs: description per company template; link ticket; test evidence; at least one human approval; CI green; author never merges own high-risk PR without second reviewer.

## Code review standards (human and AI)
- Reviewers check correctness, security, performance, BC, tests, scope, readability — in that order.
- Severity scale (shared with AI reviewers): Critical / High / Medium / Low / Informational (definitions in the reviewer agents).
- Critical/High block merge until fixed or explicitly accepted by a named human with justification recorded in the PR.

## Testing requirements
- Every bug fix: a test reproducing the bug (unit where possible).
- Every new public method on a service/model with logic: unit tests for happy path + failure modes.
- Schema/patches/repositories: integration tests where the project can run them; otherwise documented manual verification.
- API changes: api-functional or documented curl/GraphQL checks including auth failure cases.
- Evidence must come from executed commands (`run-gates.sh`); "not run" is acceptable when stated honestly, "passed" without running is a policy violation.

## Documentation standards
- Module README for any custom module with configuration, APIs, cron/consumers, or integration behaviour.
- ADR for decisions that change architecture, add a dependency/integration, or break BC (`docs/adr/NNNN-title.md`).
- Deployment notes in the PR for anything beyond a standard deploy.
- No docs for trivial changes; prefer updating an existing doc to creating a new one.

## AI usage
- Claude Code is used through the company `mage` plugin with managed settings; personal bypass modes are disabled.
- AI may: analyse, plan, implement, test, review, and draft PRs/docs, each only inside the phase command the developer typed.
  AI may not: start a phase from a normal prompt, change the spec after implementation started, merge, deploy,
  access production, read secrets, or send client data to unapproved services.
- The developer who runs the session owns the result: they review every diff before committing and are accountable as if they wrote it.
- Client policy wins: if a client forbids or restricts AI usage or external processing, the project config sets `data_policy` and
  `client_ai_policy_doc`, and the project lead confirms compliance at onboarding. If unsure, do not use AI on that codebase.
- Never paste client code into consumer AI tools outside the approved setup.

## Approval & human intervention (required)
| Situation | Who | How |
|---|---|---|
| Spec approval (every ticket) | Developer (high risk: after tech-lead review of the spec) | Running `/mage:implement KEY` locks the spec (hash-bound); a later spec change stops the flow |
| Starting any phase | Developer | Typing the `/mage:` command; a normal prompt cannot start a phase |
| Destructive DB command, `composer` dependency change, config:set, push | Developer in session | Permission prompt ("ask") |
| Accepting a Critical/High finding as risk | Tech lead | Recorded in review.md + PR |
| Production deploy, merge, infra change | Humans only | Release process; AI blocked |
| Changes to workflow config (`.claude/*`, CLAUDE.md) | Project lead | PR review + permission prompt |
