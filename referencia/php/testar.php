<?php
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Testes do motor e do registro, os mesmos de ../python/test_lnln.py.  Rodar:  php testar.php

declare(strict_types=1);

use Lnln\ChaveInvalida;
use Lnln\Comando;
use Lnln\Lnln;
use Lnln\Registro;
use Lnln\RegistroAusente;
use Lnln\RegistroInvalido;

require __DIR__ . '/registro.php';
require __DIR__ . '/mini_teste.php';

// Objetos continuam objetos: o registro precisa distinguir {} de [].
$V = json_decode(file_get_contents(__DIR__ . '/../../vetores-teste.json'), false, 64, JSON_THROW_ON_ERROR);
define('CHAVE', $V->chave_de_teste);
$EXEMPLO = $V->validos[0]->canonico;
putenv('LNLN_CHAVE');
unset($_ENV['LNLN_CHAVE']);

// ---------------------------------------------------------------- motor
teste('constantes normativas iguais às dos vetores', function () use ($V) {
    igual([Lnln::VERSAO, Lnln::PESOS, Lnln::MODULO, Lnln::TIPOS_RESERVADOS], [$V->versao_especificacao, $V->pesos, $V->modulo, $V->tipos_reservados]);
    igual(Lnln::POR_TIPO, Lnln::PARES ** 6);
});

teste('vetores válidos', function () use ($V) {
    foreach ($V->validos as $v) {
        igual(Lnln::montar($v->dados_14), $v->canonico);
        igual(Lnln::formatar($v->canonico), $v->formatado);
        igual(Lnln::extrairTipo($v->formatado), $v->tipo);
        igual(Lnln::extrairDados($v->formatado), $v->dados_14);
        igual(Lnln::validar($v->formatado)->valido, true);
        igual((string) Lnln::paraInteiro($v->formatado), $v->inteiro);
        igual(Lnln::deInteiro((int) $v->inteiro), $v->canonico);
    }
    recusa(fn () => Lnln::paraInteiro('X'), InvalidArgumentException::class);
    recusa(fn () => Lnln::deInteiro(234 ** 7), InvalidArgumentException::class);
    recusa(fn () => Lnln::deInteiro(-1), InvalidArgumentException::class);
});

teste('vetores inválidos com código de erro', function () use ($V) {
    foreach ($V->invalidos as $v) {
        igual(Lnln::validar($v->entrada)->erro, $v->erro, $v->entrada);
    }
    igual(Lnln::validar(null)->erro, Lnln::TAMANHO_INVALIDO);
});

teste('normalização e tipo esperado', function () use ($V, $EXEMPLO) {
    foreach ($V->normalizacao as $v) {
        igual(Lnln::validar($v->entrada)->canonico, $v->canonico);
    }
    foreach ($V->tipo_esperado as $v) {
        $r = Lnln::validar($v->entrada, $v->tipo_esperado);
        igual([$r->valido, $r->aviso], [true, $v->aviso]);
    }
    foreach (['', 'q9', "Q9\n", ['']] as $tipo) {
        recusa(fn () => Lnln::validar($EXEMPLO, $tipo), InvalidArgumentException::class);
    }
});

teste('toda troca de um caractere e toda transposição são detectadas', function () use ($V) {
    foreach ($V->validos as $v) {
        $s = $v->canonico;
        for ($i = 0; $i < 16; $i++) {
            foreach (str_split(Lnln::LETRAS . Lnln::DIGITOS . '0') as $ch) {
                if ($ch !== $s[$i]) {
                    igual(Lnln::validar(substr_replace($s, $ch, $i, 1))->valido, false);
                }
            }
            for ($j = $i + 1; $j < 16; $j++) {
                if ($s[$i] !== $s[$j]) {
                    $t = $s;
                    [$t[$i], $t[$j]] = [$s[$j], $s[$i]];
                    igual(Lnln::validar($t)->valido, false);
                }
            }
        }
    }
});

teste('tipos e identificadores derivados da chave', function () use ($V) {
    foreach ($V->derivacao_tipo as $v) {
        igual(Lnln::sortearTipo($v->classe, $v->usados, CHAVE), $v->tipo);
    }
    foreach ($V->derivacao_tipo_outra_chave->tipos as $v) {
        igual(Lnln::sortearTipo($v->classe, [], $V->derivacao_tipo_outra_chave->chave), $v->tipo);
    }
    foreach ($V->derivacao_id as $v) {
        igual(Lnln::gerar($v->tipo, CHAVE, hex2bin($v->sorteio_hex)), $v->canonico);
    }
    $todos = Lnln::tiposSorteaveis();
    igual([count($todos), array_intersect($todos, Lnln::TIPOS_RESERVADOS)], [230, []]);
    recusa(fn () => Lnln::sortearTipo('pedido', $todos, CHAVE), InvalidArgumentException::class, '/cheio/');
    igual(Lnln::sortearTipo('pedido', array_slice($todos, 1), CHAVE), 'A1');
});

