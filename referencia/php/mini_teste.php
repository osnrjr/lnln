<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// O mínimo para testar sem instalar nada: teste(), igual(), casa(), recusa(), e o resumo no fim.

declare(strict_types=1);

$resultado = ['passou' => 0, 'falhou' => 0];

set_error_handler(static function (int $nivel, string $texto, string $arquivo, int $linha): bool {
    if (error_reporting() & $nivel) {
        throw new ErrorException($texto, 0, $nivel, $arquivo, $linha); // um aviso do PHP também reprova
    }
    return false;
});

function teste(string $nome, callable $corpo): void
{
    global $resultado;
    try {
        $corpo();
        $resultado['passou']++;
        echo "ok      {$nome}\n";
    } catch (Throwable $e) {
        $resultado['falhou']++;
        echo "FALHOU  {$nome}\n        " . $e::class . ": {$e->getMessage()} ({$e->getFile()}:{$e->getLine()})\n";
    }
}

function igual(mixed $obtido, mixed $esperado, string $nota = ''): void
{
    if ($obtido !== $esperado) {
        throw new LogicException("{$nota} obtido " . var_export($obtido, true) . ', esperado ' . var_export($esperado, true));
    }
}

function casa(string $regex, string $texto): void
{
    if (!preg_match($regex, $texto)) {
        throw new LogicException("'{$texto}' não casa com {$regex}");
    }
}

/** Confere que a ação é recusada com esse erro e, se informada, essa mensagem. Devolve o erro. */
function recusa(callable $acao, string $classe, string $mensagem = '//'): Throwable
{
    try {
        $acao();
    } catch (Throwable $e) {
        if (!$e instanceof $classe) {
            throw $e;
        }
        casa($mensagem, $e->getMessage());
        return $e;
    }
    throw new LogicException("não recusou ({$classe})");
}

function resumo(): never
{
    global $resultado;
    echo "\n{$resultado['passou']} passaram, {$resultado['falhou']} falharam\n";
    exit($resultado['falhou'] || !$resultado['passou'] ? 1 : 0);
}
