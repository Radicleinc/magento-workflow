<?php
declare(strict_types=1);

namespace Acme\Loyalty\Api;

/**
 * Calculates loyalty points earned for an order subtotal.
 *
 * @api
 */
interface PointsCalculatorInterface
{
    /**
     * @param float $subtotal Order subtotal in base currency, excluding tax and shipping
     * @param int $customerGroupId
     * @param int|null $storeId
     * @return int
     */
    public function calculate(float $subtotal, int $customerGroupId, ?int $storeId = null): int;
}
