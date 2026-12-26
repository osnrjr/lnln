# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Confere um motor com o ../entradas-teste.json: dá as entradas e aponta cada resposta diferente da esperada.

    python3 comparar_motores.py --motor "node ../referencia/javascript/comparar.mjs"
    python3 comparar_motores.py --registro "node ../referencia/javascript/registro.mjs"
    python3 comparar_motores.py --gravar

--motor: programa que lê da entrada padrão um JSON {operação: [argumentos, ...]} e escreve {operação: [resposta, ...]}, na mesma
ordem. Uma entrada recusada responde "ERRO". O modelo é ../referencia/javascript/comparar.mjs.
--registro: a linha de comando do registro de tipos. Ela roda numa pasta temporária, e o caminho do programa deve ser completo ou
relativo à pasta atual.
--gravar: refaz o entradas-teste.json com as respostas do motor em Python. Só é preciso se a especificação ou as entradas mudarem.

As entradas saem de uma semente fixa: são sempre as mesmas. A lista está no Apêndice C do ../LNLN.md. Sai com erro se houver diferença.
"""
from __future__ import annotations

import argparse
import json
import os
import random
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ / 'referencia' / 'python'))
import lnln  # noqa: E402
import registro  # noqa: E402

ARQUIVO = RAIZ / 'entradas-teste.json'
VETORES = json.loads((RAIZ / 'vetores-teste.json').read_text(encoding='utf-8'))
SORTEAVEIS, CARACTERES = lnln.tipos_sorteaveis(), 'ABCQZabcqz0123459 -_.\n\tſßıİéÇ１Ａ🙂'
QUANTOS = 1500


def textos(r: random.Random) -> list:
    certos = [lnln.montar(''.join(r.choice(lnln.LETRAS) + r.choice(lnln.DIGITOS) for _ in range(7))) for _ in range(QUANTOS)]
    saida = [None, '', *certos]
    for c in certos:
        i = r.randrange(16)
        saida += [c[:i] + r.choice(lnln.LETRAS + lnln.DIGITOS + CARACTERES) + c[i + 1:],      # um caractere trocado
                  f'{c[:5].lower()} {c[5:]}',                                                 # minúsculas e espaço
                  c[:i] + r.choice(CARACTERES) + c[i:],                                       # um caractere a mais
                  c[:r.randrange(17)]]                                                        # cortado
    return saida + [''.join(r.choice(CARACTERES) for _ in range(r.randrange(24))) for _ in range(QUANTOS)]


def registros(r: random.Random) -> list:
    saida = [v['registro'] for v in VETORES['registros'] + VETORES['exibicao']]
    for _ in range(2 * QUANTOS):
        tipos = []
        for _ in range(r.randrange(5)):
            item = {'classe': r.choice(['a', 'b', 'c', 'd.e', 'A', '']), 'tipo': r.choice(['Q9', 'A1', 'B2', 'Z9', 'Z6', 'Z0', 'z9', 'AA', 5])}
            for campo, chance, valores in (('reservado', .4, [True, True, False, 1]), ('compartilhado', .4, [True, True, None]),
                                           ('anteriores', .3, [['B2'], ['Q9', 'A1'], [], ['B2', 'B2'], 'B2', [1]]),
                                           ('hifen', .2, [True, False, None, 'x']), ('extra', .05, [1])):
                if r.random() < chance:
                    item[campo] = r.choice(valores)
            tipos.append(item)
        novo = {'versao': r.choice(['1.0.2'] * 9 + ['1.0.1']), 'tipos': tipos}
        saida.append(novo | ({'hifen': r.choice([True, False, 0])} if r.random() < .2 else {}))
    return saida


def entradas() -> dict[str, list[list]]:
    r = random.Random(20261225)
    ts, chaves = textos(r), [r.randbytes(32).hex() for _ in range(10)]
    zeros, chave = '00' * 16, chaves[0]
    gerar = [[r.choice(SORTEAVEIS + list(lnln.TIPOS_RESERVADOS)), r.choice(chaves), r.randbytes(16).hex()] for _ in range(QUANTOS)]
    gerar += [['Q0', chave, zeros], ['q9', chave, zeros], ['Q9', '', zeros], ['Q9', 'zz' * 32, zeros], ['Q9', chave, '00' * 15],
              ['Q9', chave.upper(), zeros], ['Q9', f' {chave}', zeros]]
    classes = ['pedido', 'vendas.pedido', 'a1', 'a_b', 'Pedido', '1a', 'a..b', 'pedição', '', 'a.', 'x' * 200, *(f'c{i}' for i in range(200))]
    inteiros = [-1, 0, 1, 234 ** 7 - 1, 234 ** 7, *(r.randrange(234 ** 7) for _ in range(QUANTOS))]
    um_texto = [[t] for t in ts]
    return {
        'normalizar': um_texto, 'formatar': [[t, h] for t in ts for h in (True, False)], 'validar': um_texto,
        'validar_com_tipo': [[t, e] for t in ts[:QUANTOS] for e in ('Q9', ['A1', 'Q9'], 'q9', '', ['Z9'], [])],
        'extrair_tipo': um_texto, 'extrair_dados': um_texto, 'para_inteiro': um_texto, 'de_inteiro': [[str(n)] for n in inteiros],
        'candidatos_correcao': [[t] for t in ts[QUANTOS + 2:2 * QUANTOS + 2]], 'gerar': gerar,
        'sortear_tipo': [[c, r.sample(SORTEAVEIS, r.randrange(231)), k] for c in classes for k in chaves[:3]],
        'conferir_registro': [[g] for g in registros(r)], 'tipos_sorteaveis': [[]],
    }


def _validar(*args) -> list:
    v = lnln.validar(*args)
    return [v.valido, v.erro, v.canonico, v.aviso]


def _sortear(classe: str, usados: list[str], chave: str) -> list:
    avisos: list[str] = []
    return [registro.sortear_tipo(classe, usados, chave, avisos.append), avisos]


OPERACOES = {
    'normalizar': lnln.normalizar, 'formatar': lnln.formatar, 'validar': _validar, 'validar_com_tipo': _validar,
    'extrair_tipo': lnln.extrair_tipo, 'extrair_dados': lnln.extrair_dados,
    'para_inteiro': lambda t: str(lnln.para_inteiro(t)), 'de_inteiro': lambda n: lnln.de_inteiro(int(n)),     # inteiros viajam como texto
    'candidatos_correcao': lnln.candidatos_correcao, 'gerar': lambda t, k, s: lnln.gerar(t, k, bytes.fromhex(s)),
    'sortear_tipo': _sortear, 'conferir_registro': lambda g: [erro for erro, _ in registro.conferir(g)],
    'tipos_sorteaveis': lnln.tipos_sorteaveis,
}


def responder(operacao: str, args: list):
    try:
        return OPERACOES[operacao](*args)
    except ValueError:
        return 'ERRO'


def comparar_motor(comando: str) -> int:
    casos = json.loads(ARQUIVO.read_text(encoding='utf-8'))['operacoes']
    entrada = {operacao: [args for args, _ in lista] for operacao, lista in casos.items()}
    r = subprocess.run(shlex.split(comando), input=json.dumps(entrada), capture_output=True, encoding='utf-8', timeout=300)
    if r.returncode:
        sys.exit(f'O programa falhou:\n{r.stderr}')
    respostas, total = json.loads(r.stdout), 0
    for operacao, lista in casos.items():
        outras = respostas.get(operacao, [])
        diferentes = [i for i, (_, certa) in enumerate(lista) if i >= len(outras) or json.dumps(outras[i]) != json.dumps(certa)]
        total += len(diferentes) + max(0, len(outras) - len(lista))
        recusados = sum(certa == 'ERRO' for _, certa in lista)
        print(f'{operacao:20} {len(lista):6} casos  {recusados:5} recusados  {len(diferentes):5} diferenças')
        for i in diferentes[:3]:
            print(f'    entrada   {lista[i][0]!r:.150}\n    esperado  {lista[i][1]!r:.150}\n    respondeu {outras[i] if i < len(outras) else "nada"!r:.150}')
    print(f'{"TOTAL":20} {sum(map(len, casos.values())):6} casos  {"":15}  {total:5} diferenças')
    return total


def rodar_passos(comando: list[str], iniciais: dict[str, str], passos: list[list[str]]):
    """Dá os passos, um depois do outro, na mesma pasta. A cada um, devolve o código de saída, o texto e todos os arquivos."""
    with tempfile.TemporaryDirectory() as pasta:
        for nome, texto in iniciais.items():
            Path(pasta, nome).write_bytes(texto.encode())
        for passo in passos:
            r = subprocess.run([*comando, *passo], cwd=pasta, capture_output=True, timeout=120)
            yield r.returncode, r.stdout.decode().replace('\r\n', '\n'), {f.name: f.read_bytes().decode() for f in sorted(Path(pasta).iterdir())}


def comparar_registro(comando: str) -> int:
    casos = json.loads(ARQUIVO.read_text(encoding='utf-8'))['registro']
    programa = [os.path.abspath(p) if os.path.isfile(p) else p for p in shlex.split(comando)]
    arquivos, passos, total = dict(casos['arquivos_iniciais']), casos['passos'], 0
    for passo, (saida, texto, encontrados) in zip(passos, rodar_passos(programa, arquivos, [p['argumentos'] for p in passos])):
        arquivos |= passo['arquivos']
        iguais = {'código de saída': saida == passo['saida'], 'texto': texto == passo['texto'], 'arquivos': encontrados == arquivos}
        ruins = [nome for nome, igual in iguais.items() if not igual]
        total += bool(ruins)
        args = passo['argumentos']
        nome = ' '.join(args) if len(args) < 10 else f'{" ".join(args[:3])} … (120 classes)'
        print(f'{nome[:70]:70} saída {saida}  {"DIFERE: " + ", ".join(ruins) if ruins else "igual"}')
    print(f'TOTAL {len(passos)} passos, {total} diferentes')
    return total


def gravar() -> None:
    muitas = [f'c{i}' for i in range(1, 121)]
    passos = [
        ['novo', 'tipos.json'], ['novo', 'tipos.json'], ['registrar', 'tipos.json', *muitas, '--env', '.env'],
        ['registrar', 'tipos.json', 'c1', '--env', '.env'], ['registrar', 'tipos.json', 'Errada', '--env', '.env'],
        ['registrar', 'tipos.json', 'sistema', '--reservado', 'Z9'], ['registrar', 'tipos.json', 'auditoria', '--reservado', 'Z9'],
        ['registrar', 'tipos.json', 'sistema', '--reservado', 'Z8'], ['hifen', 'tipos.json', 'nao'], ['hifen', 'tipos.json', 'sim', 'c3', 'c5'],
        ['hifen', 'tipos.json', 'geral', 'c5'], ['hifen', 'tipos.json', 'sim', 'nao_existe'], ['listar', 'tipos.json'], ['conferir', 'tipos.json'],
        ['conferir', 'ausente.json'], ['refazer', 'refeito.json', 'codigos.csv'],
        ['refazer', 'refeito.json', 'codigos.csv', '--atual', 'pedido=Q9', '--compartilhar'], ['conferir', 'conflito.json'],
    ]
    conflito = next(v['registro'] for v in VETORES['registros'] if v['erros'] == ['TIPO_DUPLICADO'])
    iniciais = {'.env': f'LNLN_CHAVE={VETORES["chave_de_teste"]}\n', 'codigos.csv': 'pedido,Q9\npedido,B3\ncliente,B3\n',
                'conflito.json': json.dumps(conflito)}
    python = [sys.executable, '-B', str(RAIZ / 'referencia' / 'python' / 'registro.py')]
    antes, linhas = iniciais, []
    for args, (saida, texto, arquivos) in zip(passos, rodar_passos(python, iniciais, passos)):
        mudou = {nome: conteudo for nome, conteudo in arquivos.items() if antes.get(nome) != conteudo}
        linhas.append({'argumentos': args, 'saida': saida, 'texto': texto, 'arquivos': mudou})
        antes = arquivos
    em_linhas = lambda itens: '[\n' + ',\n'.join(json.dumps(i) for i in itens) + '\n]'  # um caso por linha; só ASCII, para nada ficar invisível
    operacoes = ',\n'.join(f'"{o}": {em_linhas([[a, responder(o, a)] for a in lista])}' for o, lista in entradas().items())
    aviso = 'Conjunto recomendado, com as respostas do motor em Python. Em caso de divergência, vale o LNLN.md.'
    ARQUIVO.write_text(f'{{\n"versao_especificacao": {json.dumps(lnln.VERSAO)},\n"aviso": {json.dumps(aviso, ensure_ascii=False)},\n'
                       f'"operacoes": {{\n{operacoes}\n}},\n"registro": {{\n"arquivos_iniciais": {json.dumps(iniciais)},\n'
                       f'"passos": {em_linhas(linhas)}\n}}\n}}\n', encoding='utf-8')
    print(f'{ARQUIVO.name}: {ARQUIVO.stat().st_size / 1e6:.1f} MB')


def main() -> int:
    ap = argparse.ArgumentParser(description='Confere um motor com o entradas-teste.json.')
    ap.add_argument('--motor', metavar='COMANDO')
    ap.add_argument('--registro', metavar='COMANDO')
    ap.add_argument('--gravar', action='store_true')
    args = ap.parse_args()
    if args.gravar:
        gravar()
    elif not (args.motor or args.registro):
        ap.error('informe --motor, --registro ou os dois')
    return int(bool((comparar_motor(args.motor) if args.motor else 0) + (comparar_registro(args.registro) if args.registro else 0)))


if __name__ == '__main__':
    raise SystemExit(main())
