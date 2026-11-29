<?php
/**
 * Project custom quality gate: behavioural smoke checks for Acme_Loyalty that run with plain PHP
 * (no vendor/ needed). Registered in .claude/magento-workflow.json -> quality_gates.custom.
 * Exit code 0 = all checks passed.
 */
declare(strict_types=1);

spl_autoload_register(static function (string $class): void {
    $roots = ['Acme\\' => __DIR__ . '/../../app/code/Acme/', 'Magento\\' => __DIR__ . '/stubs/Magento/'];
    foreach ($roots as $prefix => $dir) {
        if (str_starts_with($class, $prefix)) {
            $file = $dir . str_replace('\\', '/', substr($class, strlen($prefix))) . '.php';
            if (is_file($file)) {
                require $file;
            }
        }
    }
});

final class ArrayScopeConfig implements \Magento\Framework\App\Config\ScopeConfigInterface
{
    public function __construct(private array $values) {}
    public function getValue($path, $scopeType = self::SCOPE_TYPE_DEFAULT, $scopeCode = null) { return $this->values[$path] ?? null; }
    public function isSetFlag($path, $scopeType = self::SCOPE_TYPE_DEFAULT, $scopeCode = null) { return (bool)($this->values[$path] ?? false); }
}

$failures = 0;
$check = static function (string $name, $expected, $actual) use (&$failures): void {
    $ok = $expected === $actual;
    $failures += $ok ? 0 : 1;
    printf("%s %s (expected %s, got %s)\n", $ok ? 'PASS' : 'FAIL', $name, var_export($expected, true), var_export($actual, true));
};
$calculator = static fn(array $values): \Acme\Loyalty\Model\PointsCalculator =>
    new \Acme\Loyalty\Model\PointsCalculator(new \Acme\Loyalty\Model\Config(new ArrayScopeConfig($values)));

$base = [
    'acme_loyalty/general/enabled' => '1',
    'acme_loyalty/general/points_per_currency_unit' => '1.5',
    'acme_loyalty/vip/customer_groups' => '4,5',
    'acme_loyalty/vip/multiplier' => '2',
];
$calc = $calculator($base);
$check('floors points', 149, $calc->calculate(99.99, 1));
$check('zero subtotal', 0, $calc->calculate(0.0, 1));
$check('VIP group 4 doubled', 300, $calc->calculate(100.0, 4));
$check('VIP group 5 doubled', 300, $calc->calculate(100.0, 5));
$check('general group not doubled', 150, $calc->calculate(100.0, 1));
$check('cap for regular customer', 100, $calculator($base + ['acme_loyalty/general/max_points_per_order' => '100'])->calculate(100.0, 1));
$check('cap applies to VIP after multiplier', 200, $calculator($base + ['acme_loyalty/general/max_points_per_order' => '200'])->calculate(100.0, 4));
$check('VIP config with spaces/garbage', 300, $calculator(['acme_loyalty/vip/customer_groups' => ' 4, x,5'] + $base)->calculate(100.0, 4));
// @ac AC4 (empty VIP group list means nobody is VIP)
$check('empty VIP config', 150, $calculator(['acme_loyalty/vip/customer_groups' => ''] + $base)->calculate(100.0, 4));
// @ac AC5 (invalid multiplier falls back to 1)
$check('invalid multiplier falls back to 1', 150, $calculator(['acme_loyalty/vip/multiplier' => '-3'] + $base)->calculate(100.0, 4));
$check('disabled returns zero', 0, $calculator(['acme_loyalty/general/enabled' => '0'] + $base)->calculate(100.0, 4));

echo $failures === 0 ? "All smoke checks passed\n" : "$failures smoke check(s) failed\n";
exit($failures === 0 ? 0 : 1);
