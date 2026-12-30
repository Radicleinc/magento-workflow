# ACME-142: VIP customers earn more loyalty points

<!-- mage:state:start - written by ticket.sh; do not edit by hand -->
| Phase | Status | Updated | Note |
|---|---|---|---|
| spec | done | 2026-12-30T23:24:56+0530 | risk=medium |
| implementation | done | 2026-12-30T23:25:16+0530 | fixed CR-1, CR-2 |
| testing | done | 2026-12-30T23:25:21+0530 | overall=PASS_WITH_GAPS |
| review | done | 2026-12-30T23:25:24+0530 | DR: 0 open blocking; CR: 0 open blocking; SEC: 0 open |
| verify | skipped | 2026-12-30T23:25:12+0530 | nothing was deferred to after review |
| pr | done | 2026-12-30T23:25:29+0530 | prepared, not created (no remote) |
| docs | done | 2026-12-30T23:25:31+0530 | module README updated |

**Next:** all phases complete
<!-- mage:state:end -->

- Source: manual (Jira not connected in demo)
- Base branch: `main`
- Created: 2026-12-30T23:24:54+0530 with mage 1.9.0

> This file is the ticket's source of truth. Any developer or session resumes from here: read the state table, the decisions
> and the plan, then run the **Next** command. It is committed with the branch unless the project sets `spec.commit` to false.

<!-- Spec size: a small, low-risk ticket gets a short spec. Keep the requirement, the acceptance criteria, one affected-areas
     table, the decisions and a plan with: Risk level, Approach, Files likely to change, Implementation steps, Test plan,
     Out of scope and one "Notes" list. Delete every other heading; never leave a heading with only "None" under it. -->

## 1. Requirement
Customers whose customer group is configured as "VIP" earn loyalty points multiplied by a configurable factor
(launch value 2×). A configurable per-order maximum (0 = unlimited) limits liability for **all** customers, including VIP.
Configuration must be possible per store view/website because the CH website may diverge later.

<details><summary>Original ticket text</summary>

**Reporter:** Marketing (Lena)  ·  **Type:** Story

As the loyalty programme owner I want customers in our VIP customer groups to earn more points per order, so that
VIP status feels valuable. Finance also asked that no single order can generate an unlimited number of points.

- VIP groups must be selectable in the admin (today: "VIP" and "VIP Wholesale", but this may change).
- VIP multiplier should be configurable; marketing wants 2× at launch.
- Finance: maximum points per order, configurable, should apply to everyone. Default: no limit until finance decides.
- Different multipliers per website are possible later (CH website).

</details>

### Acceptance criteria (generated; confirm with the ticket owner)
- AC1: Given VIP groups = {VIP, VIP Wholesale} and multiplier 2, when a VIP customer's order has base subtotal 100 and rate 1.5, then 300 points are calculated.
- AC2: Non-VIP customers are unaffected (150 points for the same order).
- AC3: Given max points per order = 200, a VIP order worth 300 points is capped at **200** (cap applies after the multiplier); a regular order worth 150 stays 150.
- AC4: max = 0 means unlimited; empty VIP group list means nobody is VIP.
- AC5 (negative): a multiplier ≤ 0 or non-numeric falls back to 1 (no negative or zero points due to misconfiguration).
- AC6: All settings are store-scoped with defaults (multiplier 2, max 0, no VIP groups).

## 2. Analysis
### Affected areas
| Area | Component (path) | Impact |
|---|---|---|
| Module | `app/code/Acme/Loyalty` | modify |
| Service contract | `Api/PointsCalculatorInterface::calculate(float, int $customerGroupId, ?int)` already receives the group ID | no signature change (BC preserved) |
| Model | `Model/PointsCalculator.php` (calculation), `Model/Config.php` (typed config) | modify |
| Admin config / ACL | `etc/adminhtml/system.xml` (new `vip` group + max field), `etc/config.xml` defaults; existing ACL `Acme_Loyalty::config` covers it | modify |
| Database / EAV | none (config only, `core_config_data`) | none |
| Indexers / cache / FPC | config cache cleaned on save; points are not rendered on cached pages | none |
| Cron / queues | none found (`grep -r crontab\|queue app/code/Acme/Loyalty` → no results) | none |
| REST / GraphQL | none expose the calculator today | none |
| Checkout / orders | no callers of `PointsCalculatorInterface` in the repo yet (`git grep PointsCalculatorInterface`) other than the di.xml preference | low |
| Third-party | Amasty/Klaviyo do not touch Acme_Loyalty | none |

