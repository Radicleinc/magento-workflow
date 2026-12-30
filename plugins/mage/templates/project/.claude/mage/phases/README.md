# Project phase add-ons

Add project steps to a company phase without copying or overriding it. Create `<phase>.md` in this folder.
Phases: `spec`, `implement`, `test`, `review`, `verify`, `pr`, `docs`.

Each phase reads its file after its main work and before it is marked done, follows it, and reports which add-on steps it ran.

Rules:
- An add-on **adds** steps. It never removes, replaces or skips company steps, checks, gates or the STOP checkpoint. If a step
  conflicts with a company rule, Claude follows the company rule and tells the developer.
- Add-on steps run inside the phase, so the phase's rules still apply. For example, a `test` add-on can only change test files, and a
  `review` add-on can't edit code.
- To run a whole project skill in a phase, list it in `.claude/magento-workflow.json`:
  `"extensions": {"phase_skills": {"test": ["acme-erp-check"]}}`. The skill must exist in `.claude/skills/<name>/SKILL.md`, must not
  use a company skill name, and must not set `disable-model-invocation: true` (the phase calls it).
- Changes to files in this folder need the project lead's OK: Claude asks before editing them. `/mage:status` lists the add-ons in use.

## Example: `implement.md`
```markdown
- After each new or changed Data Patch, add a line to `docs/data-patches.md` (patch class, purpose, reversible yes/no).
- If you add an admin config field, add its default to `app/code/Acme/Base/etc/config.xml` comments table.
```

## Example: `test.md`
```markdown
- Also run the custom smoke gate (`custom:smoke-loyalty` in test-results.md) and mention its result in the checkpoint.
```

## Example: `verify.md`
```markdown
- For checkout changes, tag the browser test `@checkout` and put it in `tests/e2e/checkout/`.
- Log in through the helper in `tests/e2e/support/session.ts`; do not write a new login flow.
```