teste('registro: cada conflito é apontado', function () use ($V) {
    foreach ($V->registros as $v) {
        igual(array_column(Registro::conferir($v->registro), 0), $v->erros);
    }
    igual(Registro::conferir(null)[0][0], 'ESTRUTURA_INVALIDA');
});

teste('geração: válidos, sem repetir, tipo preservado', function () {
    $codigos = array_map(fn () => Lnln::gerar('R1', CHAVE), range(1, 300));
    igual(count(array_unique($codigos)), 300);
    foreach ($codigos as $codigo) {
        igual([Lnln::validar($codigo, 'R1')->valido, Lnln::validar($codigo, 'R1')->aviso], [true, null]);
    }
    foreach (['R0', '1R', 'r1', 'R', 'R11', '11', '', "R1\n"] as $tipo) {
        recusa(fn () => Lnln::gerar($tipo, CHAVE), InvalidArgumentException::class);
    }
});

teste('chave obrigatória, sem padrão, e nunca exibida', function () {
    $quase = substr(CHAVE, 1) . 'g';
    foreach ([null, '', 'abc', substr(CHAVE, 1), $quase, CHAVE . "\n"] as $chave) {
        $erro = recusa(fn () => Lnln::gerar('R1', $chave), ChaveInvalida::class);
        igual(str_contains((string) $erro, substr($quase, 0, 8)), false, 'a chave apareceu no erro');
    }
    putenv('LNLN_CHAVE=' . CHAVE);
    igual(Lnln::validar(Lnln::gerar('R1'))->valido, true);
    putenv('LNLN_CHAVE');
    casa('/^[0-9a-f]{64}\z/', Lnln::novaChave());
});

teste('candidatos de correção incluem o original', function () use ($EXEMPLO) {
    $errado = substr($EXEMPLO, 0, -1) . (str_ends_with($EXEMPLO, '1') ? '2' : '1');
    igual(in_array($EXEMPLO, Lnln::candidatosCorrecao($errado), true), true);
    igual(Lnln::candidatosCorrecao($EXEMPLO), []);
});

// ---------------------------------------------------------------- registro
/** Teste numa pasta temporária: recebe o caminho do registro e um avisador que guarda os textos em $avisos. */
function naPasta(string $nome, callable $corpo): void
{
    teste($nome, function () use ($corpo) {
        $pasta = sys_get_temp_dir() . '/lnln-' . bin2hex(random_bytes(6));
        mkdir($pasta);
        try {
            $corpo("{$pasta}/tipos.json", $pasta);
        } finally {
            foreach (arquivos($pasta) as $a) {
                unlink("{$pasta}/{$a}");
            }
            rmdir($pasta);
        }
    });
}

function arquivos(string $pasta): array
{
    return array_values(array_diff(scandir($pasta), ['.', '..']));
}

$calado = static function (string $texto): void {
};

naPasta('registrar é estável e não repete; esgotado, falha sem usar reservado', function ($arquivo) use ($calado) {
    $r = Registro::criar($arquivo, CHAVE, $calado);
    $tipos = array_map(fn ($i) => $r->registrar("classe_{$i}"), range(0, 229));
    $ordenados = $tipos;
    sort($ordenados);
    igual($ordenados, Lnln::tiposSorteaveis());
    recusa(fn () => $r->registrar('mais_uma'), InvalidArgumentException::class, '/cheio.*escolha um reservado/');
    $reaberto = new Registro($arquivo, Lnln::novaChave(), $calado); // outra chave não muda o que já existe
    igual(array_values($reaberto->tipos()), $tipos);
    igual($reaberto->registrar('classe_7'), $tipos[7]);
    igual([$r->registrar('extra_1', 'Z6'), $r->registrar('extra_2', 'Z6')], ['Z6', 'Z6']);
});

