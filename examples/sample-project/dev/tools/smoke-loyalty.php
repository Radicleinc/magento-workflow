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

$base = ['acme_loyalty/general/enabled' => '1', 'acme_loyalty/general/points_per_currency_unit' => '1.5'];
$calc = new \Acme\Loyalty\Model\PointsCalculator(new \Acme\Loyalty\Model\Config(new ArrayScopeConfig($base)));
$check('floors points', 149, $calc->calculate(99.99, 1));
$check('zero subtotal', 0, $calc->calculate(0.0, 1));

$disabled = new \Acme\Loyalty\Model\PointsCalculator(new \Acme\Loyalty\Model\Config(new ArrayScopeConfig(['acme_loyalty/general/enabled' => '0'] + $base)));
$check('disabled returns zero', 0, $disabled->calculate(100.0, 1));

echo $failures === 0 ? "All smoke checks passed\n" : "$failures smoke check(s) failed\n";
exit($failures === 0 ? 0 : 1);
