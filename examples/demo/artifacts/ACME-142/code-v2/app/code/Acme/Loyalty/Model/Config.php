<?php
declare(strict_types=1);

namespace Acme\Loyalty\Model;

use Magento\Framework\App\Config\ScopeConfigInterface;
use Magento\Store\Model\ScopeInterface;

/**
 * Typed access to Acme_Loyalty configuration.
 */
class Config
{
    public const XML_PATH_ENABLED = 'acme_loyalty/general/enabled';
    public const XML_PATH_POINTS_PER_UNIT = 'acme_loyalty/general/points_per_currency_unit';
    public const XML_PATH_MAX_POINTS_PER_ORDER = 'acme_loyalty/general/max_points_per_order';
    public const XML_PATH_VIP_GROUPS = 'acme_loyalty/vip/customer_groups';
    public const XML_PATH_VIP_MULTIPLIER = 'acme_loyalty/vip/multiplier';

    public function __construct(
        private readonly ScopeConfigInterface $scopeConfig
    ) {
    }

    public function isEnabled(?int $storeId = null): bool
    {
        return $this->scopeConfig->isSetFlag(self::XML_PATH_ENABLED, ScopeInterface::SCOPE_STORE, $storeId);
    }

    public function getPointsPerCurrencyUnit(?int $storeId = null): float
    {
        return max(0.0, (float)$this->scopeConfig->getValue(self::XML_PATH_POINTS_PER_UNIT, ScopeInterface::SCOPE_STORE, $storeId));
    }

    /**
     * Maximum points awarded for one order; 0 means unlimited.
     */
    public function getMaxPointsPerOrder(?int $storeId = null): int
    {
        return max(0, (int)$this->scopeConfig->getValue(self::XML_PATH_MAX_POINTS_PER_ORDER, ScopeInterface::SCOPE_STORE, $storeId));
    }

    /**
     * @return int[]
     */
    public function getVipCustomerGroupIds(?int $storeId = null): array
    {
        $value = (string)$this->scopeConfig->getValue(self::XML_PATH_VIP_GROUPS, ScopeInterface::SCOPE_STORE, $storeId);

        $ids = array_filter(array_map('trim', explode(',', $value)), static fn(string $id): bool => ctype_digit($id));

        return array_values(array_unique(array_map('intval', $ids)));
    }

    public function getVipMultiplier(?int $storeId = null): float
    {
        $multiplier = (float)$this->scopeConfig->getValue(self::XML_PATH_VIP_MULTIPLIER, ScopeInterface::SCOPE_STORE, $storeId);

        return $multiplier > 0 ? $multiplier : 1.0;
    }
}