naPasta('trocar ou perder a chave não afeta o que já foi distribuído', function ($arquivo) use ($calado) {
    $antes = Registro::criar($arquivo, CHAVE, $calado);
    $ids = [];
    for ($i = 0; $i < 40; $i++) {
        $antes->registrar("classe_{$i}");
        $ids["classe_{$i}"] = $antes->gerar("classe_{$i}");
    }
    $depois = new Registro($arquivo, Lnln::novaChave(), $calado);
    for ($i = 0; $i < 40; $i++) {
        $depois->registrar("nova_{$i}");
    }
    igual(count(array_unique($depois->tipos())), 80);
    foreach ($ids as $classe => $id) {
        igual([$depois->tipo($classe), $depois->validar($id, $classe)->aviso], [$antes->tipo($classe), null]);
    }
    igual((new Registro($arquivo, ''))->registrar('classe_0'), $antes->tipo('classe_0'));
});

naPasta('tipo com dono: avisa e sorteia o próximo', function ($arquivo) use ($V) {
    [$primeiro, $segundo] = array_column(array_values(array_filter($V->derivacao_tipo, fn ($v) => $v->classe === 'pedido')), 'tipo');
    file_put_contents($arquivo, json_encode(['versao' => Lnln::VERSAO, 'tipos' => [['classe' => 'antiga', 'tipo' => $primeiro]]]));
    $avisos = [];
    $r = new Registro($arquivo, CHAVE, function (string $t) use (&$avisos) { $avisos[] = $t; });
    igual($r->registrar('pedido'), $segundo);
    casa("/{$primeiro} já pertence a antiga/", $avisos[0]);
});

naPasta('reservado: só por escolha, serve a várias classes, e o ID ainda depende da chave', function ($arquivo) {
    $avisos = [];
    $avisar = function (string $t) use (&$avisos) { $avisos[] = $t; };
    $r = Registro::criar($arquivo, '', $avisar); // escolher não sorteia, então não usa a chave
    igual($r->registrar('sistema', 'Z9'), 'Z9');
    casa('/"reservado": true/', file_get_contents($arquivo));
    foreach ([['sistema', 'Z8'], ['outra', 'A1'], ['outra', 'Z5']] as [$classe, $tipo]) {
        recusa(fn () => $r->registrar($classe, $tipo), InvalidArgumentException::class);
    }
    $r->registrar('auditoria', 'Z9');
    casa('/Z9 também é o tipo de sistema.*tabela única/', $avisos[0]);
    recusa(fn () => $r->gerar('sistema'), ChaveInvalida::class);
    $r = new Registro($arquivo, CHAVE);
    $id = $r->gerar('sistema');
    igual([$r->classes($id), $r->validar($id, 'auditoria')->aviso], [['sistema', 'auditoria'], null]);
});

naPasta('registros simultâneos, em processos diferentes, não se perdem', function ($arquivo, $pasta) {
    Registro::criar($arquivo, CHAVE);
    $codigo = 'require $argv[1]; $r = new Lnln\Registro($argv[2], $argv[3], fn () => null); echo "pronto\n"; fgets(STDIN);'
        . 'for ($i = 0; $i < 10; $i++) { $r->registrar("p{$argv[4]}_{$i}"); }';
    $processos = $canos = [];
    foreach (range(0, 3) as $n) {
        $processos[$n] = proc_open([PHP_BINARY, '-r', $codigo, '--', __DIR__ . '/registro.php', $arquivo, CHAVE, (string) $n], [['pipe', 'r'], ['pipe', 'w'], STDERR], $canos[$n]);
    }
    foreach ($canos as $c) {
        igual(fgets($c[1]), "pronto\n"); // todos abriram o arquivo vazio
    }
    foreach ($canos as $c) {
        fwrite($c[0], "\n");
    }
    foreach ($processos as $n => $p) {
        stream_get_contents($canos[$n][1]);
        array_map(fclose(...), $canos[$n]);
        igual(proc_close($p), 0);
    }
    $tipos = (new Registro($arquivo))->tipos();
    igual([count($tipos), count(array_unique($tipos)), arquivos($pasta)], [40, 40, ['tipos.json']]);
});

naPasta('trava abandonada é apontada', function ($arquivo) {
    $r = Registro::criar($arquivo, CHAVE);
    touch("{$arquivo}.trava");
    $espera = Registro::$esperaTrava;
    Registro::$esperaTrava = 0;
    try {
        recusa(fn () => $r->registrar('pedido'), RuntimeException::class, '/apague .*trava/');
    } finally {
        Registro::$esperaTrava = $espera;
    }
    igual((new Registro($arquivo))->tipos(), []);
});