Code inspected (evidence): `Model/PointsCalculator.php:1-27` (current formula floor(subtotal × rate)), `Model/Config.php:1-31`,
`etc/adminhtml/system.xml`, `etc/config.xml`, `etc/di.xml` (preference only), `Test/Unit/Model/PointsCalculatorTest.php`,
`docs/ai/review-rules.md` (rule: no hardcoded group IDs; new config paths need defaults + README row).

### Dependencies and side effects
Customer group source model `Magento\Customer\Model\Config\Source\Group\Multiselect` (core). The order of multiplier and cap
matters for AC3. Multi-store: store scope read via `ScopeInterface::SCOPE_STORE`.

### Security
Admin-only configuration under the existing ACL resource; numeric validation on inputs. No PII, no new endpoints. A misconfigured
(negative) multiplier must not create negative balances: AC5.

### Performance
Two extra cached config reads per calculation; negligible.

### Complexity
S, because it is 6–7 files, a config-only and calculation change, and no schema.

## 3. Decisions and open questions
| # | Question | Blocking | Answer | Decided by, date |
|---|---|---|---|---|
| 1 | Does the cap apply before or after the VIP multiplier? | yes | After: it is a liability limit, for all customers. | Finance (Lena, via developer), 2026-11-26 |
| 2 | Is VIP determined at order time or at points-award time (group changes)? | no | The calculator receives the group ID from the caller; the caller decides. | — |

## 4. Technical plan
Risk level: medium
Risk reasons: changes the loyalty value calculation (financial liability); new admin configuration; 7 files.

### Approach
Keep the existing service contract (`PointsCalculatorInterface::calculate` already receives `$customerGroupId`), extend
`Model\Config` with typed getters for three new store-scoped paths, and change `PointsCalculator` to: compute rate
(× VIP multiplier when the group is configured as VIP) → floor → apply cap if > 0. Admin fields go into the existing
`acme_loyalty` section, protected by the existing `Acme_Loyalty::config` ACL resource.

| Alternative | Pros | Cons | Decision |
|---|---|---|---|
| Plugin on calculator for VIP logic | separable | logic split across classes for one module we own | rejected: we own the class |
| Separate VIP calculator via di.xml virtualType | configurable | over-engineering for one multiplier | rejected |
| Hardcode VIP group IDs | trivial | violates project rule; groups change | rejected |

### Files likely to change
- `app/code/Acme/Loyalty/etc/config.xml`
- `app/code/Acme/Loyalty/etc/adminhtml/system.xml`
- `app/code/Acme/Loyalty/Model/Config.php`
- `app/code/Acme/Loyalty/Model/PointsCalculator.php`
- `app/code/Acme/Loyalty/README.md`
- `app/code/Acme/Loyalty/Test/Unit/Model/PointsCalculatorTest.php`
- `dev/tools/smoke-loyalty.php`

### Implementation steps
- [x] 1. Add defaults to `etc/config.xml` (`general/max_points_per_order`=0, `vip/customer_groups`=empty, `vip/multiplier`=2). Verify by XML well-formedness.
- [x] 2. Add fields to `system.xml` with validation (`validate-digits`, `validate-greater-than-zero`). Verify by XML well-formedness.
- [x] 3. `Model\Config`: `getMaxPointsPerOrder(): int`, `getVipCustomerGroupIds(): int[]` (robust CSV parsing), `getVipMultiplier(): float` (≤0 → 1.0). Verify by php -l.
- [x] 4. `PointsCalculator::calculate`: VIP multiplier, then floor, then cap (AC3). Verify by unit + smoke.
- [x] 5. README configuration table + calculation formula. Verify by review rule.

### Database
None (config values only).

### Backward compatibility
Interface unchanged. Behaviour unchanged for existing installs (no VIP groups, cap 0 = unlimited by default).

### Test plan
| Type | Target | Cases | Runnable here? |
|---|---|---|---|
| Unit | `Test/Unit/Model/PointsCalculatorTest.php` | VIP, non-VIP, cap regular, cap VIP after multiplier, zero subtotal, disabled | only after `composer install` (vendor/ missing) |
| Smoke (project custom gate) | `dev/tools/smoke-loyalty.php` | same + config parsing edge cases | yes |
| Manual | Admin → Stores → Configuration → Customers → Loyalty Points | fields visible per scope, validation messages | by QA |

