<?php
// Mesmo formato do config.php que o Ansible gera na VM web.
return [
    'dsn'      => sprintf('mysql:host=%s;dbname=%s;charset=utf8mb4', getenv('DB_HOST'), getenv('DB_NAME')),
    'user'     => getenv('DB_USER'),
    'password' => getenv('DB_PASSWORD'),
];
