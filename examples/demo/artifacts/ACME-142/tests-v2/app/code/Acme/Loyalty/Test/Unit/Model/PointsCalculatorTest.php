<?php
declare(strict_types=1);

namespace Acme\Loyalty\Test\Unit\Model;

use Acme\Loyalty\Model\Config;
use Acme\Loyalty\Model\PointsCalculator;
use PHPUnit\Framework\MockObject\MockObject;
use PHPUnit\Framework\TestCase;

class PointsCalculatorTest extends TestCase
{
    private const VIP_GROUP = 4;
    private const GENERAL_GROUP = 1;

    private Config&MockObject $config;
    private PointsCalculator $calculator;

    protected function setUp(): void
    {
        $this->config = $this->createMock(Config::class);
        $this->config->method('isEnabled')->willReturn(true);
        $this->config->method('getPointsPerCurrencyUnit')->willReturn(1.5);
        $this->config->method('getVipCustomerGroupIds')->willReturn([self::VIP_GROUP]);
        $this->config->method('getVipMultiplier')->willReturn(2.0);
        $this->calculator = new PointsCalculator($this->config);
    }

    public function testReturnsZeroWhenDisabled(): void
    {
        $config = $this->createMock(Config::class);
        $config->method('isEnabled')->willReturn(false);
        self::assertSame(0, (new PointsCalculator($config))->calculate(100.0, self::GENERAL_GROUP));
    }

    public function testFloorsPoints(): void
    {
        self::assertSame(149, $this->calculator->calculate(99.99, self::GENERAL_GROUP));
    }

    /** @ac AC1 */
    public function testVipGroupEarnsMultipliedPoints(): void
    {
        self::assertSame(300, $this->calculator->calculate(100.0, self::VIP_GROUP));
    }

    /** @ac AC2 */
    public function testNonVipGroupIsNotMultiplied(): void
    {
        self::assertSame(150, $this->calculator->calculate(100.0, self::GENERAL_GROUP));
    }

    /** @ac AC3 */
    public function testMaxPointsCapsRegularCustomers(): void
    {
        $this->config->method('getMaxPointsPerOrder')->willReturn(100);
        self::assertSame(100, $this->calculator->calculate(100.0, self::GENERAL_GROUP));
    }

    /** @ac AC3 */
    public function testMaxPointsCapsVipAfterMultiplier(): void
    {
        $this->config->method('getMaxPointsPerOrder')->willReturn(200);
        self::assertSame(200, $this->calculator->calculate(100.0, self::VIP_GROUP));
    }

    public function testZeroSubtotalEarnsNothing(): void
    {
        self::assertSame(0, $this->calculator->calculate(0.0, self::VIP_GROUP));
    }
}
