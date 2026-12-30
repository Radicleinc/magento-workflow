# Usage examples — eight common Magento scenarios, and resuming a ticket

Each example shows the command, what the workflow does differently for that kind of change, and the typical gates.
Every ticket starts with `/mage:spec KEY`, which writes `specs/KEY.md`: the requirement, analysis, decisions and technical plan
in one committed file that every later phase reads.
Risk levels are what `classify-risk.sh` will typically compute with company defaults.

---

## 1. New feature — "Gift message on product page for Hyvä"
```
/mage:spec NWO-311 https://northwind.atlassian.net/browse/NWO-311
# review specs/NWO-311.md → /mage:implement NWO-311 → /mage:test NWO-311 → /mage:review NWO-311 → /mage:verify NWO-311 → …
# /mage:test covers the ViewModel and plugin with unit tests and defers the storefront criteria ("browser: shopper adds a gift message");
# /mage:verify writes that one browser test after the review and runs it against the local store
```
- **Spec (analysis):** architect checks Hyvä theme, existing `Magento_GiftMessage` config, quote extension attributes, FPC (form must not be cached with customer data).
- **Spec (plan):** ViewModel + Alpine component in theme, `etc/extension_attributes.xml` + plugin on quote repository; risk *medium* (quote).
- **Implement:** developer follows Hyvä rules (no RequireJS), escaping via `$escaper`; Tailwind content path updated.
- **Test:** unit tests for ViewModel/plugin; `--include di_compile,frontend`. If the project has Playwright, the test engineer adds a spec for "add gift message on PDP → visible in cart" and the `frontend` gate runs it; otherwise manual QA steps go into the PR.
- **Review:** XSS on message rendering (security), cacheability (code reviewer).
- **PR:** deployment note: static content + Tailwind build.

## 2. Bug fix — "Configurable product price wrong in CHF store"
```
/mage:spec NWO-402 "Configurable child price shows EUR amount in CHF store view since 2.4.7 upgrade"
# after reviewing each checkpoint: /mage:implement NWO-402, then /mage:test NWO-402, then /mage:review NWO-402, then /mage:pr NWO-402
```
- The spec must identify the root cause with file/line evidence (e.g. a custom after-plugin on `FinalPriceResolver` ignoring currency).
- Test engineer writes a **regression test that reproduces the bug** first (states whether it was observed failing before the fix).
- Plan risk: low/medium; touching price → reviewer checks base vs store currency.

## 3. REST API enhancement — "Add `loyalty_points` to `GET /V1/orders/:id`"
```
/mage:spec NWO-455      # high risk → tech lead reads the spec, then the developer runs /mage:implement
```
- Plan uses **extension attributes** on `OrderInterface` + plugin on `OrderRepositoryInterface::get/getList` (no core change); `extension_attributes.xml` with ACL `Magento_Sales::sales`.
- Risk: **high** (`etc/webapi.xml`/repository plugins on sales) → tech-lead review of the spec before `/mage:implement`.
- BC: additive field only; documented for integrators.
- Tests: unit for plugin; `--include api_rest` if api-functional is configured, else documented curl check incl. 401.

## 4. GraphQL change — "Expose store pickup slots to the PWA"
```
/mage:spec NWO-470 "Query pickupSlots(storeCode, date) for PWA checkout"
# high risk (schema.graphqls) → spec review → /mage:implement → /mage:test NWO-470 --include api_graphql
```
- `etc/schema.graphqls` → **high** risk; have the spec reviewed before `/mage:implement`.
- Resolver implements `BatchResolverInterface` if nested; validates args; uses store from context; **no `@cache`** because slots are customer/time-sensitive (or cache identity per store/date if public).
- BC reviewed against existing schema (no nullability tightening).
- `--include api_graphql`; frontend team informed (PR "Deployment considerations": backend first).

## 5. Database schema change — "Add `delivery_window` to quote and order"
```
/mage:spec NWO-480
```
- `db_schema.xml` + whitelist generation, `fieldset.xml` to copy quote → order, sales grid column via di.xml.
- The spec's *Database* section must state table sizes and lock impact for `sales_order` (maintenance window?) and rollback (column stays; code revert).
- **High** risk → spec review before `/mage:implement`. Preflight re-checks the real diff, so a forgotten schema change can't sneak through a "low" plan.
- `--include integration` when the project has a test DB.

## 6. Third-party integration — "Send shipped orders to the 3PL via REST"
```
/mage:spec NWO-501   # then /mage:implement … each phase reviewed before the next
```
- Architect checks data policy (`data_policy`, `compliance`), defines async design: observer → queue topic `northwind.tpl.shipment.export` → consumer with retries/idempotency; credentials via encrypted config (`obscure` + sensitive).
- **High** risk (`queue*.xml`, `communication.xml`, outbound data). Security reviewer focuses on PII minimisation, TLS, timeouts, logging redaction.
- Deployment notes: new consumer in `CRON_CONSUMERS_RUNNER` / supervisor; env-specific endpoint/keys set by humans.
- Docs stage: integration doc (data flow, failure handling) + ADR if a new integration pattern.

## 7. Performance optimisation — "Category page TTFB 2.8s"
```
/mage:spec NWO-520 "Profiling shows 400 queries on category view; see attached Blackfire summary"
```
- The spec quantifies the problem from evidence the developer provides (profile summary, slow query log) — it never invents numbers.
- Plan: batch loading in ViewModel, `addAttributeToSelect` narrowing, block cache identities; risk depends on files.
- PR includes before/after measurements **run by a human or CI** (the workflow marks them "not measured" otherwise).
- Reviewer checks cache tags/identities and that no customer data enters cached blocks.

## 8. Security vulnerability remediation — "Stored XSS in store locator admin grid"
```
/mage:spec SEC-17    # branch type: security/SEC-17-... ; then review the spec → implement → test → review → pr
```
- Spec: exploit path, affected versions, blast radius. The spec is committed, so keep exploit details out of it, as
  out of public tickets and PRs. Describe the class of issue and the fix.
- Fix: escape in grid renderer (`escapeHtml`), input validation on save controller, `ADMIN_RESOURCE` check.
- Tests: unit test proving payload is escaped; security reviewer re-review mandatory (`review.security_review: always`).
- PR flags for expedited review; deployment as hotfix through the normal release process (AI never deploys).
- For vulnerabilities in vendor/core code: Quality Patch / composer patch, not vendor edits; report upstream via the tech lead.

## 9. Resuming a ticket: lost session or handover
```
# same machine, new session: the SessionStart hook prints the spec's state table and Next command
/mage:status NWO-311

# another developer: pull the branch, then
git switch feature/NWO-311-gift-message
/mage:status NWO-311          # reads specs/NWO-311.md; prints the Next command
/mage:implement NWO-311       # any phase command makes the ticket active here and resumes from the spec
```
- The spec holds the state table, decisions, plan (with ticked steps) and progress log, so nothing has to be re-explained.
- Local evidence (gate results, reviews, spec lock) is not in git. On a new machine, `/mage:implement` re-locks the spec, then
  `/mage:test`, `/mage:review` and (when something is deferred) `/mage:verify` run again before `/mage:pr`.
- Uncommitted code does not travel. The developer handing over commits and pushes the work in progress first.
