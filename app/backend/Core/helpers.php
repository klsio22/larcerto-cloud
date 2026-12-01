<?php
declare(strict_types=1);
// Globais de proposito, para os templates chamarem e() e preco() direto.

// Todo valor impresso numa view passa por e() (XSS).
function e(mixed $valor): string
{
    return htmlspecialchars((string) $valor, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function preco(string|float $valor): string
{
    return 'R$ ' . number_format((float) $valor, 2, ',', '.');
}
