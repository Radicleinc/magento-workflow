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

        return (int)floor($subtotal * $this->config->getPointsPerCurrencyUnit($storeId));
    }
}
