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
- [ ] 1. Add defaults to `etc/config.xml` (`general/max_points_per_order`=0, `vip/customer_groups`=empty, `vip/multiplier`=2). Verify by XML well-formedness.
- [ ] 2. Add fields to `system.xml` with validation (`validate-digits`, `validate-greater-than-zero`). Verify by XML well-formedness.
- [ ] 3. `Model\Config`: `getMaxPointsPerOrder(): int`, `getVipCustomerGroupIds(): int[]` (robust CSV parsing), `getVipMultiplier(): float` (≤0 → 1.0). Verify by php -l.
- [ ] 4. `PointsCalculator::calculate`: VIP multiplier, then floor, then cap (AC3). Verify by unit + smoke.
- [ ] 5. README configuration table + calculation formula. Verify by review rule.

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

## 6. QA handoff
### Summary of changes for testing
{Filled by /mage:pr.}

### Suggested QA scenarios
{Filled by /mage:pr.}