naPasta('gerar, validar e emitir por classe', function ($arquivo) use ($calado) {
    $r = Registro::criar($arquivo, CHAVE, $calado);
    $r->registrar('pedido');
    $r->registrar('cliente');
    $r->registrar('sistema', 'Z9');
    $id = $r->gerar('pedido');
    igual([$r->validar($id)->aviso, $r->validar($id, 'pedido')->aviso, $r->classes($id)], [null, null, ['pedido']]);
    igual([$r->validar($id, 'cliente')->valido, $r->validar($id, 'cliente')->aviso], [true, Lnln::TIPO_DIFERENTE]);
    recusa(fn () => $r->gerar('nao_registrada'), OutOfBoundsException::class);
    $recebidos = [];
    $emitido = $r->emitir('sistema', function (string $c, bool $unica) use (&$recebidos) {
        $recebidos[] = $c;
        igual($unica, true);
        return count($recebidos) === 3;
    });
    igual([count(array_unique($recebidos)), end($recebidos)], [3, $emitido]);
    recusa(fn () => $r->emitir('pedido', fn () => false), RuntimeException::class, '/já existiam/');
    $vezes = 0;
    recusa(function () use ($r, &$vezes) {
        $r->emitir('pedido', function () use (&$vezes) { $vezes++; throw new DomainException('banco'); });
    }, DomainException::class);
    igual($vezes, 1); // outro erro do banco não é colisão
});

naPasta('registro ausente: para, orienta e não cria outro sozinho', function ($arquivo, $pasta) {
    recusa(fn () => new Registro($arquivo, CHAVE), RegistroAusente::class, '/git.*refazer.*novo/');
    $r = Registro::criar($arquivo, CHAVE);
    $r->registrar('pedido');
    unlink($arquivo); // sumiu com o sistema aberto
    recusa(fn () => $r->registrar('cliente'), RegistroAusente::class);
    igual(arquivos($pasta), []);
    Registro::criar($arquivo, CHAVE);
    recusa(fn () => Registro::criar($arquivo, CHAVE), RuntimeException::class, '/já existe/');
});

naPasta('refazer pelos códigos gravados, sem a chave', function ($arquivo) use ($calado) {
    $original = Registro::criar($arquivo, CHAVE, $calado);
    for ($i = 0; $i < 20; $i++) {
        $original->registrar("classe_{$i}");
    }
    $original->registrar('sistema', 'Z9');
    $original->registrar('auditoria', 'Z9');
    $gravados = [];
    foreach (array_keys($original->tipos()) as $c) {
        array_push($gravados, [$c, $original->gerar($c)], [$c, Lnln::formatar($original->gerar($c))]);
    }
    $texto = file_get_contents($arquivo);
    unlink($arquivo);
    Registro::refazer($arquivo, $gravados);
    igual(file_get_contents($arquivo), $texto);
    recusa(fn () => Registro::refazer($arquivo, $gravados), RuntimeException::class, '/já existe/');
});

naPasta('refazer só grava depois das decisões', function ($arquivo, $pasta) use ($calado) {
    $gravados = [['pedido', 'Q9'], ['pedido', 'B3'], ['cliente', 'B3'], ['produto', 'E5']];
    recusa(fn () => Registro::refazer($arquivo, $gravados), InvalidArgumentException::class, '/pedido tem os tipos Q9, B3.*B3 está em pedido, cliente/');
    foreach ([['pedido' => 'A1'], ['nao_existe' => 'Q9', 'pedido' => 'Q9']] as $atuais) {
        recusa(fn () => Registro::refazer($arquivo, $gravados, $atuais, true), InvalidArgumentException::class, '/não é um tipo de/');
    }
    foreach (['Q9N5-S3F4-V6F3-Z3K6', 'K12WF22MT5RQ7L', ''] as $ruim) {
        recusa(fn () => Registro::refazer($arquivo, [['pedido', $ruim]]), InvalidArgumentException::class, '/Código inválido em pedido/');
    }
    igual(arquivos($pasta), []);
    $r = Registro::refazer($arquivo, $gravados, ['pedido' => 'Q9'], true, CHAVE, $calado);
    igual($r->tipos(), ['pedido' => 'Q9', 'cliente' => 'B3', 'produto' => 'E5']);
    igual([$r->anteriores('pedido'), array_map($r->usaTabelaUnica(...), ['pedido', 'cliente', 'produto'])], [['B3'], [true, true, false]]);
    igual($r->validar(Lnln::montar('B3' . str_repeat('A1', 6)), 'pedido')->aviso, null); // tipo antigo segue reconhecido
    for ($i = 0; $i < 227; $i++) {
        $r->registrar("classe_{$i}"); // Q9, B3 e E5 nunca voltam ao sorteio
    }
    $vezes = array_count_values($r->tipos());
    igual([$vezes['Q9'], $vezes['B3'], $vezes['E5']], [1, 1, 1]);
});

