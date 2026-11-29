---
name: onboard
description: Onboard a Magento / Adobe Commerce repository to the company AI workflow - detect versions, modules, frontend, infrastructure, test tooling, CI/CD and conventions, generate .claude/magento-workflow.json and validate it. Never modifies application code.
argument-hint: "[--check-only]"
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/check-deps.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/discover-project.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/mage-config.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/baseline.sh *)
---

# Onboard this repository

This writes **only** workflow configuration files. It never touches application code, composer files or env files.

## 0. Dependencies
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/check-deps.sh`. If jq or git is missing, show the install instructions and stop.

## 1. Discover (deterministic)
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/discover-project.sh > /tmp/mage-discovery.json`, then read it.
If `is_magento` is false, stop and tell the developer.

## 2. Inspect what the script cannot infer
Use read-only tools:
- custom module architecture: read 3–5 representative modules;
- integrations: module names, `etc/config.xml`, cron and queue configs. Never use env.php for this;
- existing conventions docs, plus any CLAUDE.md, AGENTS.md or .cursorrules to preserve;
- CI QA steps to mirror locally;
- browser test tooling (Playwright/Cypress), from `testing.found` in the discovery output. Step 3b decides it with the developer.

## 3. Draft the configuration
`bash ${CLAUDE_PLUGIN_ROOT}/scripts/discover-project.sh --draft-config` produces a draft. Improve it with:
- integrations;
- documented business rules;
- review rules;
- custom validation scripts (`quality_gates.custom`).

Leave `TODO` where only a human knows the answer (client, compliance, deployment approvals) and list those questions.

## 3b. Browser testing (storefront acceptance criteria are tested in a real browser)
`/mage:test` writes a browser test for every acceptance criterion a shopper can see, so the project needs a browser test tool.
- **Found** (`playwright.config.*` or `cypress.config.*`): confirm it with the developer. Show the framework, the run command you will put in
  `testing.commands.frontend` (through the runtime, e.g. `warden shell -c 'npx playwright test'` or `ddev exec npx playwright test`), and
  the local store URL for `testing.browser.base_url`. Ask them to confirm or correct each.
- **Not found**: ask the developer (use the AskUserQuestion tool) which option they want, with these suggestions:
  1. **Playwright (recommended)**: works for Luma, Hyvä and PWA; headless Chromium/Firefox/WebKit; runs in CI.
     Install: `npm init playwright@latest -- --quiet --lang=ts --gha=false --install-deps` (on the host, or inside the Node container
     for Warden/DDEV), then `npx playwright install chromium`. Tests go in `tests/e2e/`.
  2. **Cypress**: if the team already knows it. Install: `npm install --save-dev cypress`, then `npx cypress open` once to scaffold.
  3. **Not now**: storefront criteria are then covered by written manual checks in `ac-coverage.json`. Propose a `frontend` waiver
     for the tech lead (`approved_by` stays `TODO` until the lead names themselves; at most 90 days).
  Also ask for the local store URL (never a production URL).
- If they choose 1 or 2: show the exact commands and the files they create (`package.json`, lock file, config, `tests/e2e/`), and
  run them only after the developer says yes (npm commands ask for confirmation). Then add one smoke test (home page loads, title
  visible) and run it once to prove the setup works. Report the real result.
- Record the decision in the config: `testing.browser = {framework, base_url, test_dir, decision: "<installed|existing|declined> (<who>)",
  declined_reason}` and `testing.commands.frontend`.
References:
- schema: `${CLAUDE_PLUGIN_ROOT}/config/project-config.schema.json`
- example: `${CLAUDE_PLUGIN_ROOT}/templates/project/.claude/magento-workflow.example.json`

## 4. Show, then write
Present:
- the detected facts table;
- the draft config;
- the files that would be created;
- the TODO questions.

If the arguments contain `--check-only`, stop here.

After the developer confirms:
- Run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/discover-project.sh --apply --yes`. This creates only missing files (config, `.claude/settings.json`, the CLAUDE.md template, `.gitignore` entries) and never overwrites anything.
- Write your improved content into `.claude/magento-workflow.json`. The hook asks the developer to confirm.
- If a CLAUDE.md already existed, propose a short section to append, and don't apply it without OK.

## 5. Validate
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/mage-config.sh validate` must report 0 errors.
- Missing tooling: the company triggers make phpcs required for any PHP change, unit tests for business logic, `di_compile` for DI changes, `integration` for schema changes and the API suites for API changes. For each of those the project cannot run yet (no `testing.commands.*` or tool not installed), list it and propose a waiver for the tech lead to confirm: `quality_gates.exceptions: [{gate, reason, approved_by: "<lead>", expires: "<YYYY-MM-DD, at most 90 days>"}]`. Never fill in `approved_by` yourself; leave `TODO` until the lead names themselves. A waiver only discloses a gap; it never passes a FAIL.
- Technical-debt baseline (can be slow; ask first): `bash ${CLAUDE_PLUGIN_ROOT}/scripts/baseline.sh capture` writes `.claude/mage-baseline.json` with the existing phpcs/phpstan violations. Commit it with the onboarding change. Gates block only new violations; `baseline.sh report` shows whether debt goes up or down.
- Write a compatibility report covering:
  - a missing coding-standard package;
  - no unit-test setup;
  - no browser tests for storefront work (and what the developer decided in step 3b);
  - no CI QA;
  - PHP/Magento versions out of support;
  - shadowed agent or skill names.

## 6. Hand-over
Summarise:
- the files created;
- the TODOs for the project lead;
- the browser-testing decision and how to run the browser tests;
- the next steps: commit `.claude/` (and the browser-test setup), team briefing, first ticket with `/mage:spec <KEY>`.
