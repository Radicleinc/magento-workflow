# Acme_Loyalty

Awards loyalty points for orders.

## Configuration
| Path | Scope | Default | Meaning |
|---|---|---|---|
| `acme_loyalty/general/enabled` | store | 1 | Enable points |
| `acme_loyalty/general/points_per_currency_unit` | store | 1 | Points per 1.00 of base subtotal (floored) |

## Service contract
`Acme\Loyalty\Api\PointsCalculatorInterface::calculate(float $subtotal, int $customerGroupId, ?int $storeId): int`
