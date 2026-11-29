## {TICKET}: {Title}

**Ticket:** {link}  ·  **Spec:** `specs/{TICKET}.md`  ·  **Risk:** {low/medium/high} (computed by classify-risk.sh)  ·  **Spec approved:** {locked_by + locked_at from spec-lock.json, via /mage:implement}

### Business requirement
{2–4 sentences from section 1 of specs/{TICKET}.md}

### Technical summary
{What was built and how — extension points used, key decisions. Link plan section if long.}

### Changes
| Module / area | Files | Change |
|---|---|---|

### Database migrations
{None | db_schema.xml changes, patches (names), expected run time, reversibility}

### Test evidence
<!-- Copy the table VERBATIM from .ai-workflow/{TICKET}/test-results.md. Do not edit statuses. -->
{gate table}

Generated at {timestamp} on commit {sha}. Not executed: {list with reasons, or "none"}.
Coverage: {value | not measured}

### Acceptance criteria → tests
<!-- From .ai-workflow/{TICKET}/ac-coverage.json. Manual checks are listed with their reason. -->
| AC | Test (file :: name) | Type |
|---|---|---|

### AI review
- Spec conformance (diff review): {verdict}; ACs covered {n}/{n}; unplanned files: {list | none}; findings: {...}
- Code review: {verdict}; findings: {n critical / n high / n medium / n low} — open blocking: 0
- Security review: {verdict}; findings: {...}
- Accepted-risk items needing reviewer sign-off: {list | none}

### Deployment considerations
{setup:upgrade / di:compile / static content / config import / reindex / cache / Cloud env vars / ordering with other releases}

### Rollback
{steps}

### Risks
{remaining risks and how to watch for them after release}

### Summary of changes for testing
{copied from section 6 of specs/{TICKET}.md}

### Suggested QA scenarios
{Gherkin from section 6 of the spec; scenarios already covered by automated gates are marked}

### Follow-ups (not in this PR)
{open items from section 5 (Pending) of the spec, or "none"}

---
_Prepared with the company AI-assisted Magento workflow ({workflow version}). AI-generated code was reviewed by automated gates and AI reviewers; human review is required before merge._