naPasta('hífen geral e por classe, sem mudar o que se grava', function ($arquivo) use ($V, $calado) {
    $r = Registro::criar($arquivo, CHAVE, $calado);
    $r->registrar('pedido');
    $r->registrar('cliente');
    $r->definirHifen(false);
    $r->definirHifen(true, 'pedido');
    $r->registrar('produto'); // registrar não apaga a configuração
    igual(array_map((new Registro($arquivo))->mostraHifen(...), ['pedido', 'cliente', 'produto', null]), [true, false, false, false]);
    $id = $r->gerar('pedido');
    casa(Lnln::REGEX_CANONICA, $id);
    igual($r->exibir($id), Lnln::formatar($id));
    $r->definirHifen(null, 'pedido');
    igual($r->exibir($id), $id);
    recusa(fn () => $r->definirHifen(true, 'nao_registrada'), OutOfBoundsException::class);
    recusa(fn () => $r->definirHifen(null), InvalidArgumentException::class);
    foreach ($V->exibicao as $v) {
        file_put_contents($arquivo, json_encode($v->registro));
        igual((new Registro($arquivo))->exibir($v->entrada, $v->classe), $v->exibido);
    }
});

naPasta('recusa abrir arquivo com conflito ou que não é JSON', function ($arquivo) use ($V) {
    $ruim = array_values(array_filter($V->registros, fn ($v) => ($v->erros[0] ?? '') === 'TIPO_DUPLICADO'))[0];
    file_put_contents($arquivo, json_encode($ruim->registro));
    recusa(fn () => new Registro($arquivo), RegistroInvalido::class, '/TIPO_DUPLICADO/');
    file_put_contents($arquivo, '{');
    recusa(fn () => new Registro($arquivo), JsonException::class);
});

naPasta('linha de comando', function ($arquivo, $pasta) {
    file_put_contents($env = "{$pasta}/.env", "OUTRA=1\nLNLN_CHAVE=\"" . CHAVE . "\"\n");
    $csv = "{$pasta}/codigos.csv";
    $rodar = function (string ...$args): array {
        $saida = fopen('php://memory', 'w+');
        $codigo = Comando::rodar($args, $saida, $saida);
        rewind($saida);
        return [$codigo, stream_get_contents($saida)];
    };
    casa('/Registro não encontrado/', $rodar('registrar', $arquivo, 'pedido', '--env', $env)[1]);
    igual([$rodar('novo', $arquivo)[0], $rodar('novo', $arquivo)[0]], [0, 1]);
    igual($rodar('registrar', $arquivo, 'pedido', 'cliente', '--env', $env)[0], 0);
    casa('/2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma/', $rodar('conferir', $arquivo)[1]);
    igual($rodar('registrar', $arquivo, 'um', 'dois', '--reservado', 'Z7')[0], 1);
    casa('/Z7 sistema \(reservado; tabela única\)/', $rodar('registrar', $arquivo, 'sistema', '--reservado=Z7')[1]);
    casa('/cliente sem hífen/', $rodar('hifen', $arquivo, 'nao')[1]);
    casa('/pedido com hífen\n.. cliente sem hífen/', $rodar('hifen', $arquivo, 'sim', 'pedido')[1]);
    igual($rodar('hifen', $arquivo, 'sim', 'nao_existe')[0], 1);
    casa('/^LNLN_CHAVE=[0-9a-f]{64}\n\z/', $rodar('chave')[1]);
    foreach ([[], ['nada'], ['novo'], ['hifen', $arquivo, 'talvez'], ['listar', $arquivo, '--env', $env], ['registrar', $arquivo, 'x', '--env']] as $errado) {
        igual($rodar(...$errado)[0], 2);
    }
    file_put_contents($arquivo, str_replace('cliente', 'pedido', file_get_contents($arquivo)));
    igual($rodar('conferir', $arquivo)[0], 1);
    unlink($arquivo);
    file_put_contents($csv, "pedido,Q9\npedido, B3\ncliente,B3\n");
    igual($rodar('refazer', $arquivo, $csv)[0], 1);
    igual($rodar('refazer', $arquivo, $csv, '--atual', 'pedido')[0], 2);
    casa('/Q9 pedido \(tabela única; antes: B3\)/', $rodar('refazer', $arquivo, $csv, '--atual', 'pedido=Q9', '--compartilhar')[1]);
    unlink($arquivo);
    foreach (['', "pedido\n", "classe,codigo\n"] as $ruim) {
        file_put_contents($csv, $ruim);
        igual($rodar('refazer', $arquivo, $csv)[0], 1);
    }
    igual(is_file($arquivo), false);
});

resumo();
