<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.

declare(strict_types=1);

use Lnln\Lnln;
use Lnln\Registro;

require __DIR__ . '/registro.php';

$validar = static function (?string $texto, string|array|null $tipo = null): array {
    $r = Lnln::validar($texto, $tipo);
    return [$r->valido, $r->erro, $r->canonico, $r->aviso];
};
$operacoes = [
    'normalizar' => Lnln::normalizar(...),
    'formatar' => Lnln::formatar(...),
    'validar' => $validar,
    'validar_com_tipo' => $validar,
    'extrair_tipo' => Lnln::extrairTipo(...),
    'extrair_dados' => Lnln::extrairDados(...),
    'para_inteiro' => static fn (?string $texto): string => (string) Lnln::paraInteiro($texto),
    'de_inteiro' => static fn (string $n): string => Lnln::deInteiro((int) $n),
    'candidatos_correcao' => Lnln::candidatosCorrecao(...),
    'gerar' => static fn (string $tipo, string $chave, string $sorteio): string => Lnln::gerar($tipo, $chave, hex2bin($sorteio)),
    'sortear_tipo' => static function (string $classe, array $usados, string $chave): array {
        $avisos = [];
        $tipo = Lnln::sortearTipo($classe, $usados, $chave, static function (string $t) use (&$avisos): void {
            $avisos[] = $t;
        });
        return [$tipo, $avisos];
    },
    'conferir_registro' => static fn (mixed $registro): array => array_column(Registro::conferir($registro), 0),
    'tipos_sorteaveis' => Lnln::tiposSorteaveis(...),
];

$respostas = [];
foreach (json_decode(stream_get_contents(STDIN), false, 64, JSON_THROW_ON_ERROR) as $operacao => $casos) {
    $respostas[$operacao] = [];
    foreach ($casos as $args) {
        try {
            $respostas[$operacao][] = $operacoes[$operacao](...$args);
        } catch (InvalidArgumentException) { // recusa da entrada; qualquer outro erro é defeito
            $respostas[$operacao][] = 'ERRO';
        }
    }
}
echo json_encode($respostas, JSON_THROW_ON_ERROR);
