# Configuration reference & extensibility

Files (resolution order, later wins subject to policy):
1. `plugins/mage/config/company-defaults.json` — company defaults + `policy` (only here).
2. `<project>/.claude/magento-workflow.json` — committed project config (schema: `plugins/mage/config/project-config.schema.json`; full example: `plugins/mage/templates/project/.claude/magento-workflow.example.json`).
3. `<project>/.claude/magento-workflow.local.json` — developer-local, gitignored; only `runtime` and `developer`.

Tools: `mage-config.sh resolve | validate [--json] | summary | get <dotted.path>`.

## Keys
| Key | Purpose | Policy |
|---|---|---|
| `workflow_version` | semver constraint for the plugin (`^1.0`) | warning on mismatch |
| `project.*` | name, client, description | free |
| `platform.edition` | magento-open-source / adobe-commerce / adobe-commerce-cloud / mage-os | enum |
| `platform.magento_version`, `php_version`, `frontend`, `search`, `cache`, `queue`, `database`, `full_page_cache` | facts the agents plan against | `frontend` enum |
| `runtime.exec_prefix` | prefix for PHP/Magento commands (`warden env exec -T php-fpm`, `ddev exec`, `""`) | free; local may override |
| `runtime.start_command` | how a developer starts the local environment (`warden env up`, `ddev start`). Printed by the readiness check; the workflow never runs it | free; local may override |
| `code.*` | vendor namespaces, custom module paths, themes, coding standard, strict_types, conventions doc | free |
| `modules.*`, `integrations[]`, `apis.*` | context for the spec and review | free |
| `testing.commands.<gate>` | `phpcs`, `phpstan`, `unit`, `integration`, `api_rest`, `api_graphql`, `di_compile`, `frontend`. In the `integration`, `api_*` and `frontend` commands, `{tests}` marks where the tests of the ticket's change go (`npx playwright test {tests}`); the `unit` command gets them appended | free |
| `testing.fixtures.setup` | command that creates the test data browser tests need (idempotent, local). Tests never edit the development database by hand | free |
| `ci.*`, `deployment.*`, `ticketing.*` | delivery context | `ticketing.system` enum |
| `business_rules[]`, `compliance[]` | injected into session summary / reviews | free |
| `stages.<spec|implementation|pr|docs>.enabled` | toggle optional stages | free |
| `spec.dir` | folder for per-ticket spec files (`<dir>/<KEY>.md`; default `specs`) | free |
| `spec.commit` | `true` (default): `/mage:pr` commits the spec with the change. `false`: the spec stays on the developer's machine and its content goes into the PR description | free |
| `spec.detail` | `auto` (default): short spec for a small, low-risk ticket, full template otherwise. `full`: always the full template | free |
| `workflow.change_set` | which working-tree files belong to a ticket. `ticket` (default): committed or staged files, files in the spec's plan, files a workflow session wrote for the ticket, and files in the same module or theme; the rest is reported as local only and never checked. `worktree`: every changed and untracked file | free |
| `stages.testing.enabled`, `stages.review.enabled`, `stages.verify.enabled` | always true (verify is skipped by the workflow when nothing was deferred to it) | **locked** |
| `workflow.enforce_phase_commands` | phases run only from typed `/mage:` commands (phase grant) | **locked** (true) |
| `workflow.test_paths[]` | test-file globs, writable in `/mage:implement`, `/mage:test` and `/mage:verify` | **superset** |
| `workflow.setup_paths[]` | tooling files (package.json, Playwright/Cypress config…) writable in `/mage:onboard` and `/mage:implement` | free |
| `testing.browser` | `{framework: playwright\|cypress\|none, base_url, test_dir, policy, decision, declined_reason}`, set by `/mage:onboard`. `policy`: `per_flow` (default, one browser test per user journey) or `per_criterion` | free |
| `risk.high_risk_paths`, `risk.high_risk_file_threshold` | classifier inputs | **superset** / **max** |
| `review.block_on_severity` | severities that block PR | **superset** (default critical, high) |
| `review.security_review` | `always` / `on_risk` | free |
| `extensions.review_rules[]` | project review rule files passed to reviewers | free |
| `quality_gates.required[]` | gates that must PASS/WARN | **superset** |
| `quality_gates.custom[]` | `{name, command, required, timeout, tier}` project validation scripts. `tier`: `fast` (default, runs in `/mage:test`) or `slow` (runs in `/mage:verify`) | free |
| `quality_gates.slow_gates[]` | gates that `/mage:test` defers and `/mage:verify` runs once after the review. Default `integration`, `api_rest`, `api_graphql`, `frontend`. Add `di_compile` where the build takes minutes | free |
| `quality_gates.scope.<gate>` | `change` (default): a test gate runs the tests of this change. `full`: the whole configured suite, for a project with no CI for it | free |
| `quality_gates.budgets.<gate>` | time limit in seconds. Defaults: phpcs/phpstan 900, unit 1800, di_compile 1800, frontend 1800, integration/api 3600. Over budget = `ERROR` | free |
| `quality_gates.triggers[]` | `{gate, level: required\|recommended, when: [globs], why}`; a gate becomes required when a changed **or deleted** file matches. Company triggers (below) cannot be removed | **superset** |
| `quality_gates.new_violations_only` | phpcs/phpstan block only on violations in added lines; existing ones are reported as debt | **locked** (true) |
| `quality_gates.exceptions[]` | `{gate, reason, approved_by, expires: YYYY-MM-DD}` waiver for a gate the project cannot run yet: reported as a disclosed, non-required gap. Never applies to FAIL. Expired = ignored; > 180 days = validator warning | free (project file; the hook asks before AI edits it) |
| `safety.protected_paths[]`, `safety.secret_files[]` | hook-enforced paths | **superset** |
| `safety.allow_*` | vendor/core edits, production ops, destructive DB | **locked** false |
| `git.base_branch`, `branch_pattern`, `branch_types`, `commit_convention` | git conventions | free |
| `git.protected_branches[]` | push denied | **superset** |
| `git.allow_auto_merge`, `git.allow_force_push` | | **locked** false |
| `data_policy.web_access`, `allowed_mcp_servers[]`, `client_ai_policy_doc` | data handling; cross-checked against `.claude/settings.json` and `.mcp.json` | free (validated) |
| `audit.dir`, `audit.commit_artifacts` | artifact location / commit | `audit.enabled` **locked** |
| `docs.adr_dir`, `docs.skip_for_trivial` | | free |
| `extensions.agents[]`, `extensions.skills[]` | declare project agents/skills | validated |
| `extensions.phase_skills` | phase (`spec`, `implement`, `test`, `review`, `pr`, `docs`) → project skills the phase runs, in order, before it is marked done. Default `{}` | free; validated (known phase, `.claude/skills/<name>/SKILL.md` exists, not a company skill name) |
| `developer.base_branch` (local only) | personal diff base | local |

