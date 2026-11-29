# Diff review (spec conformance) — ACME-142 (mage:diff-reviewer, pass 1)

Input: `specs/ACME-142.md` (AC1–AC6, decision 1, section 4), `diff.patch` (7 files), `unplanned-files.txt` (empty), `test-results.md`.

**Verdict: does-not-conform**

| AC | Implemented at (file:line) | Proven by test (file::method) | Status |
|---|---|---|---|
| AC1 VIP ×2 | `Model/PointsCalculator.php:31-33` | `PointsCalculatorTest::testVipGroupEarnsMultipliedPoints`, smoke "VIP group 4 doubled" | covered |
| AC2 non-VIP unchanged | `Model/PointsCalculator.php:31` | `testNonVipGroupIsNotMultiplied` | covered |
| AC3 cap applies after multiplier | `Model/PointsCalculator.php:26-33` (cap **before** multiplier) | none for VIP + cap | missing |
| AC4 max 0 / empty VIP list | `Model/Config.php:41-51` | smoke "empty VIP config" | covered |
| AC5 multiplier ≤ 0 → 1 | `Model/Config.php:54-58` | smoke "invalid multiplier falls back to 1" | covered |
| AC6 store-scoped defaults | `etc/config.xml`, `etc/adminhtml/system.xml` | none (config) | implemented-untested |

All 7 changed files are listed in the spec's plan; no unplanned files. No invented requirements found.

```json review-findings
[
  {"id": "DR-1", "severity": "high", "title": "AC3 / decision 1 not implemented: cap is applied before the VIP multiplier",
   "file": "app/code/Acme/Loyalty/Model/PointsCalculator.php", "line": 26, "spec_ref": "AC3, decision 1, step 4",
   "detail": "Lines 26-33 cap first and multiply afterwards, so a VIP order worth 300 with max 200 returns 300. The spec (AC3) and decision 1 require the cap after the multiplier.",
   "recommendation": "Multiply first, floor, then cap; add a VIP + cap test.", "status": "open"},
  {"id": "DR-2", "severity": "high", "title": "AC3 has no test: plan's test case 'cap VIP after multiplier' was not written",
   "file": "app/code/Acme/Loyalty/Test/Unit/Model/PointsCalculatorTest.php", "line": 60, "spec_ref": "AC3, section 4 test plan",
   "detail": "testMaxPointsCapsRegularCustomers only covers non-VIP customers, so AC3 is unproven, which is why DR-1 passed the gates.",
   "recommendation": "Add unit and smoke cases for a VIP order above the cap.", "status": "open"},
  {"id": "DR-3", "severity": "low", "title": "AC6 is verified only by manual QA",
   "file": "app/code/Acme/Loyalty/etc/adminhtml/system.xml", "line": 1, "spec_ref": "AC6",
   "detail": "Store-scope behaviour is not covered by an automated test; the spec's test plan already marks it as manual QA.",
   "recommendation": "Keep in the PR's manual QA steps.", "status": "open"}
]
```
