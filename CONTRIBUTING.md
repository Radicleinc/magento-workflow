# Contributing to the company workflow

1. Open an issue describing the problem (false positive, missing standard, new project need) with evidence.
2. Branch from `release/1.x` (or `main` for the next major).
3. Every behavioural change to hooks/scripts needs a test in `tests/run-tests.sh` (e.g. a new `BASH_CASES` row).
4. Standards changes (`skills/magento-standards/references/*`): cite the Magento/Adobe source or the incident that motivated it; keep files dense.
5. Keep always-on context small: skill/agent descriptions are loaded in every session (`claude plugin details mage@company-engineering-v1`).
6. Bump `plugins/mage/.claude-plugin/plugin.json` version and add a CHANGELOG entry with "Action required by projects".
7. CI must pass (manifest validation, tests, demo). CODEOWNERS approval required; security approval for `managed/`, `hooks.sh`, `config/`.

## Writing agents and skills (tool headers)
- **Agents:** always set `tools:` (comma-separated, one line). It is an allowlist. Reviewers get `Read, Grep, Glob` only. Use `disallowedTools:` only when an agent must inherit everything except a few tools.
- **Phase skills:** `disable-model-invocation: true`. `allowed-tools:` lists only the workflow scripts the phase runs, as `Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/<name>.sh *)`. Never `Bash` alone. Phase skills must call `ticket.sh require <phase>` first (it checks the typed-command grant and the spec lock). Add `disallowed-tools: Edit MultiEdit NotebookEdit` to phases that must not change code.
- Path or command rules (secrets, vendor/, production) go in `scripts/lib/mage.jq` (hooks) or `managed/`, never in frontmatter.
- `tests/run-tests.sh structure` enforces these rules.