## Extending a project
| Want to… | Do this | Rules |
|---|---|---|
| Disable an optional stage | `"stages": {"docs": {"enabled": false}}` | testing/review cannot be disabled |
| Add a project agent | `.claude/agents/<name>.md` + list in `extensions.agents` | name must not equal a company agent (validator error); company agents are namespaced `mage:*` |
| Add a project skill/command | `.claude/skills/<name>/SKILL.md` + list in `extensions.skills` | avoid company skill names (warning) |
| Add steps to a company phase | `.claude/mage/phases/<phase>.md` (see the README `/mage:onboard` puts there) | adds steps only; runs before the phase is marked done; Claude asks before editing these files; unknown file names warn |
| Run a project skill inside a phase | `.claude/skills/<name>/SKILL.md` + `"extensions": {"phase_skills": {"test": ["<name>"]}}` | unknown phase, missing skill or company skill name = validator error |
| Require a gate for some paths | `quality_gates.triggers += {gate, when: ["app/code/Acme/Checkout/**"], why}` | applies to changed and deleted files |
| Tool not installed yet | `quality_gates.exceptions += {gate, reason, approved_by, expires}` (tech lead, max ~90 days) | waiver shows in test-results.md and the PR |
| Track legacy violations | `scripts/baseline.sh capture` at onboarding, `baseline.sh report` later | `.claude/mage-baseline.json` |
| Add a validation script | `quality_gates.custom` entry; `"required": true` to block PRs on failure | executed by run-gates.sh with exec prefix if it starts with php/vendor/bin/bin/magento |
| Extend tests | add `testing.commands.integration` etc. (with `{tests}`); make them required when stable | |
| Run a whole suite locally | `"quality_gates": {"scope": {"integration": "full"}}` | default is this change's tests; CI runs the suite |
| Build takes minutes | `"quality_gates": {"slow_gates": ["integration", "api_rest", "api_graphql", "frontend", "di_compile"]}` | the build then runs once, in `/mage:verify` |
| A gate legitimately needs longer | `"quality_gates": {"budgets": {"frontend": 2700}}` | over budget is reported as ERROR (timeout) |
| Test data for browser tests | `"testing": {"fixtures": {"setup": "<command>"}}` | tests never edit the dev database by hand |
| Extra review rules | markdown file in repo + `extensions.review_rules` | passed to both reviewers |
| Tests in a non-standard folder | `"workflow": {"test_paths": ["qa/e2e/**"]}` | company globs stay |
| Protect sensitive code | `"safety": {"protected_paths": ["app/code/Vendor/Pricing/**"]}` | hook denies AI edits |
| Different ticketing | `ticketing.system`; enable approved MCP connector and list in `data_policy.allowed_mcp_servers` | |
| Different CI/CD | describe in `ci`/`deployment`; mirror CI QA commands in `testing.commands` | AI never triggers deployments |

