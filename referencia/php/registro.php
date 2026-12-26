<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/**
 * Registro de tipos do LNLN 1.0.2: decide e guarda qual tipo (par LN) identifica cada classe/objeto.
 *
 * O tipo é sorteado a partir da chave do projeto (LNLN_CHAVE, no .env) e do nome da classe. Depois de atribuído, vale o
 * que está no arquivo: trocar ou perder a chave não muda nenhum tipo existente.
 *
 * Linha de comando (a opção --env lê a chave de um arquivo .env):
 *     php registro.php chave                                      cria uma chave para o .env
 *     php registro.php novo tipos.json                            começa o registro de um projeto novo
 *     php registro.php registrar tipos.json pedido cliente --env .env
 *     php registro.php registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
 *     php registro.php hifen tipos.json nao                       exibição geral: sim ou nao
 *     php registro.php hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
 *     php registro.php refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
 *     php registro.php conferir tipos.json                        sai com erro se houver conflito
 *     php registro.php listar tipos.json
 *
 * Não deixe este arquivo numa pasta pública do servidor. Pela web, ele não executa nada.
 * Sem dependências. Especificação: ../../LNLN.md, seção 5.
 */

declare(strict_types=1);

namespace Lnln;

use InvalidArgumentException;
use OutOfBoundsException;
use RuntimeException;
use stdClass;

require_once __DIR__ . '/lnln.php';

final class RegistroInvalido extends RuntimeException
{
    /** @param list<array{string, string}> $problemas */
    public function __construct(public readonly array $problemas)
    {
        parent::__construct(implode('; ', array_map(static fn (array $p): string => "{$p[0]}: {$p[1]}", $problemas)));
    }
}

/** O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando. */
final class RegistroAusente extends RuntimeException
{
    public function __construct(string $caminho)
    {
        parent::__construct("Registro não encontrado: {$caminho}. Recupere-o do git ou de um backup. Se ele não existe mais, "
            . 'refaça-o pelos códigos já gravados (refazer). Se o projeto está começando agora, crie um (novo).');
    }
}

final class UsoIncorreto extends RuntimeException
{
}

/** Registro aberto de um arquivo JSON. Recusa abrir ou gravar um registro com conflito. */
final class Registro
{
    /** Segundos à espera de outro processo que esteja registrando. */
    public static float $esperaTrava = 10.0;

    /** @var array<string, stdClass> */
    private array $itens = [];
    private bool $hifenGeral = true;
    /** @var callable(string): void */
    private $avisar;

