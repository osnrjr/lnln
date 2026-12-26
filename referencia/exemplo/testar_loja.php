<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Teste com dois usuários (especificação, seção 10.6).  Rodar:  php testar_loja.php

declare(strict_types=1);

use Lnln\Lnln;

use function Loja\{abrirBanco, alterar, buscar, criarPedido, excluir, ver, verERRADO};

require __DIR__ . '/loja.php';
require __DIR__ . '/../php/mini_teste.php';

define('CHAVE', json_decode(file_get_contents(__DIR__ . '/../../vetores-teste.json'))->chave_de_teste);

/** Cada teste recebe um banco novo, com um pedido de Bruno. */
function comPedido(string $nome, callable $corpo): void
{
    teste($nome, static function () use ($corpo) {
        $bd = abrirBanco();
        $corpo($bd, ...criarPedido($bd, 'bruno', 'pedido de Bruno', CHAVE));
    });
}

comPedido('Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros', function (PDO $bd, $uuid, $codigo) {
    igual(buscar($bd, 'ana', $codigo, '198.51.100.7'), null);
    igual(ver($bd, 'ana', $uuid), null);
    igual(alterar($bd, 'ana', $uuid, 'trocado'), false);
    igual(excluir($bd, 'ana', $uuid), false);
    igual(ver($bd, 'bruno', $uuid), 'pedido de Bruno');
});

comPedido('Bruno consegue tudo: a recusa a Ana veio da permissão', function (PDO $bd, $uuid, $codigo) {
    igual(buscar($bd, 'bruno', strtolower($codigo), '203.0.113.9'), $uuid);
    igual(alterar($bd, 'bruno', $uuid, 'novo'), true);
    igual(ver($bd, 'bruno', $uuid), 'novo');
    igual(excluir($bd, 'bruno', $uuid), true);
});

comPedido('sem o dono na consulta, nem o UUID protege', function (PDO $bd, $uuid) {
    igual(verERRADO($bd, 'ana', $uuid), 'pedido de Bruno'); // IDOR
});

comPedido('mesma resposta para quem pergunta, registros diferentes para quem observa', function (PDO $bd, $uuid, $codigo) {
    $errado = substr($codigo, 0, -1) . (str_ends_with($codigo, '1') ? '2' : '1');
    foreach ([$codigo, Lnln::gerar('Q9', CHAVE), $errado, 'abc'] as $digitado) {
        igual(buscar($bd, 'ana', $digitado, '198.51.100.7'), null);
    }
    $eventos = $bd->query('SELECT * FROM evento ORDER BY rowid')->fetchAll(PDO::FETCH_ASSOC);
    igual(array_column($eventos, 'evento'), ['SEM_PERMISSAO', 'INEXISTENTE', 'VERIFICADOR_INVALIDO', 'TAMANHO_INVALIDO']);
    igual(str_contains(json_encode($eventos), $codigo), false);
});

comPedido('limite por usuário: Ana é barrada, e Bruno, na mesma rede, não', function (PDO $bd, $uuid, $codigo) {
    for ($i = 0; $i < Loja\MAXIMO; $i++) {
        buscar($bd, 'ana', Lnln::gerar('Q9', CHAVE), '198.51.100.7');
    }
    recusa(fn () => buscar($bd, 'ana', $codigo, '198.51.100.7'), Loja\MuitasTentativas::class);
    igual(buscar($bd, 'bruno', $codigo, '198.51.100.7'), $uuid);
});

comPedido('código repetido pede outro sorteio; código inválido, não', function (PDO $bd, $uuid, $codigo) {
    $sorteios = [$codigo, $outro = Lnln::gerar('Q9', CHAVE)];
    igual(criarPedido($bd, 'ana', 'x', gerar: function () use (&$sorteios) { return array_shift($sorteios); })[1], $outro);
    $vezes = 0;
    $invalido = function () use (&$vezes) { $vezes++; return 'A1A1A1A1A1A1A1A1'; };
    recusa(fn () => criarPedido($bd, 'ana', 'x', gerar: $invalido), PDOException::class, '/CHECK/');
    igual($vezes, 1);
});

resumo();