### Deployment
`setup:upgrade` not required (no schema/patch); config cache clean on deploy (standard). New config defaults take effect immediately;
VIP groups must be set per store by marketing after release.

### Rollback
Revert the commits; stored config values become unused (harmless).

### Risks and mitigations
| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Cap applied in wrong order → VIP exceeds liability limit | medium | high (finance) | explicit AC3 tests in unit + smoke |
| Misconfigured multiplier (0/negative) | low | medium | fallback to 1, admin validation |

### Out of scope
Per-website differing multipliers beyond standard store scope; displaying points on storefront; awarding/persisting points.


## 5. Pending
- [ ] Per-website multipliers for the CH website (out of scope here; ticket owner to raise a follow-up) (from: requirement)
- [ ] Document the multiplier fallback in the admin field comment (from: review CR-4, informational)
- [ ] Store-scope behaviour of the three settings is verified by manual QA only (from: review DR-3, low)

## 6. QA handoff
### Summary of changes for testing
- Customers in groups selected as **VIP Customer Groups** now earn loyalty points × **Points Multiplier** (default 2).
- New **Maximum Points per Order** limits points for every customer, VIP included; it applies after the multiplier. 0 = no limit (default).
- Where: Admin › Stores › Configuration › Customers › Loyalty Points (groups *General* and *VIP Customers*), per default / website / store view.
- Existing stores see no change until VIP groups or a maximum are configured.

### Suggested QA scenarios
```gherkin
Scenario: VIP customer earns multiplied points            # AC1 - also covered by automated tests
  Given VIP groups are "VIP" and the multiplier is 2 and points per currency unit is 1.5
  When a customer in group "VIP" places an order with a subtotal of 100.00
  Then the order earns 300 points

Scenario: Regular customer is unaffected                  # AC2 - also covered by automated tests
  Given the same configuration
  When a "General" customer places an order with a subtotal of 100.00
  Then the order earns 150 points

Scenario: Cap applies to VIP after the multiplier         # AC3 - also covered by automated tests
  Given the maximum points per order is 200
  When a "VIP" customer places an order with a subtotal of 100.00
  Then the order earns 200 points

Scenario: Invalid multiplier cannot create zero or negative points   # AC5
  Given the multiplier is set to -3 via config:set
  When a "VIP" customer places an order with a subtotal of 100.00
  Then the order earns 150 points

Scenario: Settings are store-scoped                       # AC6 - manual only
  Given the multiplier is 2 on the default scope and 3 on the "CH" store view
  When a "VIP" customer orders 100.00 on the "CH" store view
  Then the order earns 450 points
```

## Progress log
<!-- Appended by ticket.sh on every phase change. Keep this section last. -->
- 2026-12-30T23:24:54+0530 spec: in_progress
- 2026-12-30T23:24:56+0530 spec: done - risk=medium
- 2026-12-30T23:24:58+0530 implementation: in_progress
- 2026-12-30T23:25:02+0530 implementation: done - 5 files
- 2026-12-30T23:25:04+0530 testing: in_progress
- 2026-12-30T23:25:10+0530 testing: done - overall=PASS_WITH_GAPS (phpunit/phpcs waived, phpstan not installed)
- 2026-12-30T23:25:11+0530 review: in_progress
- 2026-12-30T23:25:12+0530 review: done - DR: 2 high open; CR: 1 high, 2 medium open
- 2026-12-30T23:25:15+0530 implementation: in_progress
- 2026-12-30T23:25:16+0530 implementation: done - fixed CR-1, CR-2
- 2026-12-30T23:25:18+0530 testing: in_progress
- 2026-12-30T23:25:21+0530 testing: done - overall=PASS_WITH_GAPS
- 2026-12-30T23:25:22+0530 review: in_progress
- 2026-12-30T23:25:24+0530 review: done - DR: 0 open blocking; CR: 0 open blocking; SEC: 0 open
- 2026-12-30T23:25:26+0530 pr: in_progress
- 2026-12-30T23:25:29+0530 pr: done - prepared, not created (no remote)
- 2026-12-30T23:25:31+0530 docs: done - module README updated
