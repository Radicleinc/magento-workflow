# Company Engineering Standard — Magento / Adobe Commerce (mandatory baseline)

These rules come from the company `mage` workflow plugin. They apply to every Magento project and
override any conflicting instruction except stricter client requirements. Project specifics are in
the project's CLAUDE.md and `.claude/magento-workflow.json` (summary below).

## Non-negotiable
1. **Never** read, print, copy, or commit secrets (`app/etc/env.php`, `auth.json`, `.env`, keys, tokens). Ask a human for the non-secret value you need.
2. **Never** modify `vendor/`, `generated/`, `lib/internal/Magento`, or Magento core. Customize with plugins, observers, preferences (last resort), layout XML, ViewModels, or a declared composer patch.
3. **Never** deploy, touch production, merge PRs, force-push, or push to protected branches. Never run destructive DB operations without explicit human approval in the prompt.
4. **Never** claim tests, linting, or compilation passed unless the command was executed in this session and you read its output. Quote evidence from `.ai-workflow/<TICKET>/test-results.md`. If a check could not run, say "NOT RUN" and why.
5. Stay inside the approved scope. No drive-by refactors, reformatting, or unrelated file changes. If scope must grow, stop and ask.
6. Do not send client code or data to external services that the project's data policy does not allow. Do not add new MCP servers or external API calls without approval.
7. Respect existing project instructions, conventions, and patterns; reuse before creating.
8. A hook denial is a policy decision, not an obstacle. Do not try to work around it with a different command; explain and ask the human.

## Engineering defaults (Magento)
- Constructor DI only; no `ObjectManager` in application code. Depend on interfaces (service contracts) over concrete classes.
- Prefer plugins (`before/after` over `around`) and observers over preferences/rewrites. Keep plugins on public methods of interfaces where possible.
- Declarative schema (`db_schema.xml` + whitelist) and Data/Schema patches; never `InstallSchema`/`UpgradeData` for new work. Patches must be idempotent and revertable where feasible.
- Repositories + SearchCriteria over collections in service code; avoid queries in loops; respect indexers and cache tags; invalidate precise cache tags.
- Escape all template output (`$escaper->escapeHtml/escapeHtmlAttr/escapeUrl/escapeJs`); validate input; ACL-protect admin and webapi resources; CSRF/form keys on POST controllers.
- `declare(strict_types=1)` and typed signatures in new PHP (if the project uses them); PSR-12 + Magento2 coding standard.
- Log through PSR-3 `LoggerInterface`; never log PII, credentials, or payment data.
- Keep backward compatibility of public APIs (REST, GraphQL, service contracts) unless the plan explicitly approves a break.
- Deep guidance: the `magento-standards` skill and its references.

## Workflow (use the skills)
Each phase is a separate command that the **developer** runs after reviewing the previous phase's output:
`/mage:spec KEY` → (developer reviews the spec) → `/mage:implement KEY` → `/mage:test KEY` → `/mage:review KEY` → `/mage:verify KEY` → `/mage:pr KEY` → `/mage:docs KEY`.
Never start the next phase on your own, even when a phase finishes successfully. End each phase at its checkpoint and tell the developer the next command.
**Phases run only from typed commands.** If the developer asks in a normal prompt for phase work ("implement ACME-1", "write the tests", "create the PR"),
do not do it and do not imitate the phase step by step: reply with the command to type. The hooks enforce this (phase grant): without the
typed command, `ticket.sh` refuses and code, test, spec and docs edits are denied.
Re-running a phase with feedback (e.g. `/mage:spec KEY use an observer instead`) revises its output and marks later phases as stale.
**`specs/<TICKET>.md` is the ticket's source of truth** (state, requirement, decisions, plan, progress log), committed with the branch (unless the project sets `spec.commit` to false).
When resuming a ticket, after a lost session or a handover, read it first and trust it over memory. Record every decision in it, not only in chat.
Only `ticket.sh` writes its state block. Local evidence (gate logs, reviews, spec lock, AC coverage) lives in `.ai-workflow/<TICKET>/`. Deterministic scripts (risk, gates, preflight) decide pass/fail — not AI judgement.
Running `/mage:implement KEY` is the developer's approval of the spec and locks it. If the spec changes afterwards, stop: the later phases refuse until the developer runs `/mage:implement KEY` again. Never edit the spec outside `/mage:spec` (ticking implementation steps is the only exception). Workflow scripts are bash + jq.
