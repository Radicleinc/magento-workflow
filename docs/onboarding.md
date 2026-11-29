# Project onboarding

Goal: a Magento repository adopts the workflow in under an hour, without any change to application code.

## Prerequisites
- Project lead (or delegate) with authority to commit `.claude/` files.
- Client approval for AI-assisted development on this codebase (check contract / client AI policy) — record the document in `data_policy.client_ai_policy_doc`.
- Claude Code with managed settings installed; `bash` + `jq` ≥ 1.6 + `git` on the host (`bash <plugin>/scripts/check-deps.sh`). No Python/PHP needed on the host.

## Steps
1. `claude` in the repo root → `/plugin install mage@company-engineering-v1` (first time only; afterwards `.claude/settings.json` does it).
2. `/mage:onboard --check-only` — review what was detected:
   - Magento edition/version, PHP, frontend (Luma/Hyvä/PWA/headless), services (search/cache/queue/DB), Warden/DDEV/docker/native,
   - custom modules + vendor namespaces, themes, third-party modules,
   - test tooling (PHPUnit unit/integration configs, api-functional, phpcs + Magento2 standard, phpstan, MFTF, Playwright/Cypress),
   - CI provider and deployment style (Adobe Commerce Cloud / Deployer / Capistrano / custom),
   - conventions (strict_types %, constructor promotion %, phpcs ruleset), commit style, Jira key from git history.
3. Answer the TODO questions (client, compliance, deployment approvals, business rules worth stating).
4. `/mage:onboard` — writes (only if missing): `.claude/magento-workflow.json`, `.claude/settings.json`, `CLAUDE.md` template,
   `.claude/magento-workflow.local.json.example`, `.gitignore` entries. Existing files are never overwritten; for an existing
   CLAUDE.md Claude proposes a short section to append.
5. Validation runs inside `/mage:onboard` (0 errors required); `/mage:status` shows it again any time. No script needs to be run by hand.
   Browser testing: `/mage:onboard` confirms the Playwright/Cypress setup it finds, or offers to install Playwright (recommended) or Cypress after your OK.
6. Review the generated files in a PR (they are configuration — reviewed like code). Merge.
7. Brief the team (15 min): workflow-guide.md, phases only by command, `/mage:implement` = spec approval, where artifacts live.

## Typical gaps found and what to do
| Gap | Action |
|---|---|
| `magento/magento-coding-standard` not installed | add to require-dev (separate ticket); until then phpcs gate is SKIPPED (disclosed in PRs) |
| No unit test setup / tests don't run | ticket to fix `dev/tests/unit/phpunit.xml.dist`; consider `quality_gates.required: ["unit"]` once green |
| Integration tests without DB config | document in `testing.notes`; enable `integration` gate later |
| PHP/Magento out of Adobe support | note in `CLAUDE.md`; architect plans with version constraints; flag to account lead |
| Secrets committed in repo | stop; rotate with client; purge history per security process before enabling AI |
| Existing `.cursorrules` / `AGENTS.md` | fold relevant rules into CLAUDE.md or `docs/ai/review-rules.md` |
| Client forbids external web access | `data_policy.web_access: "deny"` + deny `WebFetch`/`WebSearch` in `.claude/settings.json` (validator checks this) |

## Exit criteria
- `mage-config.sh validate` passes; `/mage:status` works for a developer other than the onboarder.
- One small real ticket completed end-to-end with the workflow and retro notes captured.