    /** @param ?callable(string): void $avisar recebe os avisos de tipo já ocupado; sem ele, vão para o log de erros do PHP */
    public function __construct(private readonly string $caminho, #[\SensitiveParameter] private readonly ?string $chave = null, ?callable $avisar = null)
    {
        $this->avisar = $avisar ?? static function (string $texto): void {
            error_log($texto);
        };
        $this->ler();
    }

    /** Registro vazio de um projeto que está começando. Recusa se o arquivo já existir. */
    public static function criar(string $caminho, #[\SensitiveParameter] ?string $chave = null, ?callable $avisar = null): self
    {
        self::estrear($caminho, []);
        return new self($caminho, $chave, $avisar);
    }

    /**
     * Refaz um registro perdido a partir dos códigos já gravados: pares [classe, código]. Basta um código, ou só os 2
     * primeiros caracteres, de cada tipo que aparece em cada tabela. Não usa a chave.
     *
     * Duas situações dependem do programador; sem a decisão, nada é gravado:
     * - classe com mais de um tipo: $atuais ([classe => tipo]) diz qual segue em uso; os outros continuam ocupados por ela;
     * - tipo sorteável em mais de uma classe: com $compartilhar, elas passam a usar a tabela única.
     *
     * @param iterable<array{string, string}> $codigos
     * @param array<string, string> $atuais
     */
    public static function refazer(string $caminho, iterable $codigos, array $atuais = [], bool $compartilhar = false, #[\SensitiveParameter] ?string $chave = null, ?callable $avisar = null): self
    {
        $porClasse = $classesDoTipo = [];
        foreach ($codigos as [$classe, $valor]) {
            $codigo = Lnln::normalizar($valor);
            if (strlen($codigo) !== 2 && !($r = Lnln::validar($codigo))->valido) {
                throw new InvalidArgumentException("Código inválido em {$classe}: '{$valor}' ({$r->erro}).");
            }
            $tipo = substr($codigo, 0, 2);
            $porClasse[$classe][$tipo] = $tipo;
            $classesDoTipo[$tipo][$classe] = (string) $classe;
        }
        $repetidos = array_filter($classesDoTipo, static fn (array $c, int|string $t): bool => count($c) > 1 && !in_array($t, Lnln::TIPOS_RESERVADOS, true), ARRAY_FILTER_USE_BOTH);
        $duvidas = [];
        foreach ($porClasse as $classe => $tipos) {
            if (count($tipos) > 1 && !isset($atuais[$classe])) {
                $duvidas[] = "{$classe} tem os tipos " . implode(', ', $tipos) . ': escolha o atual';
            }
        }
        foreach ($atuais as $classe => $tipo) {
            if (!isset($porClasse[$classe][$tipo])) {
                $duvidas[] = "{$tipo} não é um tipo de {$classe}";
            }
        }
        if (!$compartilhar) {
            foreach ($repetidos as $tipo => $classes) {
                $duvidas[] = "{$tipo} está em " . implode(', ', $classes) . ': confirme o compartilhamento';
            }
        }
        if ($duvidas) {
            throw new InvalidArgumentException('Falta decidir. ' . implode('; ', $duvidas) . '.');
        }
        $dividem = array_merge([], ...array_values(array_map(array_values(...), $repetidos)));
        $itens = [];
        foreach ($porClasse as $classe => $tipos) {
            $tipo = $atuais[$classe] ?? reset($tipos);
            $item = ['classe' => (string) $classe, 'tipo' => $tipo];
            if (in_array($tipo, Lnln::TIPOS_RESERVADOS, true)) {
                $item['reservado'] = true;
            }
            if (in_array((string) $classe, $dividem, true)) {
                $item['compartilhado'] = true;
            }
            if ($anteriores = array_values(array_diff($tipos, [$tipo]))) {
                $item['anteriores'] = $anteriores;
            }
            $itens[] = (object) $item;
        }
        self::estrear($caminho, $itens);
        return new self($caminho, $chave, $avisar);
    }

    /** @param list<stdClass> $itens */
    private static function estrear(string $caminho, array $itens): void
    {
        self::comTrava($caminho, static function () use ($caminho, $itens): void {
            if (file_exists($caminho)) {
                throw new RuntimeException("{$caminho} já existe. Nada foi alterado.");
            }
            self::gravar($caminho, $itens, true);
        });
    }

    private function ler(): void
    {
        clearstatcache(true, $this->caminho);
        $texto = is_file($this->caminho) ? file_get_contents($this->caminho) : throw new RegistroAusente($this->caminho);
        if ($texto === false) {
            throw new RuntimeException("Não foi possível ler {$this->caminho}.");
        }
        $dados = json_decode($texto, false, 64, JSON_THROW_ON_ERROR);
        self::recusarConflito($dados);
        $this->hifenGeral = $dados->hifen ?? true;
        $this->itens = array_column($dados->tipos, null, 'classe');
    }

    /** Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira. */
    private static function comTrava(string $caminho, callable $acao): mixed
    {
        $trava = "{$caminho}.trava";
        $limite = microtime(true) + self::$esperaTrava;
        while (($arquivo = @fopen($trava, 'x')) === false) {
            if (!is_dir(dirname($trava)) || !is_writable(dirname($trava))) {
                throw new RuntimeException('Não é possível gravar em ' . dirname($trava) . '.');
            }
            if (microtime(true) > $limite) {
                throw new RuntimeException("Outro processo está registrando tipos. Se não houver nenhum, apague {$trava}.");
            }
            usleep(50_000);
        }
        fclose($arquivo);
        try {
            return $acao();
        } finally {
            unlink($trava);
        }
    }

    private static function recusarConflito(mixed $dados): void
    {
        if ($problemas = self::conferir($dados)) {
            throw new RegistroInvalido($problemas);
        }
    }

    /** @param list<stdClass> $itens */
    private static function gravar(string $caminho, array $itens, bool $hifen): void
    {
        self::recusarConflito((object) ['versao' => Lnln::VERSAO, 'hifen' => $hifen, 'tipos' => $itens]); // nada com conflito chega ao arquivo
        $lista = $itens ? "[\n" . implode(",\n", array_map(static fn (stdClass $i): string => '    ' . self::emLinha($i), $itens)) . "\n  ]" : '[]';
        $texto = "{\n  \"versao\": \"" . Lnln::VERSAO . "\",\n  \"hifen\": " . json_encode($hifen) . ",\n  \"tipos\": {$lista}\n}\n";
        if (file_put_contents("{$caminho}.novo", $texto) !== strlen($texto) || !rename("{$caminho}.novo", $caminho)) {
            throw new RuntimeException("Não foi possível gravar {$caminho}.");
        }
    }

    /** JSON numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam. */
    private static function emLinha(mixed $valor): string
    {
        if (is_array($valor)) {
            return '[' . implode(', ', array_map(self::emLinha(...), $valor)) . ']';
        }
        if ($valor instanceof stdClass) {
            $campos = [];
            foreach ($valor as $nome => $v) {
                $campos[] = json_encode($nome) . ': ' . self::emLinha($v);
            }
            return '{' . implode(', ', $campos) . '}';
        }
        return json_encode($valor, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    }

    // ------------------------------------------------------------ conferência
    /** @return list<string> */
    private static function tiposDoItem(stdClass $item): array
    {
        return [$item->tipo, ...($item->anteriores ?? [])];
    }

    private static function itemBemFormado(mixed $item): bool
    {
        if (!$item instanceof stdClass || !is_string($item->classe ?? null) || !is_string($item->tipo ?? null)) {
            return false;
        }
        $campos = get_object_vars($item);
        if (array_diff(array_map(strval(...), array_keys($campos)), ['classe', 'tipo', 'reservado', 'compartilhado', 'anteriores', 'hifen'])) {
            return false;
        }
        if (array_key_exists('hifen', $campos) && !is_bool($item->hifen)) {
            return false;
        }
        foreach (['reservado', 'compartilhado'] as $marca) {
            if (array_key_exists($marca, $campos) && $item->$marca !== true) {
                return false;
            }
        }
        if (!array_key_exists('anteriores', $campos)) {
            return true;
        }
        $antes = $item->anteriores; // lista não vazia, sem repetir nem incluir o tipo atual
        return is_array($antes) && $antes !== [] && $antes === array_filter($antes, is_string(...))
            && count(array_unique([$item->tipo, ...$antes], SORT_STRING)) === count($antes) + 1;
    }

    /**
     * Todos os problemas do registro, na ordem em que aparecem. Lista vazia = registro íntegro.
     *
     * @param mixed $registro o resultado de json_decode($texto), sem converter objetos em arrays
     * @return list<array{string, string}> pares [erro, detalhe]
     */
    public static function conferir(mixed $registro): array
    {
        $campos = $registro instanceof stdClass ? get_object_vars($registro) : [];
        if (($campos['versao'] ?? null) !== Lnln::VERSAO || !is_array($campos['tipos'] ?? null)
            || (array_key_exists('hifen', $campos) && !is_bool($campos['hifen'])) || array_diff_key($campos, ['versao' => 0, 'hifen' => 0, 'tipos' => 0])) {
            return [['ESTRUTURA_INVALIDA', 'esperado {"versao": "' . Lnln::VERSAO . '", "tipos": [...]} e, se quiser, "hifen": true ou false']];
        }
        $problemas = $porClasse = $donos = [];
        foreach ($campos['tipos'] as $i => $item) {
            if (!self::itemBemFormado($item)) {
                $problemas[] = ['ESTRUTURA_INVALIDA', 'item ' . ($i + 1)];
                continue;
            }
            [$classe, $tipo, $compartilha] = [$item->classe, $item->tipo, isset($item->compartilhado)];
            if (!preg_match('/^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*\z/', $classe)) {
                $problemas[] = ['CLASSE_INVALIDA', $classe];
            }
            if (isset($porClasse[$classe])) {
                $problemas[] = ['CLASSE_DUPLICADA', "{$classe} aparece com {$porClasse[$classe]} e {$tipo}"];
            }
            $porClasse[$classe] ??= $tipo;
            $reservado = in_array($tipo, Lnln::TIPOS_RESERVADOS, true);
            if ($reservado !== isset($item->reservado) && preg_match('/^[A-Z][1-9]\z/', $tipo)) {
                $problemas[] = ['TIPO_RESERVADO', "{$classe} usa {$tipo} " . ($reservado ? 'sem a marca "reservado": true' : 'marcado como reservado, mas ele é um tipo comum')];
            }
            foreach (self::tiposDoItem($item) as $t) {
                if (!preg_match('/^[A-Z][1-9]\z/', $t)) {
                    $problemas[] = ['TIPO_INVALIDO', "{$classe} usa '{$t}'"];
                }
                [$dono, $donoCompartilha] = $donos[$t] ??= [$classe, $compartilha];
                if ($dono !== $classe && !in_array($t, Lnln::TIPOS_RESERVADOS, true) && !($compartilha && $donoCompartilha)) {
                    $problemas[] = ['TIPO_DUPLICADO', "{$t} pertence a {$dono} e a {$classe}"];
                }
            }
        }
        return $problemas;
    }

    // ------------------------------------------------------------ tipos
    private function item(string $classe): stdClass
    {
        return $this->itens[$classe] ?? throw new OutOfBoundsException("classe não registrada: '{$classe}'");
    }

    /** @return array<string, string> Tipo atual de cada classe, na ordem do registro. */
    public function tipos(): array
    {
        return array_map(static fn (stdClass $i): string => $i->tipo, $this->itens);
    }

    /** Tipo atual de uma classe registrada; OutOfBoundsException se ela não estiver no registro. */
    public function tipo(string $classe): string
    {
        return $this->item($classe)->tipo;
    }

    /** @return list<string> Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe. */
    public function anteriores(string $classe): array
    {
        return $this->item($classe)->anteriores ?? [];
    }

    /** @return list<string> Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca. */
    public function classes(string $valor): array
    {
        $tipo = Lnln::extrairTipo($valor);
        return array_keys(array_filter($this->itens, static fn (stdClass $i): bool => in_array($tipo, self::tiposDoItem($i), true)));
    }

    /** Verdadeiro se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido). */
    public function usaTabelaUnica(string $classe): bool
    {
        $item = $this->item($classe);
        return isset($item->reservado) || isset($item->compartilhado);
    }

    /**
     * Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
     *
     * Sem $reservado, o tipo é sorteado; se o sorteado já tiver dono, avisa e sorteia o próximo. Com $reservado
     * ('Z6' a 'Z9'), usa esse tipo, que pode já servir a outras classes.
     */
    public function registrar(string $classe, ?string $reservado = null): string
    {
        if ($reservado !== null && !in_array($reservado, Lnln::TIPOS_RESERVADOS, true)) {
            throw new InvalidArgumentException("{$reservado} não é um tipo reservado. Só " . implode(', ', Lnln::TIPOS_RESERVADOS) . ' podem ser escolhidos.');
        }
        return self::comTrava($this->caminho, function () use ($classe, $reservado): string {
            $this->ler(); // outro processo pode ter gravado desde a abertura
            if (isset($this->itens[$classe])) {
                $atual = $this->tipo($classe);
                if ($reservado !== null && $reservado !== $atual) {
                    throw new InvalidArgumentException("{$classe} já tem o tipo {$atual}, que não pode mudar.");
                }
                return $atual;
            }
            if ($reservado !== null && ($outras = $this->classes($reservado))) {
                ($this->avisar)("Aviso: {$reservado} também é o tipo de " . implode(', ', $outras) . '. A tabela única impede códigos iguais entre elas.');
            }
            $donos = [];
            foreach ($this->itens as $item) {
                foreach (self::tiposDoItem($item) as $t) {
                    $donos[$t] = $item->classe;
                }
            }
            $tipo = $reservado ?? Lnln::sortearTipo($classe, array_keys($donos), $this->chave, function (string $t) use ($donos, $classe): void {
                ($this->avisar)("Aviso: {$t} já pertence a {$donos[$t]}. Sorteando o próximo tipo para {$classe}.");
            });
            $novo = (object) (['classe' => $classe, 'tipo' => $tipo] + ($reservado !== null ? ['reservado' => true] : []));
            self::gravar($this->caminho, [...array_values($this->itens), $novo], $this->hifenGeral);
            $this->itens[$classe] = $novo;
            return $tipo;
        });
    }

    // ------------------------------------------------------------ códigos
    public function gerar(string $classe): string
    {
        return Lnln::gerar($this->tipo($classe), $this->chave);
    }

    /**
     * Gera e grava um código, sorteando outro se o banco recusar. $gravar($codigo, $naTabelaUnica) deve, numa só
     * transação, inserir na tabela da classe e, se $naTabelaUnica, também em lnln_emitido; devolve false (com a
     * transação desfeita) quando a restrição de unicidade recusar. Outros erros do banco devem ser lançados.
     *
     * @param callable(string, bool): bool $gravar
     */
    public function emitir(string $classe, callable $gravar, int $tentativas = 5): string
    {
        for ($i = 0; $i < $tentativas; $i++) {
            if ($gravar($codigo = $this->gerar($classe), $this->usaTabelaUnica($classe))) {
                return $codigo;
            }
        }
        throw new RuntimeException("{$tentativas} códigos seguidos de {$classe} já existiam. Verifique o gerador e o banco.");
    }

    /** Valida a estrutura. Se o tipo não for da classe (ou, sem classe, de nenhuma), só avisa. */
    public function validar(?string $valor, ?string $classe = null): ResultadoValidacao
    {
        $itens = $classe === null ? array_values($this->itens) : [$this->item($classe)];
        return Lnln::validar($valor, array_merge([], ...array_map(self::tiposDoItem(...), $itens)));
    }

    // ------------------------------------------------------------ exibição
    /**
     * Exibição com ou sem hífen: sem $classe, muda o padrão geral; com $classe, só o dela (null volta a seguir o geral).
     * Pode mudar a qualquer momento, porque não altera nenhum código gravado.
     */
    public function definirHifen(?bool $hifen, ?string $classe = null): void
    {
        if ($classe === null && $hifen === null) {
            throw new InvalidArgumentException('O padrão geral precisa ser com ou sem hífen.');
        }
        self::comTrava($this->caminho, function () use ($hifen, $classe): void {
            $this->ler();
            if ($classe !== null) {
                $campos = get_object_vars($this->item($classe));
                unset($campos['hifen']);
                $this->itens[$classe] = (object) ($campos + ($hifen === null ? [] : ['hifen' => $hifen]));
            } else {
                $this->hifenGeral = $hifen;
            }
            self::gravar($this->caminho, array_values($this->itens), $this->hifenGeral);
        });
    }

    /** O que vale para a classe: a configuração dela ou, se não houver, a geral. */
    public function mostraHifen(?string $classe = null): bool
    {
        return $this->itens[$classe ?? '']->hifen ?? $this->hifenGeral;
    }

    /**
     * Código como deve aparecer na tela. Sem $classe, ela é deduzida do tipo; num tipo com várias classes não há como
     * deduzir, e vale a configuração geral.
     */
    public function exibir(string $valor, ?string $classe = null): string
    {
        if ($classe === null && count($possiveis = $this->classes($valor)) === 1) {
            $classe = $possiveis[0];
        }
        return Lnln::formatar($valor, $this->mostraHifen($classe));
    }
}

/** Linha de comando. Códigos de saída: 0 certo, 1 recusado, 2 comando escrito errado. */
final class Comando
{
    /** opções aceitas (true = pede valor), mínimo e máximo de argumentos */
    private const ACOES = [
        'chave' => [[], 0, 0],
        'novo' => [[], 1, 1],
        'registrar' => [['env' => true, 'reservado' => true], 2, PHP_INT_MAX],
        'refazer' => [['atual' => true, 'compartilhar' => false], 2, 2],
        'hifen' => [[], 2, PHP_INT_MAX],
        'conferir' => [[], 1, 1],
        'listar' => [[], 1, 1],
    ];

    /**
     * @param list<string> $argv sem o nome do programa
     * @param ?resource $saida
     * @param ?resource $erros
     */
    public static function rodar(array $argv, $saida = null, $erros = null): int
    {
        $saida ??= STDOUT;
        $erros ??= STDERR;
        try {
            foreach (self::executar($argv, static fn (string $texto) => fwrite($erros, "{$texto}\n")) as $linha) {
                fwrite($saida, "{$linha}\n");
            }
            return 0;
        } catch (UsoIncorreto $erro) {
            fwrite($erros, "Erro: {$erro->getMessage()}\n");
            return 2;
        } catch (InvalidArgumentException | OutOfBoundsException | RuntimeException | \JsonException $erro) {
            fwrite($erros, "Erro: {$erro->getMessage()}\n");
            return 1;
        }
    }

    /** @return iterable<string> */
    private static function executar(array $argv, callable $avisar): iterable
    {
        $acao = array_shift($argv) ?? '';
        if (!isset(self::ACOES[$acao])) {
            throw new UsoIncorreto('Uso: php registro.php ' . implode('|', array_keys(self::ACOES)) . ' ... (veja o começo do arquivo)');
        }
        [$aceitas, $minimo, $maximo] = self::ACOES[$acao];
        [$opcoes, $args] = self::separar($argv, $aceitas);
        if (count($args) < $minimo || count($args) > $maximo) {
            throw new UsoIncorreto("{$acao}: quantidade de argumentos incorreta (veja o começo do arquivo)");
        }
        if ($acao === 'chave') {
            return [Lnln::VARIAVEL_CHAVE . '=' . Lnln::novaChave()];
        }
        $arquivo = array_shift($args);
        if ($acao === 'novo') {
            Registro::criar($arquivo);
            return ["Registro novo: {$arquivo}. Versione este arquivo junto com o código."];
        }
        $registro = $acao === 'refazer'
            ? Registro::refazer($arquivo, self::lerCodigos($args[0]), self::paresAtuais($opcoes['atual'] ?? []), isset($opcoes['compartilhar']))
            : new Registro($arquivo, self::chaveDoEnv($opcoes['env'][0] ?? null), $avisar);
        if ($acao === 'registrar') {
            $reservado = $opcoes['reservado'][0] ?? null;
            if ($reservado !== null && count($args) > 1) {
                throw new InvalidArgumentException('Com --reservado, informe uma classe por vez.');
            }
            foreach ($args as $classe) {
                $registro->registrar($classe, $reservado);
            }
        }
        if ($acao === 'hifen') {
            $escolhas = ['sim' => true, 'nao' => false, 'geral' => null];
            $valor = array_shift($args);
            if (!array_key_exists($valor, $escolhas)) {
                throw new UsoIncorreto('hifen: use sim, nao ou geral');
            }
            foreach ($args ?: [null] as $classe) {
                $registro->definirHifen($escolhas[$valor], $classe);
            }
        }
        $classes = array_keys($registro->tipos());
        if ($acao === 'conferir') {
            $unica = array_filter($classes, $registro->usaTabelaUnica(...));
            $tipos = array_merge([], ...array_map(static fn (string $c): array => [$registro->tipo($c), ...$registro->anteriores($c)], $classes));
            $sorteados = count(array_unique(array_diff($tipos, Lnln::TIPOS_RESERVADOS)));
            return ["Registro íntegro: {$sorteados} de " . Lnln::SORTEAVEIS . ' tipos sorteáveis em uso; classes que usam a tabela única: ' . (implode(', ', $unica) ?: 'nenhuma') . '.'];
        }
        return array_map(static fn (string $c): string => self::descrever($registro, $c), $classes);
    }

    /** @return array{array<string, list<string>>, list<string>} */
    private static function separar(array $argv, array $aceitas): array
    {
        $opcoes = $args = [];
        while ($argv) {
            $a = array_shift($argv);
            if (!str_starts_with($a, '--')) {
                $args[] = $a;
                continue;
            }
            [$nome, $valor] = explode('=', substr($a, 2), 2) + [1 => null];
            if (!isset($aceitas[$nome]) || (!$aceitas[$nome] && $valor !== null)) {
                throw new UsoIncorreto("opção desconhecida: {$a}");
            }
            if ($aceitas[$nome] && ($valor ??= array_shift($argv)) === null) {
                throw new UsoIncorreto("--{$nome} pede um valor");
            }
            $opcoes[$nome][] = $valor ?? '';
        }
        return [$opcoes, $args];
    }

    /** @return list<string> */
    private static function linhas(string $caminho): array
    {
        $texto = @file_get_contents($caminho === '-' ? 'php://stdin' : $caminho);
        return $texto === false ? throw new RuntimeException("Não foi possível ler {$caminho}.") : preg_split('/\r?\n/', $texto);
    }

    private static function chaveDoEnv(?string $caminho): ?string
    {
        foreach ($caminho === null ? [] : self::linhas($caminho) as $linha) {
            if (preg_match('/^(?:export )?\s*' . Lnln::VARIAVEL_CHAVE . '\s*=(.*)$/', $linha, $m)) {
                return trim(trim($m[1]), '\'"');
            }
        }
        return $caminho === null ? null : '';
    }

    /** @return list<array{string, string}> */
    private static function lerCodigos(string $origem): array
    {
        $linhas = array_values(array_filter(self::linhas($origem), static fn (string $l): bool => $l !== ''));
        $pares = array_map(static fn (string $l): array => array_map(trim(...), str_getcsv($l, ',', '"', '')), $linhas);
        foreach ($pares as $i => $par) {
            if (count($par) !== 2) {
                throw new InvalidArgumentException("{$origem}, linha " . ($i + 1) . ': esperado "classe,código".');
            }
        }
        return $pares ?: throw new InvalidArgumentException("{$origem} está vazio: não há códigos para refazer o registro.");
    }

    /** @return array<string, string> */
    private static function paresAtuais(array $textos): array
    {
        $pares = [];
        foreach ($textos as $texto) {
            if (!str_contains($texto, '=')) {
                throw new UsoIncorreto('--atual: use classe=tipo, por exemplo pedido=Q9');
            }
            [$classe, $tipo] = explode('=', $texto, 2);
            $pares[$classe] = $tipo;
        }
        return $pares;
    }

    private static function descrever(Registro $registro, string $classe): string
    {
        $notas = in_array($registro->tipo($classe), Lnln::TIPOS_RESERVADOS, true) ? ['reservado'] : [];
        if ($registro->usaTabelaUnica($classe)) {
            $notas[] = 'tabela única';
        }
        if ($antes = $registro->anteriores($classe)) {
            $notas[] = 'antes: ' . implode(', ', $antes);
        }
        return "{$registro->tipo($classe)} {$classe}" . ($notas ? ' (' . implode('; ', $notas) . ')' : '') . ($registro->mostraHifen($classe) ? ' com hífen' : ' sem hífen');
    }
}

if (PHP_SAPI === 'cli' && realpath($_SERVER['SCRIPT_FILENAME'] ?? '') === __FILE__) {
    exit(Comando::rodar(array_slice($_SERVER['argv'], 1)));
}
