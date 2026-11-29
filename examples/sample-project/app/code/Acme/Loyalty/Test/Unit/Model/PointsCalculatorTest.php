<?php
declare(strict_types=1);

namespace Acme\Loyalty\Test\Unit\Model;

use Acme\Loyalty\Model\Config;
use Acme\Loyalty\Model\PointsCalculator;
use PHPUnit\Framework\MockObject\MockObject;
use PHPUnit\Framework\TestCase;

class PointsCalculatorTest extends TestCase
{
    private Config&MockObject $config;
    private PointsCalculator $calculator;

    protected function setUp(): void
    {
        $this->config = $this->createMock(Config::class);
        $this->calculator = new PointsCalculator($this->config);
    }

    public function testReturnsZeroWhenDisabled(): void
    {
        $this->config->method('isEnabled')->willReturn(false);
        self::assertSame(0, $this->calculator->calculate(100.0, 1));
    }

    public function testFloorsPoints(): void
    {
        $this->config->method('isEnabled')->willReturn(true);
        $this->config->method('getPointsPerCurrencyUnit')->willReturn(1.5);
        self::assertSame(149, $this->calculator->calculate(99.99, 1));
    }
}