## Conflict resolution
1. Managed settings > everything (Claude Code enforcement).
2. Company `policy` > project/local values (resolver enforces; violations reported as errors, company value used).
3. Project > company for free keys; local > project for `runtime`/`developer` only.
4. Instructions: company core rules (SessionStart) and stricter client requirements win over project CLAUDE.md; project CLAUDE.md wins over generic standards for project conventions (e.g. legacy style) as long as it does not relax mandatory rules.
5. If the config is unreadable, hooks fall back to company defaults (fail safe) and the session summary reports the error.

### Company gate triggers (v1.4.0)

| Gate | Level | Triggered by |
|---|---|---|
| `php_lint`, `secret_scan`, `forbidden_patterns` | required | always |
| `xml_wellformed` | required | any `*.xml` |
| `phpcs_magento2` | required | any `*.php` / `*.phtml` |
| `unit` | required | business logic in `app/code`: `Model`, `Service`, `Plugin`, `Observer`, `Helper`, `Cron` |
| `di_compile` | required | `etc/di.xml` (any area), `etc/module.xml`, `registration.php`, `extension_attributes.xml` |
| `integration` | required | `db_schema.xml`, `db_schema_whitelist.json`, `Setup/**`, `Model/ResourceModel/**` |
| `api_rest` | required | `etc/webapi.xml`, module `Api/**` |
| `api_graphql` | required | `etc/schema.graphqls`, `Model/Resolver/**` |
| `phpstan` | recommended | custom PHP in `app/code` |
| `frontend` | recommended | `view/frontend/**`, `app/design/frontend/**`; changed browser tests (`*.spec.ts/js`, `*.cy.ts/js`) |

`integration`, `api_rest`, `api_graphql` and `frontend` are the default **slow gates**: `/mage:test` records them as `DEFERRED` and
`/mage:verify` runs them once after the review (`quality_gates.slow_gates`). A deferred gate is not a failure, but the PR preflight
blocks until it has run.

A required gate that is not configured or cannot run makes the result FAIL, unless a valid waiver exists. With `--only`, required gates that were not run are recorded as "required but not run", so partial runs cannot pass.
