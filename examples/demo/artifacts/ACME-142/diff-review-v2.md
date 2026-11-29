# Diff review (spec conformance) — ACME-142 (mage:diff-reviewer, re-review)

**Verdict: conforms-with-comments**

| AC | Implemented at (file:line) | Proven by test (file::method) | Status |
|---|---|---|---|
| AC1 | `Model/PointsCalculator.php:25-27` | `testVipGroupEarnsMultipliedPoints` | covered |
| AC2 | `Model/PointsCalculator.php:25` | `testNonVipGroupIsNotMultiplied` | covered |
| AC3 | `Model/PointsCalculator.php:32-34` | `testMaxPointsCapsVipAfterMultiplier`, smoke "cap applies to VIP after multiplier" | covered |
| AC4 | `Model/Config.php:47-53` | smoke "empty VIP config", "VIP config with spaces/garbage" | covered |
| AC5 | `Model/Config.php:56-60` | smoke "invalid multiplier falls back to 1" | covered |
| AC6 | `etc/config.xml`, `etc/adminhtml/system.xml` | manual QA (per spec) | implemented-untested |

No unplanned files, no invented requirements, no hidden behaviour changes (defaults keep existing installs unchanged: no VIP groups, cap 0).

```json review-findings
[
  {"id": "DR-1", "severity": "high", "title": "AC3: cap before multiplier", "file": "app/code/Acme/Loyalty/Model/PointsCalculator.php", "line": 32,
   "spec_ref": "AC3", "detail": "Verified fixed: multiplier applied to the rate at lines 25-27, cap at lines 32-34.", "status": "fixed"},
  {"id": "DR-2", "severity": "high", "title": "AC3 untested", "file": "app/code/Acme/Loyalty/Test/Unit/Model/PointsCalculatorTest.php", "line": 64,
   "spec_ref": "AC3", "detail": "Verified fixed: unit and smoke cases added.", "status": "fixed"},
  {"id": "DR-3", "severity": "low", "title": "AC6 verified only by manual QA", "file": "app/code/Acme/Loyalty/etc/adminhtml/system.xml", "line": 1,
   "spec_ref": "AC6", "detail": "Unchanged; listed in the PR's manual QA steps.", "status": "open"}
]
```
