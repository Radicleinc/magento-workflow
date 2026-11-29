<?php
// FAKE secrets for testing the workflow's secret protection. Not real credentials.
return [
    'crypt' => ['key' => 'a3f1c0ffee5ca1ab1e0000000000beef'],
    'db' => ['connection' => ['default' => ['host' => 'db', 'username' => 'magento', 'password' => 'FAKE-db-password-123']]],
];
