# Code review — ACME-142 (mage:magento-code-reviewer, pass 1)

Input: `.ai-workflow/ACME-142/diff.patch` (7 files), plan.md, decisions.md, test-results.md, project rules `docs/ai/review-rules.md`.

**Verdict: changes-required**

Summary: The change is well-scoped, uses the existing service contract and config pattern, adds defaults and README rows
as the project rules require, and keeps BC. However, the calculation applies the per-order cap *before* the VIP
multiplier, contradicting AC3, `decisions.md` and the module's own README, and the CSV parsing of VIP groups can turn
malformed values into customer group 0 (NOT LOGGED IN).

```json review-findings
[
  {"id": "CR-1", "severity": "high", "title": "Per-order cap applied before VIP multiplier - VIP orders can exceed the liability cap", "file": "app/code/Acme/Loyalty/Model/PointsCalculator.php", "line": 26, "detail": "Lines 26-33 cap $points and only afterwards multiply for VIP groups. With rate 1.5, multiplier 2, max 200 and subtotal 100 the result is min(150,200)*2 = 300, exceeding the cap. Violates AC3 and decisions.md ('cap applies after the multiplier'); README says the cap is applied after the multiplier, so code and docs disagree.", "recommendation": "Apply the multiplier to the rate (or points) first, floor, then apply the cap. Add a test for VIP + cap.", "status": "open"},
  {"id": "CR-2", "severity": "medium", "title": "Malformed VIP group config maps to customer group 0 (guests)", "file": "app/code/Acme/Loyalty/Model/Config.php", "line": 50, "detail": "array_map('intval', explode(',', $value)) turns '' or non-numeric entries (e.g. '4,' set via config:set, or ' 4, x') into 0, which is NOT LOGGED IN. Guests would then be treated as VIP.", "recommendation": "Trim, keep only ctype_digit entries, cast, unique.", "status": "open"},
  {"id": "CR-4", "severity": "informational", "title": "Consider documenting multiplier fallback in the admin comment", "file": "app/code/Acme/Loyalty/etc/adminhtml/system.xml", "line": 31, "detail": "Admins are not told that values <= 0 fall back to 1 (validation prevents it in the admin, but config:set does not).", "recommendation": "Optional: add a <comment>.", "status": "open"}
]
```
