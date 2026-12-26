# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Como os 14 pesos normativos do LNLN 1.0.2 foram escolhidos (registro reprodutível).

1. Sorteia candidatos com semente fixa. Todo candidato já cumpre as condições das garantias:
   pesos distintos, não nulos módulo 233 e diferentes de 224 e 232 (os pesos implícitos do
   par verificador; ver o Apêndice A da especificação).
2. Entre eles, fica o que deixa passar menos erros que a matemática não consegue eliminar:
   dois caracteres errados, dois pares LN trocados de lugar e dois grupos trocados de lugar.

Os pesos estão congelados. Rodar de novo só confirma a escolha: python ferramentas/escolher_pesos.py
Somente biblioteca padrão.
"""
from __future__ import annotations

import random
import statistics
from itertools import combinations

MODULO, SEMENTE, CANDIDATOS = 233, 233, 2000
Q = [26, 9] * 8                       # símbolos por posição (L, N, L, N, …)
POS_DADOS = [0, 1, *range(4, 16)]     # o par verificador ocupa as posições 3 e 4 (índices 2 e 3)
IMPLICITOS = {2: 224, 3: 232}         # −9 e −1 módulo 233


def frequencias(peso: int, q: int) -> list[float]:
    """Probabilidade de cada desvio peso·Δ quando o valor certo e o digitado são quaisquer (Δ pode ser 0)."""
    f = [0.0] * MODULO
    for d in range(-(q - 1), q):
        f[peso * d % MODULO] += (q - abs(d)) / (q * q)
    return f


def coincide(a: list[float], b: list[float]) -> float:
    """Probabilidade de dois desvios independentes se anularem."""
    return sum(x * b[-r % MODULO] for r, x in enumerate(a) if x)


def nota(w: list[int]) -> tuple[float, float, float]:
    f = [frequencias(w[i], Q[i]) for i in range(16)]
    # Duas posições quaisquer, cada uma com outro símbolo da mesma classe (Δ ≠ 0).
    trocas = [[0.0 if r == 0 else x / (1 - 1 / Q[i]) for r, x in enumerate(f[i])] for i in range(16)]
    duplo = sum(coincide(trocas[i], trocas[j]) for i, j in combinations(range(16), 2)) / 120
    # dif[a, b]: desvios de letra e de número ao trocar o par LN 'a' pelo 'b'
    dif = {(a, b): [frequencias(w[2 * a + k] - w[2 * b + k], Q[k]) for k in (0, 1)] for a, b in combinations(range(8), 2)}
    pares = [(coincide(*d) - 1 / 234) / (1 - 1 / 234) for d in dif.values()]
    grupos = []
    for a, b in combinations(range(4), 2):
        meio = []
        for k in (0, 1):
            x, y = dif[2 * a + k, 2 * b + k]
            soma = [0.0] * MODULO
            for r, p in enumerate(x):
                if p:
                    for s, q in enumerate(y):
                        if q:
                            soma[(r + s) % MODULO] += p * q
            meio.append(soma)
        grupos.append((coincide(*meio) - 1 / 234 ** 2) / (1 - 1 / 234 ** 2))
    return duplo, sum(pares) / len(pares), sum(grupos) / len(grupos)


def candidato(rng: random.Random) -> list[int]:
    livres = [p for p in range(1, MODULO) if p not in IMPLICITOS.values()]
    w = [0] * 16
    for i, p in IMPLICITOS.items():
        w[i] = p
    for i, p in zip(POS_DADOS, rng.sample(livres, 14)):
        w[i] = p
    return w


def main() -> None:
    rng = random.Random(SEMENTE)
    avaliados = sorted((sum(n := nota(w)), n, w) for w in (candidato(rng) for _ in range(CANDIDATOS)))
    _, n, w = avaliados[0]
    m = [statistics.median(c[1][k] for c in avaliados) for k in range(3)]
    rot = ('2 caracteres errados', '2 pares trocados', '2 grupos trocados')
    print('PESOS =', tuple(w[i] for i in POS_DADOS))
    for r, x, y in zip(rot, n, m):
        print(f'  {r}: {x:.4%} aceitos (mediana dos candidatos: {y:.4%})')


if __name__ == '__main__':
    main()
