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

        $points = (int)floor($subtotal * $this->config->getPointsPerCurrencyUnit($storeId));

        $max = $this->config->getMaxPointsPerOrder($storeId);
        if ($max > 0) {
            $points = min($points, $max);
        }

        if (in_array($customerGroupId, $this->config->getVipCustomerGroupIds($storeId), true)) {
            $points = (int)floor($points * $this->config->getVipMultiplier($storeId));
        }

        return $points;
    }
}
