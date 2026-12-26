# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Números da especificação LNLN 1.0.2: capacidade, colisões, detecção de erros e comparação com
formatos de mercado. Grava analise/resultados.json, de onde saem as figuras e as tabelas do texto.

- Cálculo EXATO por contagem de casos, sempre que o verificador é uma soma com pesos.
- Contraprova por simulação, com a implementação de referência (referencia/python/lnln.py).
- O CPF é só simulado: a regra "resto menor que 2 vira 0" impede a contagem direta.

Uso: python ferramentas/analise.py [--amostras 100000] [--semente 233]      Somente biblioteca padrão.
"""
from __future__ import annotations

import argparse
import json
import math
import random
import sys
from itertools import combinations
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(RAIZ / 'referencia' / 'python'), str(RAIZ / 'ferramentas')]
import escolher_pesos  # noqa: E402
import lnln  # noqa: E402

SIMBOLOS = lnln.LETRAS + lnln.DIGITOS + '0'          # 36: o que uma pessoa pode digitar
QTD = {'L': 26, 'N': 9}
PESOS_16 = (*lnln.PESOS[:2], 224, 232, *lnln.PESOS[2:])
# Versão de construção 1.0.1 (14 caracteres), só para medir a evolução. Os pesos 70 e 78 são −9 e −1 mód. 79.
V101 = {'classes': 'LNNLLNNLLNLLNL', 'modulo': 79, 'pesos': (71, 63, 76, 57, 31, 70, 78, 1, 11, 15, 37, 13, 58, 2)}


# ------------------------------------------------------------------ detecção: LNLN
def desvios(peso, q, modulo):
    """Probabilidade de cada desvio quando o símbolo digitado é qualquer outro dos 35 e mantém a classe."""
    f = [0.0] * modulo
    for d in range(-(q - 1), q):
        if d:
            f[peso * d % modulo] += (q - abs(d)) / (q * 35)
    return f


def soma_independente(a, b, m):
    s = [0.0] * m
    for i, x in enumerate(a):
        if x:
            for j, y in enumerate(b):
                if y:
                    s[(i + j) % m] += x * y
    return s


def errados(classes, pesos, m, ate=2):
    """k caracteres errados (qualquer símbolo): (fração que passa pela posição, fração aceita no fim)."""
    n = len(classes)
    f = [desvios(p, QTD[c], m) for p, c in zip(pesos, classes)]
    passa = [sum(x) for x in f]
    nulo = lambda a, b: sum(x * b[-r % m] for r, x in enumerate(a) if x)  # noqa: E731
    saida = {1: (sum(passa) / n, sum(x[0] for x in f) / n)}
    pares = list(combinations(range(n), 2))
    saida[2] = (sum(passa[i] * passa[j] for i, j in pares) / len(pares), sum(nulo(f[i], f[j]) for i, j in pares) / len(pares))
    if ate == 3:
        trios = math.comb(n, 3)
        fim = 0.0
        for i, j in pares:
            s = soma_independente(f[i], f[j], m)
            fim += sum(nulo(s, f[k]) for k in range(j + 1, n))
        saida[3] = (sum(passa[i] * passa[j] * passa[k] for i, j, k in combinations(range(n), 3)) / trios, fim / trios)
    return saida


def camadas():
    e = errados(lnln.CLASSES, PESOS_16, lnln.MODULO, 3)
    _, pares, grupos = escolher_pesos.nota(list(PESOS_16))
    mesma = 28 * (25 / 26) + 28 * (8 / 9)              # pares de posições de mesma classe, com símbolos diferentes
    texto = (234 / 36 ** 2) ** 8
    casos = [
        ('um_errado', *e[1]),
        ('vizinhos_trocados', 0.0, 0.0),               # letra e número sempre trocam de posição
        ('dois_quaisquer_trocados', mesma / (64 + mesma), 0.0),
        ('pulou_e_inseriu', 0.0, 0.0),                 # o trecho deslocado inverte as classes
        ('dois_errados', *e[2]),
        ('tres_errados', *e[3]),
        ('dois_pares_trocados', 1.0, pares),
        ('dois_grupos_trocados', 1.0, grupos),
        ('inventado_no_formato', 1.0, 1 / 234),
        ('texto_aleatorio', texto, texto / 234),
    ]
    return {n: {'posicao': 1 - passa, 'verificador': passa - fim, 'aceito': fim} for n, passa, fim in casos}


def simular(amostras, semente):
    rng = random.Random(semente)
    tipos = lnln.tipos_sorteaveis()
    ids = [lnln.gerar(rng.choice(tipos), '00' * 32, rng.randbytes(16)) for _ in range(3000)]

    def errar(s, k):
        t = list(s)
        for i in rng.sample(range(16), k):
            t[i] = rng.choice([c for c in SIMBOLOS if c != s[i]])
        return ''.join(t)

    def trocar(s, tam):
        a, b = sorted(rng.sample(range(16 // tam), 2))
        p = [s[i:i + tam] for i in range(0, 16, tam)]
        p[a], p[b] = p[b], p[a]
        return ''.join(p)

    def vizinhos(s):
        i = rng.randrange(15)
        return s[:i] + s[i + 1] + s[i] + s[i + 2:]

    def deslocar(s):
        i, j = rng.sample(range(16), 2)
        t = s[:i] + s[i + 1:]
        return t[:j] + rng.choice(SIMBOLOS) + t[j:]

    def inventar(_):
        return ''.join(rng.choice(lnln.LETRAS if c == 'L' else lnln.DIGITOS) for c in lnln.CLASSES)

    casos = {
        'um_errado': lambda s: errar(s, 1), 'vizinhos_trocados': vizinhos, 'dois_quaisquer_trocados': lambda s: trocar(s, 1),
        'pulou_e_inseriu': deslocar, 'dois_errados': lambda s: errar(s, 2), 'tres_errados': lambda s: errar(s, 3),
        'dois_pares_trocados': lambda s: trocar(s, 2), 'dois_grupos_trocados': lambda s: trocar(s, 4), 'inventado_no_formato': inventar,
    }
    saida = {}
    for nome, fn in casos.items():
        n = formato = aceito = 0
        for _ in range(amostras):
            s = rng.choice(ids)
            t = fn(s)
            if t == s:
                continue
            n += 1
            r = lnln.validar(t)
            formato += r.erro == lnln.FORMATO_INVALIDO
            aceito += r.valido
        saida[nome] = {'posicao': formato / n, 'aceito': aceito / n, 'casos': n}
    return saida


# ------------------------------------------------------------------ verificadores de mercado
def exato_mercado(tabelas, m):
    """
    tabelas: uma lista por posição com a parcela de cada símbolo na soma; (classe, parcelas).
    O erro mantém a classe: o formato não ajuda e só o verificador pode acusar.
    """
    def dif(p):
        f, n = [0] * m, len(p)
        for a in range(n):
            for b in range(n):
                if a != b:
                    f[(p[b] - p[a]) % m] += 1
        return [x / (n * (n - 1)) for x in f]
    d = [dif(p) for _, p in tabelas]
    n = len(d)
    um = sum(f[0] for f in d) / n
    dois = sum(sum(x * b[-r % m] for r, x in enumerate(a) if x) for a, b in combinations(d, 2)) / math.comb(n, 2)
    falha = total = 0
    for (ca, pa), (cb, pb) in zip(tabelas, tabelas[1:]):
        for a in range(len(pa)):
            for b in range(len(pb)):
                if ca == cb and a == b:
                    continue
                total += 1
                if ca == cb and b < len(pa) and a < len(pb):
                    falha += (pa[b] + pb[a] - pa[a] - pb[b]) % m == 0
    return {'um_errado': um, 'vizinhos_trocados': falha / total, 'dois_errados': dois, 'inventado': 1 / m, 'posicoes': n}


def cpf_valido(d):
    for k in (9, 10):
        r = sum(x * (k + 1 - i) for i, x in enumerate(d[:k])) % 11
        if d[k] != (0 if r < 2 else 11 - r):
            return False
    return True


def simular_cpf(amostras, semente):
    rng = random.Random(semente)

    def novo():
        d = [rng.randrange(10) for _ in range(9)]
        for k in (9, 10):
            r = sum(x * (k + 1 - i) for i, x in enumerate(d)) % 11
            d.append(0 if r < 2 else 11 - r)
        return d
    falha = dict.fromkeys(('um_errado', 'vizinhos_trocados', 'dois_errados', 'inventado'), 0)
    total = dict(falha)
    for _ in range(amostras):
        d = novo()
        for nome, k in (('um_errado', 1), ('dois_errados', 2)):
            t = d[:]
            for i in rng.sample(range(11), k):
                t[i] = rng.choice([x for x in range(10) if x != d[i]])
            total[nome] += 1
            falha[nome] += cpf_valido(t)
        i = rng.randrange(10)
        if d[i] != d[i + 1]:
            t = d[:]
            t[i], t[i + 1] = t[i + 1], t[i]
            total['vizinhos_trocados'] += 1
            falha['vizinhos_trocados'] += cpf_valido(t)
        total['inventado'] += 1
        falha['inventado'] += cpf_valido([rng.randrange(10) for _ in range(11)])
    return {k: falha[k] / total[k] for k in falha} | {'posicoes': 11}


def mercado(amostras, semente):
    luhn = [('N', [(2 * v - 9 if 2 * v > 9 else 2 * v) if i % 2 == 0 else v for v in range(10)]) for i in range(16)]
    ean = [('N', [v * (3 if i % 2 else 1) for v in range(10)]) for i in range(13)]
    crockford = [('X', [v * pow(32, 25 - i, 37) for v in range(32)]) for i in range(26)] + [('X', [-v for v in range(37)])]
    # IBAN brasileiro: BR kk + 23 números + 1 letra + 1 número; o cálculo põe "BRkk" no fim. País fora dos erros.
    exp = [*range(31, 8, -1)]                          # potências de 10 dos 23 números
    iban = [('N', [v * pow(10, k, 97) for v in range(10)]) for k in (1, 0)]
    iban += [('N', [v * pow(10, k, 97) for v in range(10)]) for k in exp]
    iban += [('L', [v * pow(10, 7, 97) for v in range(10, 36)]), ('N', [v * pow(10, 6, 97) for v in range(10)])]
    ids = [(c, [p * v for v in range(1, QTD[c] + 1)]) for p, c in zip(PESOS_16, lnln.CLASSES)]
    saida = {
        'luhn': exato_mercado(luhn, 10), 'ean13': exato_mercado(ean, 10), 'crockford': exato_mercado(crockford, 37),
        'cpf': simular_cpf(amostras * 3, semente), 'iban': exato_mercado(iban, 97), 'lnln': exato_mercado(ids, lnln.MODULO),
    }
    saida['lnln']['inventado'] = 1 / 234               # 234 pares possíveis, um certo
    return saida


# ------------------------------------------------------------------ capacidade e colisões
def meia_chance(espaco):
    """Registros para 50% de chance de já ter havido alguma colisão (paradoxo do aniversário)."""
    return math.sqrt(2 * espaco * math.log(2))


def alguma_colisao(m, espaco):
    return -math.expm1(-m * (m - 1) / (2 * espaco))


def capacidade():
    por_tipo, antigo = 234 ** 6, 26 ** 8 * 9 ** 2
    formatos = {                                       # combinações sorteadas; por milissegundo ou segundo quando há tempo
        'localizador6': 36 ** 6, 'v101': antigo, 'lnln': por_tipo, 'uuid_v7_ms': 2 ** 74, 'ulid_ms': 2 ** 80,
        'uuid_v4': 2 ** 122, 'nanoid21': 2 ** 126, 'ksuid_s': 2 ** 128,
    }
    return {
        'por_tipo': por_tipo, 'por_tipo_bits': math.log2(por_tipo), 'tipos': lnln.PARES, 'tipos_sorteaveis': len(lnln.tipos_sorteaveis()), 'total': lnln.PARES * por_tipo,
        'total_bits': math.log2(lnln.PARES * por_tipo),
        'alternativas': {'14_com_pares_ln': 26 ** 6 * 9 ** 4, 'verificador_de_4': 234 ** 5}, 'v101_por_tipo': antigo, 'v101_bits': math.log2(antigo),
        'formatos': {k: {'espaco': v, 'bits': math.log2(v), 'meia_chance': meia_chance(v)} for k, v in formatos.items()},
        'registros': [{'registros': m, 'alguma_colisao': alguma_colisao(m, por_tipo), 'nova_colide': m / por_tipo,
                       'tentativas_extras': m * (m - 1) / (2 * por_tipo)}
                      for m in (100_000, 1_000_000, 10_000_000, 50_000_000, 100_000_000)],
    }


def tentativas():
    """
    Palpites, em média, até acertar um registro existente. O atacante conhece o formato, o tipo e o
    cálculo do verificador, e só envia códigos bem formados. Num número sequencial, o vizinho existe.
    """
    espacos = {'localizador6': 36 ** 6, 'lnln': 234 ** 6, 'uuid_v4': 2 ** 122}
    return [{'registros': m, 'sequencial': 1, **{k: e / m for k, e in espacos.items()},
             'lnln_dias_a_10_por_segundo': espacos['lnln'] / m / 10 / 86400} for m in (10_000, 100_000, 1_000_000)]


def simular_aniversario(semente, rodadas=1000):
    """Contraprova da fórmula num espaço reduzido (234³, três pares LN), no ponto de 50%."""
    rng, espaco = random.Random(semente), 234 ** 3
    m = round(meia_chance(espaco))
    k = sum(len({rng.randrange(espaco) for _ in range(m)}) < m for _ in range(rodadas))
    return {'espaco': espaco, 'registros': m, 'rodadas': rodadas, 'com_colisao': k / rodadas}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--amostras', type=int, default=100_000)
    ap.add_argument('--semente', type=int, default=233)
    args = ap.parse_args()
    exato = camadas()
    antigo = errados(V101['classes'], V101['pesos'], V101['modulo'])[2][1]
    texto_antigo = (26 / 36) ** 8 * (9 / 36) ** 6 / 81
    vizinhos_antigo = 8 / (8 + 2 * (8 / 9) + 3 * (25 / 26))   # 13 vizinhanças: 8 mudam de classe, 2 são NN e 3 são LL
    r = {
        'versao': lnln.VERSAO, 'camadas': exato,
        'v101': {'dois_errados': antigo, 'vizinhos_posicao': vizinhos_antigo, 'texto_aleatorio': texto_antigo, 'inventado': 1 / 81},
        'simulacao': simular(args.amostras, args.semente), 'mercado': mercado(args.amostras, args.semente),
        'capacidade': capacidade(), 'tentativas': tentativas(), 'aniversario': simular_aniversario(args.semente),
    }
    destino = RAIZ / 'analise' / 'resultados.json'
    destino.parent.mkdir(exist_ok=True)
    destino.write_text(json.dumps(r, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')

    print(f"{'Erro':26}{'posição':>10}{'verificador':>13}{'aceito':>12}{'simulado':>12}")
    for n, c in exato.items():
        s = r['simulacao'].get(n)
        print(f"{n:26}{c['posicao']:10.2%}{c['verificador']:13.2%}{c['aceito']:12.5%}{s['aceito'] if s else math.nan:12.5%}"
              + (f"   (posição simulada {s['posicao']:.2%})" if s else ''))
    print('\nMercado (erro mantém a classe):')
    for n, c in r['mercado'].items():
        print(f"{n:12}" + ''.join(f"{k}={c[k]:.4%}  " for k in ('um_errado', 'vizinhos_trocados', 'dois_errados', 'inventado')))
    print('\n1.0.1:', r['v101'])
    print(json.dumps(r['capacidade'], indent=1, ensure_ascii=False), r['aniversario'])
    print(*r['tentativas'], sep='\n')


if __name__ == '__main__':
    main()
