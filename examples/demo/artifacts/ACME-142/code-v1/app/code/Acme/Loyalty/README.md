# Acme_Loyalty

Awards loyalty points for orders.

## Configuration
| Path | Scope | Default | Meaning |
|---|---|---|---|
| `acme_loyalty/general/enabled` | store | 1 | Enable points |
| `acme_loyalty/general/points_per_currency_unit` | store | 1 | Points per 1.00 of base subtotal (floored) |
| `acme_loyalty/general/max_points_per_order` | store | 0 | Cap on points per order, applied after the VIP multiplier; 0 = unlimited |
| `acme_loyalty/vip/customer_groups` | store | (none) | Customer groups that earn the VIP multiplier |
| `acme_loyalty/vip/multiplier` | store | 2 | Multiplier for VIP groups (values ≤ 0 fall back to 1) |

## Calculation
`points = floor(base_subtotal × points_per_currency_unit × (VIP ? multiplier : 1))`, then capped at `max_points_per_order` if > 0.

## Service contract
`Acme\Loyalty\Api\PointsCalculatorInterface::calculate(float $subtotal, int $customerGroupId, ?int $storeId): int`
