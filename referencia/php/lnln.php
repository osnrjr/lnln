<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/**
 * LNLN 1.0.2: identificador interno legível por pessoas. Formato, chave, geração e validação.
 *
 *     $r = Lnln::validar('Q9N5-S3F4-V6F3-Z3K5');       // $r->valido, $r->erro, $r->canonico, $r->aviso
 *     $codigo = Lnln::gerar('Q9');                     // com LNLN_CHAVE no ambiente; grave com UNIQUE
 *
 * Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../exemplo/loja.php).
 * Requer PHP 8.1 ou mais novo, de 64 bits, sem dependências. Especificação: ../../LNLN.md.
 */

declare(strict_types=1);

namespace Lnln;

use InvalidArgumentException;

if (PHP_INT_SIZE < 8) {
    throw new \RuntimeException('O LNLN requer PHP de 64 bits.');
}

final class ChaveInvalida extends InvalidArgumentException
{
}

final class ResultadoValidacao
{
    public function __construct(
        public readonly bool $valido,
        public readonly ?string $erro = null,
        public readonly string $canonico = '',
        public readonly ?string $aviso = null,
    ) {
    }
}

final class Lnln
{
    public const VERSAO = '1.0.2';
    public const LETRAS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    public const DIGITOS = '123456789';
    public const MASCARA = 'LNLN-LNLN-LNLN-LNLN';
    public const PARES = 234;                       // 26 letras × 9 números
    public const POR_TIPO = 164170508913216;        // 234^6: combinações dos 12 caracteres sorteados
    public const PESOS = [46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202];
    public const MODULO = 233;
    /** Nunca saem do sorteio: só por escolha do programador. */
    public const TIPOS_RESERVADOS = ['Z6', 'Z7', 'Z8', 'Z9'];
    public const SORTEAVEIS = 230;                  // A1 a Z5
    public const VARIAVEL_CHAVE = 'LNLN_CHAVE';
    // \z, e não $: em PHP, $ também aceita uma quebra de linha no fim.
    public const REGEX_CANONICA = '/^(?:[A-Z][1-9]){8}\z/';

    public const TAMANHO_INVALIDO = 'TAMANHO_INVALIDO';
    public const FORMATO_INVALIDO = 'FORMATO_INVALIDO';
    public const VERIFICADOR_INVALIDO = 'VERIFICADOR_INVALIDO';
    public const TIPO_DIFERENTE = 'TIPO_DIFERENTE';

