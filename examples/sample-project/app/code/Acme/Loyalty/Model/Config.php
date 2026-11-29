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
}
