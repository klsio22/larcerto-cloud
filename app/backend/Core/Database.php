<?php
declare(strict_types=1);

namespace LarCerto\Core;

// O config.php fica acima do DocumentRoot: gerado pelo Ansible na VM; no Compose e o dev/config.php.
final class Database
{
    private static ?\PDO $pdo = null;

    public static function pdo(): \PDO
    {
        if (self::$pdo === null) {
            $cfg = require RAIZ . '/config.php';
            self::$pdo = new \PDO($cfg['dsn'], $cfg['user'], $cfg['password'], [
                \PDO::ATTR_ERRMODE            => \PDO::ERRMODE_EXCEPTION,
                \PDO::ATTR_DEFAULT_FETCH_MODE => \PDO::FETCH_ASSOC,
                \PDO::ATTR_EMULATE_PREPARES   => false,
            ]);
        }
        return self::$pdo;
    }
}
