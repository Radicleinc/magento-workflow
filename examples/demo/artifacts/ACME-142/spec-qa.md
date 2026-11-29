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
