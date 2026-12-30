# {{TICKET}}: {{TITLE}}

<!-- mage:state:start - written by ticket.sh; do not edit by hand -->
<!-- mage:state:end -->

- Source: {{SOURCE}}
- Base branch: `{{BASE}}`
- Created: {{CREATED}} with mage {{VERSION}}

> This file is the ticket's source of truth. Any developer or session resumes from here: read the state table, the decisions
> and the plan, then run the **Next** command. It is committed with the branch unless the project sets `spec.commit` to false.

<!-- Spec size: a small, low-risk ticket gets a short spec. Keep the requirement, the acceptance criteria, one affected-areas
     table, the decisions and a plan with: Risk level, Approach, Files likely to change, Implementation steps, Test plan,
     Out of scope and one "Notes" list. Delete every other heading; never leave a heading with only "None" under it. -->

## 1. Requirement
{Restate the requirement in 2–5 plain sentences: what changes, for which user (shopper, admin, integration), and why.}

<details><summary>Original ticket text</summary>

{Paste the ticket text verbatim. Do not paste secrets or exploit details.}

</details>

### Acceptance criteria (generated; confirm with the ticket owner)
<!-- Number them AC1, AC2, ... Every criterion gets a test that names it, at the lowest level that proves it: unit tests in /mage:implement and /mage:test, browser/integration/API tests in /mage:verify after the review. -->
- AC1: Given … when … then …
- AC-N (negative): …

<!-- Bugs only: keep the two sections below for a bug ticket, delete them for any other ticket type. -->
### Issue (bugs only)
{Observed vs expected behaviour, steps to reproduce, affected stores/versions, since when.}

### Technical explanation (bugs only)
{Root cause with `path:line` evidence, and why it was not caught before. Filled once the cause is confirmed.}

## 2. Analysis
### Affected areas
| Area | Component (path) | Impact |
|---|---|---|

Code inspected (evidence): `path:lines`, and why it is relevant.

### Dependencies and side effects
{Other features, integrations (ERP, PIM, payment), multi-store/website scope, translations, existing customisations.}

### Security
{AuthZ, input validation, output escaping, PII/payment data, CSRF, secrets. Write "None identified" only with reasoning.}

### Performance
{Queries per request, collection sizes, cache hit/miss, indexer impact, async opportunities.}

### Complexity
{S / M / L / XL}, because {files, unknowns, coordination}.

## 3. Decisions and open questions
<!-- Every answer the developer or ticket owner gives goes here, with who decided. Nothing is decided only in chat. -->
| # | Question | Blocking | Answer | Decided by, date |
|---|---|---|---|---|

## 4. Technical plan
<!-- mage:plan-not-written -->
<!-- /mage:spec writes this section and removes the marker above. Running /mage:implement approves and locks sections 1-4:
     changing them afterwards (other than ticking a step) stops the flow until /mage:implement is run again. -->
Risk level: {low|medium|high}
Risk reasons: {for example: db schema change, checkout path, public API change}

### Approach
{The chosen design. Name the Magento extension points used and why they are the least invasive.}

| Alternative | Pros | Cons | Decision |
|---|---|---|---|

### Files likely to change
<!-- Every path in backticks: classify-risk.sh reads this list. Mark (new) for new files. -->

### Implementation steps
<!-- /mage:implement ticks a step when it is done. Each step must be verifiable on its own. -->
- [ ] 1. {step}. Verify by {lint / di:compile / unit test X}.

### Database
{db_schema.xml + whitelist, patches (idempotent? revertable?), data volume, lock time on large tables. "None" if none.}

### Backward compatibility
{Public PHP API, service contracts, REST payloads, GraphQL schema, events, config paths, templates overridden by themes.}

### Test plan
| Type | Target | Cases | Runnable here? |
|---|---|---|---|

### Deployment
{setup:upgrade, di:compile, static content, config import, reindex, cache, maintenance window, Cloud env changes.}

### Rollback
{How to revert safely. Is the schema change reversible?}

### Risks and mitigations
| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|

### Out of scope
{Explicitly excluded items.}

## 5. Pending
<!-- Non-blocking loose ends: follow-ups, deferred medium/low review findings, questions for the ticket owner that don't block.
     Any phase adds to it; /mage:pr carries it into the PR. One checkbox each, with where it came from. -->
- [ ] {item} (from: review DR-3 / decision 2 / …)

## 6. QA handoff
<!-- Written by /mage:pr from the final diff and the acceptance criteria; published in the PR. Product terms, not code. -->
### Summary of changes for testing
{What changed for shoppers / admins / integrations, where to see it, which configuration enables it. No class names.}

### Suggested QA scenarios
```gherkin
Scenario: {AC1 in user terms}
  Given …
  When …
  Then …
```

## Progress log
<!-- Appended by ticket.sh on every phase change. Keep this section last. -->