    /**
     * Somente A–Z/0–9, em maiúsculas (remove hífens, espaços e qualquer outro caractere). A remoção vem antes da
     * conversão, para que caracteres de fora do ASCII nunca virem letras.
     */
    public static function normalizar(?string $valor): string
    {
        return strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $valor ?? ''));
    }

    /** Forma de exibição: LNLN-LNLN-LNLN-LNLN ou, com $hifen falso, os 16 caracteres seguidos. Só para mostrar. */
    public static function formatar(?string $valor, bool $hifen = true): string
    {
        $c = self::normalizar($valor);
        return $hifen && strlen($c) === 16 ? implode('-', str_split($c, 4)) : $c;
    }

    /** A=1 … Z=26; os números 1–9 valem o próprio número. */
    public static function valorCaractere(string $c): int
    {
        if (strlen($c) === 1 && $c >= 'A' && $c <= 'Z') {
            return ord($c) - 64;
        }
        if (strlen($c) === 1 && $c >= '1' && $c <= '9') {
            return ord($c) - 48;
        }
        throw new InvalidArgumentException('Caractere fora do alfabeto LNLN.');
    }

    /** Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem). */
    public static function calcularVerificador(string $dados14): string
    {
        if (strlen($dados14) !== 14) {
            throw new InvalidArgumentException('São necessários 14 caracteres de dados; recebidos ' . strlen($dados14) . '.');
        }
        $soma = 0;
        foreach (self::PESOS as $i => $peso) {
            $soma += $peso * self::valorCaractere($dados14[$i]);
        }
        return self::par($soma % self::MODULO);
    }

    /** Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9). */
    private static function par(int $indice): string
    {
        return self::LETRAS[intdiv($indice, 9)] . self::DIGITOS[$indice % 9];
    }

    /** Escreve $n em base 234, com um par LN por algarismo, do mais para o menos significativo. */
    private static function pares(int $n, int $quantos): string
    {
        $saida = '';
        for ($i = 0; $i < $quantos; $i++) {
            $saida = self::par($n % self::PARES) . $saida;
            $n = intdiv($n, self::PARES);
        }
        return $saida;
    }

    /** Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico. */
    public static function montar(string $dados14): string
    {
        return substr($dados14, 0, 2) . self::calcularVerificador($dados14) . substr($dados14, 2);
    }

    /** Os 14 caracteres de dados (o identificador sem as posições 3 e 4). */
    public static function extrairDados(?string $valor): string
    {
        $c = self::normalizar($valor);
        if (strlen($c) !== 16) {
            throw new InvalidArgumentException('O identificador canônico tem 16 caracteres.');
        }
        return substr($c, 0, 2) . substr($c, 4);
    }

    /** Tipo da entidade (posições 1 e 2). */
    public static function extrairTipo(?string $valor): string
    {
        return substr(self::normalizar($valor), 0, 2);
    }

    private static function conferirTipo(mixed $tipo): string
    {
        if (!is_string($tipo) || !preg_match('/^[A-Z][1-9]\z/', $tipo)) {
            throw new InvalidArgumentException('Tipo inválido. Use uma letra A–Z e um número 1–9 (ex.: R1).');
        }
        return $tipo;
    }

    /**
     * Valida na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.
     *
     * O tipo não invalida: se $tipoEsperado (um tipo ou uma lista) for informado e o código for de outro, ele continua
     * válido e traz o aviso TIPO_DIFERENTE. Quem decide é a busca na tabela da classe.
     *
     * @param string|iterable<string>|null $tipoEsperado
     */
    public static function validar(?string $valor, string|iterable|null $tipoEsperado = null): ResultadoValidacao
    {
        $c = self::normalizar($valor);
        if (strlen($c) !== 16) {
            return new ResultadoValidacao(false, self::TAMANHO_INVALIDO);
        }
        if (!preg_match(self::REGEX_CANONICA, $c)) {
            return new ResultadoValidacao(false, self::FORMATO_INVALIDO);
        }
        if (substr($c, 2, 2) !== self::calcularVerificador(substr($c, 0, 2) . substr($c, 4))) {
            return new ResultadoValidacao(false, self::VERIFICADOR_INVALIDO);
        }
        $aviso = null;
        if ($tipoEsperado !== null) {
            $aviso = self::TIPO_DIFERENTE;
            foreach (is_string($tipoEsperado) ? [$tipoEsperado] : $tipoEsperado as $tipo) {
                if (self::conferirTipo($tipo) === substr($c, 0, 2)) {
                    $aviso = null;
                }
            }
        }
        return new ResultadoValidacao(true, null, $c, $aviso);
    }

    // ------------------------------------------------------------ chave e geração
    /** Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais. */
    public static function novaChave(): string
    {
        return bin2hex(random_bytes(32));
    }

    /** Os 32 bytes da chave informada ou, sem ela, de LNLN_CHAVE no ambiente. Não há valor padrão. */
    private static function lerChave(#[\SensitiveParameter] ?string $chave): string
    {
        $texto = $chave ?? $_ENV[self::VARIAVEL_CHAVE] ?? getenv(self::VARIAVEL_CHAVE);
        if (!is_string($texto) || !preg_match('/^[0-9a-fA-F]{64}\z/', $texto)) {
            throw new ChaveInvalida('Defina ' . self::VARIAVEL_CHAVE . ' com 64 dígitos hexadecimais (php registro.php chave).');
        }
        return hex2bin($texto);
    }

    /**
     * HMAC-SHA256 da chave sobre 'LNLN-1.0.2|uso|contexto|complemento', lido como inteiro de 256 bits, módulo $modulo.
     * O resto é calculado byte a byte: nenhum valor intermediário passa de 63 bits.
     */
    private static function derivar(#[\SensitiveParameter] ?string $chave, string $uso, string $contexto, string $complemento, int $modulo): int
    {
        $resumo = hash_hmac('sha256', 'LNLN-' . self::VERSAO . "|{$uso}|{$contexto}|{$complemento}", self::lerChave($chave), true);
        $resto = 0;
        foreach (unpack('C*', $resumo) as $byte) {
            $resto = ($resto * 256 + $byte) % $modulo;
        }
        return $resto;
    }

    /**
     * Gera um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema. A
     * unicidade NÃO é garantida aqui: use UNIQUE no banco e tente de novo em caso de colisão (Registro::emitir).
     *
     * $sorteio existe para testes; em uso normal, deixe sem valor.
     */
    public static function gerar(string $tipo, #[\SensitiveParameter] ?string $chave = null, ?string $sorteio = null): string
    {
        self::conferirTipo($tipo);
        $sorteio ??= random_bytes(16);
        if (strlen($sorteio) !== 16) {
            throw new InvalidArgumentException('O sorteio tem 16 bytes.');
        }
        return self::montar($tipo . self::pares(self::derivar($chave, 'id', $tipo, bin2hex($sorteio), self::POR_TIPO), 6));
    }

    /**
     * Tipo para uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra
     * classe, chama $aoColidir(tipo) e repete com a tentativa seguinte. Nunca devolve um tipo reservado.
     *
     * @param iterable<string> $usados
     */
    public static function sortearTipo(string $classe, iterable $usados, #[\SensitiveParameter] ?string $chave = null, ?callable $aoColidir = null): string
    {
        if (!preg_match('/^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*\z/', $classe)) {
            throw new InvalidArgumentException("Nome de classe inválido: '{$classe}'. Use minúsculas sem acento (ex.: pedido, vendas.pedido).");
        }
        $ocupados = [];
        foreach ($usados as $tipo) {
            $ocupados[$tipo] = true;
        }
        if (!array_diff(self::tiposSorteaveis(), array_keys($ocupados))) {
            throw new InvalidArgumentException('Registro cheio: os ' . self::SORTEAVEIS . ' tipos sorteáveis já têm dono. '
                . 'Para continuar, escolha um reservado (Z6 a Z9), que aceita várias classes.');
        }
        for ($tentativa = 0; ; $tentativa++) {
            $tipo = self::par(self::derivar($chave, 'tipo', $classe, (string) $tentativa, self::SORTEAVEIS));
            if (!isset($ocupados[$tipo])) {
                return $tipo;
            }
            if ($aoColidir) {
                $aoColidir($tipo);
            }
        }
    }

    /** @return list<string> Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados. */
    public static function tiposSorteaveis(): array
    {
        return array_map(self::par(...), range(0, self::SORTEAVEIS - 1));
    }

    // ------------------------------------------------------------ forma compacta e correção
    /** Forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits (BIGINT). */
    public static function paraInteiro(?string $valor): int
    {
        $r = self::validar($valor);
        if (!$r->valido) {
            throw new InvalidArgumentException("Identificador inválido: {$r->erro}.");
        }
        $n = 0;
        foreach (str_split(self::extrairDados($r->canonico), 2) as $par) {
            $n = $n * self::PARES + (ord($par[0]) - 65) * 9 + (int) $par[1] - 1;
        }
        return $n;
    }

    /** Identificador canônico a partir da forma compacta. */
    public static function deInteiro(int $n): string
    {
        if ($n < 0 || $n >= self::PARES * self::POR_TIPO) {
            throw new InvalidArgumentException('Inteiro fora do intervalo do LNLN.');
        }
        return self::montar(self::pares($n, 7));
    }

    /**
     * Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e
     * nunca corrija automaticamente.
     *
     * @return list<string>
     */
    public static function candidatosCorrecao(?string $valor): array
    {
        $c = self::normalizar($valor);
        if (!preg_match(self::REGEX_CANONICA, $c) || self::validar($c)->valido) {
            return [];
        }
        $saida = [];
        for ($i = 0; $i < 16; $i++) {
            foreach (str_split($i % 2 === 0 ? self::LETRAS : self::DIGITOS) as $ch) {
                $candidato = substr_replace($c, $ch, $i, 1);
                if ($ch !== $c[$i] && self::validar($candidato)->valido) {
                    $saida[] = $candidato;
                }
            }
        }
        return $saida;
    }
}
