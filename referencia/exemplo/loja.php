<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/**
 * Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
 *
 * O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta.
 * $usuario vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
 */

declare(strict_types=1);

namespace Loja;

use Lnln\Lnln;
use PDO;
use PDOException;
use PDOStatement;
use RuntimeException;

require_once __DIR__ . '/../php/lnln.php';

const TIPO_PEDIDO = 'Q9'; // num projeto, vem do tipos.json
const MAXIMO = 10;        // falhas por minuto e por usuário; ajuste ao uso real
const JANELA = 60;

/** Num sistema web: resposta 429. */
final class MuitasTentativas extends RuntimeException
{
}

function abrirBanco(string $caminho = ':memory:'): PDO
{
    $bd = new PDO("sqlite:{$caminho}", options: [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    $bd->exec(file_get_contents(__DIR__ . '/esquema.sql'));
    return $bd;
}

/** Os valores vão sempre separados do SQL: é o que impede injeção. */
function consultar(PDO $bd, string $sql, array $valores): PDOStatement
{
    $consulta = $bd->prepare($sql);
    $consulta->execute($valores);
    return $consulta;
}

function novoUuid(): string
{
    $b = random_bytes(16);
    $b[6] = chr(ord($b[6]) & 0x0f | 0x40); // versão 4
    $b[8] = chr(ord($b[8]) & 0x3f | 0x80);
    return vsprintf('%s%s-%s-%s-%s-%s%s%s', str_split(bin2hex($b), 4));
}

/**
 * Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes.
 *
 * $gerar existe para o teste de colisão; em uso normal, deixe sem valor.
 *
 * @return array{string, string} UUID e LNLN
 */
function criarPedido(PDO $bd, string $usuario, string $descricao, #[\SensitiveParameter] ?string $chave = null, ?callable $gerar = null): array
{
    $gerar ??= static fn (): string => Lnln::gerar(TIPO_PEDIDO, $chave);
    for ($i = 0; $i < 5; $i++) {
        [$uuid, $codigo] = [novoUuid(), $gerar()];
        try {
            consultar($bd, 'INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)', [$uuid, $codigo, $usuario, $descricao]);
            return [$uuid, $codigo];
        } catch (PDOException $erro) {
            if (!str_contains($erro->getMessage(), 'UNIQUE constraint failed')) { // texto do SQLite; em outro banco, use o código do erro
                throw $erro;
            }
        }
    }
    throw new RuntimeException('5 códigos seguidos já existiam. Verifique o gerador e o banco.');
}

// ---------------------------------------------------------------- rotas: UUID e dono
function ver(PDO $bd, string $usuario, string $uuid): ?string
{
    return consultar($bd, 'SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?', [$uuid, $usuario])->fetch(PDO::FETCH_NUM)[0] ?? null;
}

function alterar(PDO $bd, string $usuario, string $uuid, string $descricao): bool
{
    return consultar($bd, 'UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?', [$descricao, $uuid, $usuario])->rowCount() === 1;
}

function excluir(PDO $bd, string $usuario, string $uuid): bool
{
    return consultar($bd, 'DELETE FROM pedido WHERE uuid = ? AND dono = ?', [$uuid, $usuario])->rowCount() === 1;
}

/** NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha. */
function verERRADO(PDO $bd, string $usuario, string $uuid): ?string
{
    return consultar($bd, 'SELECT descricao FROM pedido WHERE uuid = ?', [$uuid])->fetch(PDO::FETCH_NUM)[0] ?? null;
}

// ---------------------------------------------------------------- busca: LNLN e dono
/**
 * UUID do pedido, para abrir a página, ou null. Código inválido, inexistente ou de outra pessoa dão a
 * MESMA resposta; só o registro interno os distingue.
 */
function buscar(PDO $bd, string $usuario, string $digitado, string $origem): ?string
{
    $agora = microtime(true);
    $falhas = consultar($bd, 'SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?', [$usuario, $agora - JANELA])->fetchColumn();
    if ($falhas >= MAXIMO) {
        throw new MuitasTentativas('Muitas tentativas. Aguarde um minuto.');
    }
    $r = Lnln::validar($digitado);
    if ($r->valido) {
        $pedido = consultar($bd, 'SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?', [$r->canonico, $usuario])->fetchColumn();
        if ($pedido !== false) {
            return $pedido;
        }
        $existe = consultar($bd, 'SELECT 1 FROM pedido WHERE id_interno = ?', [$r->canonico])->fetchColumn();
        $evento = $existe !== false ? 'SEM_PERMISSAO' : 'INEXISTENTE';
    } else {
        $evento = $r->erro;
    }
    consultar($bd, 'INSERT INTO evento VALUES (?, ?, ?, ?, ?)', [$agora, $usuario, $origem, 'busca de pedido', $evento]); // sem o código
    return null;
}
