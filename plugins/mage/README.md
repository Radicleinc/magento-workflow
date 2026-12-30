# mage — Magento / Adobe Commerce workflow plugin

Company-standard AI-assisted development workflow for Magento 2 and Adobe Commerce projects in Claude Code.

- Phase commands (developer-run, one at a time): `/mage:spec`, `/mage:implement`, `/mage:test`, `/mage:review`, `/mage:verify`, `/mage:pr`,
  `/mage:docs`, `/mage:onboard`, `/mage:status`, plus the model-invoked `magento-standards` knowledge skill.
- Agents: `mage:magento-architect`, `mage:magento-developer`, `mage:magento-test-engineer`, `mage:magento-code-reviewer`,
  `mage:security-reviewer`.
- Per-ticket source of truth: `specs/<KEY>.md` (state, requirement, decisions, plan), committed with the branch.
- Hooks: session context injection, Bash and file guards with a plan-approval gate, post-edit PHP/XML/JSON checks, audit log.
- Scripts (bash + jq): config resolver/validator, risk classifier, quality gates, PR preflight, project discovery,
  ticket workspace, human-only approval.

Setup: enable in a project's `.claude/settings.json` (`"enabledPlugins": {"mage@radicle-engineering": true}`) and run
`/mage:onboard`. Requires bash 3.2+ and jq 1.6+ (`scripts/check-deps.sh`). Full documentation lives in the repository `docs/` folder.
