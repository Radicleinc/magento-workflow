<?php
declare(strict_types=1);

namespace Acme\Loyalty\Model;

use Acme\Loyalty\Api\PointsCalculatorInterface;

class PointsCalculator implements PointsCalculatorInterface
{
    public function __construct(
        private readonly Config $config
    ) {
    }

    /**
     * @inheritdoc
     */
    public function calculate(float $subtotal, int $customerGroupId, ?int $storeId = null): int
    {
        if (!$this->config->isEnabled($storeId) || $subtotal <= 0) {
            return 0;
        }

        $rate = $this->config->getPointsPerCurrencyUnit($storeId);
        if (in_array($customerGroupId, $this->config->getVipCustomerGroupIds($storeId), true)) {
            $rate *= $this->config->getVipMultiplier($storeId);
        }

        $points = (int)floor($subtotal * $rate);

        // The cap is a liability limit and applies to every customer, after the VIP multiplier.
        $max = $this->config->getMaxPointsPerOrder($storeId);

        return $max > 0 ? min($points, $max) : $points;
    }
}
