# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Gera as figuras SVG da especificação (imagens/*.svg) a partir da implementação de referência e de
analise/resultados.json (rode antes ferramentas/analise.py).      Uso: python ferramentas/gerar_figuras.py

SVG autocontido (fundo branco, cores explícitas): aparece igual no GitHub, no GitLab, no VS Code e no
navegador. O formato descrito fica em azul; os outros formatos, em cinza.
"""
from __future__ import annotations

import json
import math
import sys
from html import escape
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ / 'referencia' / 'python'))
import lnln  # noqa: E402

SAIDA = RAIZ / 'imagens'
RES = json.loads((RAIZ / 'analise' / 'resultados.json').read_text(encoding='utf-8'))
VETORES = json.loads((RAIZ / 'vetores-teste.json').read_text(encoding='utf-8'))
EXEMPLO = VETORES['validos'][0]

TINTA, SUAVE, GRADE, EIXO, FUNDO, FAIXA = '#191919', '#666666', '#e7e7e7', '#c2c2c2', '#ffffff', '#f5f5f5'
AZUL, LARANJA, CINZA = '#257de0', '#f47230', '#b8b8b8'
# preenchimento, contorno e texto de cada papel do identificador
TIPO = ('#cce3fd', '#1757ac', '#0f4a96')
VERIF = ('#fde0d0', '#b9460f', '#8f3409')
LIVRE = ('#f5f5f5', '#c2c2c2', '#191919')
RESERVA = ('#ffffff', '#666666', '#191919')
FONTE = "font-family='system-ui, Segoe UI, Roboto, Helvetica, Arial, sans-serif'"
MONO = "font-family='Consolas, Menlo, DejaVu Sans Mono, monospace'"
W = 960


def texto(x, y, s, tam=13, cor=TINTA, peso=400, ancora='start', mono=False):
    return (f"<text x='{x:.1f}' y='{y:.1f}' font-size='{tam}' fill='{cor}' font-weight='{peso}' "
            f"text-anchor='{ancora}' {MONO if mono else FONTE}>{escape(str(s))}</text>")


def caixa(x, y, w, h, fill, stroke='none', r=4, sw=1, extra=''):
    return (f"<rect x='{x:.1f}' y='{y:.1f}' width='{w:.1f}' height='{h:.1f}' rx='{r}' fill='{fill}' "
            f"stroke='{stroke}' stroke-width='{sw}' {extra}/>")


def linha(x1, y1, x2, y2, cor=GRADE, sw=1, extra=''):
    return f"<line x1='{x1:.1f}' y1='{y1:.1f}' x2='{x2:.1f}' y2='{y2:.1f}' stroke='{cor}' stroke-width='{sw}' {extra}/>"


def barra(x, y, w, h, cor):
    """Barra horizontal: base reta e ponta arredondada."""
    r = min(4, w / 2)
    return (f"<path d='M{x:.1f} {y:.1f}h{w - r:.1f}q{r:.1f} 0 {r:.1f} {r:.1f}v{h - 2 * r:.1f}q0 {r:.1f} {-r:.1f} {r:.1f}"
            f"h{r - w:.1f}z' fill='{cor}'/>")


def gravar(nome, titulo, sub, corpo, altura):
    cab = [texto(40, 38, titulo, 20, peso=700), texto(40, 62, sub, 13, SUAVE)]
    SAIDA.mkdir(exist_ok=True)
    (SAIDA / nome).write_text(
        f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {W} {altura:.0f}' width='{W}' height='{altura:.0f}' "
        f"role='img' aria-labelledby='t'>\n<title id='t'>{escape(titulo)}</title>\n"
        f"<rect width='100%' height='100%' fill='{FUNDO}'/>\n" + '\n'.join(cab + corpo) + '\n</svg>\n', encoding='utf-8')
    print('gerado', nome)


def num(v, casas=0):
    return f'{v:,.{casas}f}'.replace(',', '_').replace('.', ',').replace('_', '.')


def pct(v, casas=2):
    return num(v * 100, casas) + '%'


def celulas(classes, papeis, grupos, simbolos, x, y, cel, gap=5, sep=24, numeros=True):
    """Desenha um identificador em caixas; devolve os elementos e o x de cada posição."""
    corpo, xs, i = [], [], 0
    for g, tam in enumerate(grupos):
        for k in range(tam):
            f, t, c = {'T': TIPO, 'V': VERIF, '.': LIVRE}[papeis[i]]
            corpo.append(caixa(x, y, cel, cel, f, t, r=6, sw=1.5 if papeis[i] != '.' else 1))
            corpo.append(texto(x + cel / 2, y + cel * .67, simbolos[i], round(cel * .5), c, 700, 'middle', mono=True))
            if numeros:
                corpo.append(texto(x + cel / 2, y - 8, i + 1, 11, SUAVE, ancora='middle'))
                corpo.append(texto(x + cel / 2, y + cel + 17, classes[i], 12, SUAVE, 600, 'middle', mono=True))
            xs.append(x)
            x += cel + gap
            i += 1
        if g < len(grupos) - 1:
            corpo.append(linha(x + sep / 2 - gap / 2 - 6, y + cel / 2, x + sep / 2 - gap / 2 + 6, y + cel / 2, SUAVE, 2))
        x += sep
    return corpo, xs


def chave(x0, x1, y, rotulo, cor):
    return (f"<path d='M{x0:.1f} {y} v8 H{x1:.1f} v-8' fill='none' stroke='{cor}' stroke-width='2'/>"
            + texto((x0 + x1) / 2, y + 27, rotulo, 13, TINTA, 600, 'middle'))


# ------------------------------------------------------------------ 01 anatomia
def fig_anatomia():
    papeis, cel = 'TTVV' + '.' * 12, 46
    corpo, xs = celulas(lnln.CLASSES, papeis, [4] * 4, EXEMPLO['canonico'], 38, 104, cel)
    y = 104 + cel + 30
    corpo += [chave(xs[0], xs[1] + cel, y, 'Tipo', TIPO[1]), chave(xs[2], xs[3] + cel, y, 'Verificador', VERIF[1]),
              chave(xs[4], xs[15] + cel, y, 'Sorteados: 6 letras e 6 números', EIXO)]
    ly = y + 68
    for k, ((f, t, _), rot) in enumerate([(TIPO, 'Tipo: a classe ou objeto que o código identifica'),
                                          (VERIF, 'Verificador: calculado a partir dos outros 14, módulo 233'),
                                          (LIVRE, 'Sorteados pela chave do projeto: ≈ 164 trilhões por tipo')]):
        corpo += [caixa(40, ly - 13 + k * 26, 17, 17, f, t), texto(66, ly + k * 26, rot)]
    corpo += [texto(520, ly, 'Exibido', 12, SUAVE), texto(600, ly, EXEMPLO['formatado'], 14, peso=700, mono=True),
              texto(765, ly, 'ou sem hífen', 12, SUAVE), texto(765, ly + 26, 'sempre sem hífen', 12, SUAVE),
              texto(520, ly + 26, 'Guardado', 12, SUAVE), texto(600, ly + 26, EXEMPLO['canonico'], 14, peso=700, mono=True),
              texto(520, ly + 52, 'Aceito', 12, SUAVE), texto(600, ly + 52, EXEMPLO['formatado'].lower().replace('-', ' '), 14, peso=700, mono=True)]
    gravar('01-anatomia.svg', 'Anatomia do LNLN: 16 caracteres em 4 grupos iguais',
           'L = letra de A a Z. N = número de 1 a 9. Posição ímpar é sempre letra; posição par é sempre número.', corpo, ly + 76)


# ------------------------------------------------------------------ 02 evolução
def fig_evolucao():
    v, c = RES['v101'], RES['capacidade']
    corpo = [texto(40, 100, '1.0.0 e 1.0.1', 14, peso=700), texto(40, 118, '14 caracteres', 12, SUAVE)]
    a, _ = celulas('LNNLLNNLLNLLNL', '.TT..VV.......', [4, 4, 3, 3], 'LNNLLNNLLNLLNL', 170, 88, 38, 4, 20, numeros=False)
    corpo += a + [texto(40, 172, '1.0.2', 14, peso=700), texto(40, 190, '16 caracteres', 12, SUAVE)]
    b, _ = celulas(lnln.CLASSES, 'TTVV' + '.' * 12, [4] * 4, lnln.CLASSES, 170, 160, 38, 4, 20, numeros=False)
    corpo += b
    lx = 170
    for est, rot in ((TIPO, 'Tipo'), (VERIF, 'Verificador'), (LIVRE, 'Sorteado')):
        corpo += [caixa(lx, 216, 15, 15, est[0], est[1]), texto(lx + 22, 228, rot, 12, SUAVE)]
        lx += 120
    y = 274
    cols = (40, 600, 780)
    corpo += [texto(cols[1], y, '1.0.0 e 1.0.1', 12, SUAVE, 600, 'end'), texto(cols[2], y, '1.0.2', 12, SUAVE, 600, 'end')]
    linhas = [
        ('Tipos: sorteáveis + reservados', '80 + 1', '230 + 4'),
        ('Códigos por tipo', num(c['v101_por_tipo'] / 1e12, 1) + ' trilhões', num(c['por_tipo'] / 1e12, 1) + ' trilhões'),
        ('Vizinhos trocados barrados só pela posição', pct(v['vizinhos_posicao'], 0), '100%'),
        ('Dois caracteres errados aceitos no fim', pct(v['dois_errados']), pct(RES['camadas']['dois_errados']['aceito'])),
        ('Código inventado aceito, no formato certo', '1 em 81', '1 em 234'),
    ]
    for k, (r, m, n) in enumerate(linhas):
        yy = y + 30 + k * 28
        corpo += [linha(40, yy - 19, cols[2], yy - 19), texto(cols[0], yy, r), texto(cols[1], yy, m, 13, SUAVE, ancora='end'),
                  texto(cols[2], yy, n, 13, TINTA, 700, 'end')]
    gravar('02-evolucao.svg', 'Da construção à 1.0.2: um desenho só para os quatro grupos',
           'Tipo e verificador passam a ocupar o primeiro grupo; o resto do código fica inteiramente sorteado.', corpo, y + 30 + 5 * 28 - 6)


# ------------------------------------------------------------------ 03 cálculo
def fig_calculo():
    dados = EXEMPLO['dados_14']
    valores = [lnln.valor_caractere(c) for c in dados]
    produtos = [p * v for p, v in zip(lnln.PESOS, valores)]
    soma, r = sum(produtos), sum(produtos) % lnln.MODULO
    assert soma == EXEMPLO['soma_ponderada'] and r == EXEMPLO['resto_mod_233']
    linhas = [('Posição', [1, 2, *range(5, 17)]), ('Caractere', dados), ('Valor', valores), ('Peso', lnln.PESOS), ('Peso × valor', produtos)]
    x0, cw, y, corpo = 140, 56, 104, []
    for k, (rot, vals) in enumerate(linhas):
        forte = k in (1, 4)
        corpo += [caixa(30, y - 21, W - 60, 32, FAIXA if k % 2 == 0 else FUNDO, r=0), texto(40, y, rot, 13, SUAVE, 600)]
        corpo += [texto(x0 + i * cw + cw / 2, y, v, 15, SUAVE if k == 0 else TINTA, 700 if forte else 400, 'middle', mono=True) for i, v in enumerate(vals)]
        y += 32
    corpo.append(texto(40, y + 6, 'As posições 3 e 4 ficam de fora: são o resultado. Valores: A = 1 … Z = 26; cada número vale ele mesmo.', 12, SUAVE))
    y += 34
    letra, digito = EXEMPLO['verificador']
    passos = [(f'soma = {num(soma)}', 'peso × valor, somados', LIVRE), (f'{num(soma)} mod 233 = {r}', 'resto r, de 0 a 232', LIVRE),
              (f'{r} div 9 = {r // 9} → {letra}', 'letra (0 = A … 25 = Z)', VERIF), (f'{r} mod 9 + 1 = {digito}', 'número', VERIF)]
    bw, bx = 199, 40
    for k, (a, b, (f, t, c)) in enumerate(passos):
        corpo += [caixa(bx, y, bw, 58, f, t, r=6), texto(bx + bw / 2, y + 26, a, 15, c, 700, 'middle', mono=True),
                  texto(bx + bw / 2, y + 45, b, 12, SUAVE, ancora='middle')]
        if k < 3:
            corpo.append(f"<path d='M{bx + bw + 7} {y + 23} l7 6 l-7 6' fill='none' stroke='{SUAVE}' stroke-width='2'/>")
        bx += bw + 28
    y += 100
    corpo += [texto(40, y, EXEMPLO['formatado'], 28, peso=700, mono=True),
              texto(400, y - 14, '233 é o maior primo que cabe nos 234 pares de letra e número. Por ser primo e', 12, SUAVE),
              texto(400, y + 3, 'maior que 25 (de A até Z), nenhuma troca de um caractere passa sem mudar o resto.', 12, SUAVE)]
    gravar('05-calculo-verificador.svg', 'Cálculo do par verificador, módulo 233',
           f"Exemplo com os dados {dados[:2]}··-{dados[2:6]}-{dados[6:10]}-{dados[10:]}.", corpo, y + 28)


# ------------------------------------------------------------------ 04 pares
def fig_pares():
    cw, ch, x0, y0, corpo = 32, 28, 80, 104, []
    tipo, ver = EXEMPLO['tipo'], EXEMPLO['verificador']
    for j, d in enumerate(lnln.DIGITOS):
        corpo.append(texto(x0 - 12, y0 + j * ch + 18, d, 12, SUAVE, ancora='end', mono=True))
    for i, l in enumerate(lnln.LETRAS):
        corpo.append(texto(x0 + i * cw + (cw - 3) / 2, y0 - 10, l, 12, SUAVE, ancora='middle', mono=True))
        for j, d in enumerate(lnln.DIGITOS):
            par = l + d
            f, t, c = RESERVA if par in lnln.TIPOS_RESERVADOS else TIPO if par == tipo else VERIF if par == ver else (FAIXA, 'none', SUAVE)
            forte = par in (*lnln.TIPOS_RESERVADOS, tipo, ver)
            corpo += [caixa(x0 + i * cw, y0 + j * ch, cw - 3, ch - 3, f, t, r=3, sw=1.5),
                      texto(x0 + i * cw + (cw - 3) / 2, y0 + j * ch + 17, par, 11, c, 700 if forte else 400, 'middle', mono=True)]
    y = y0 + 9 * ch + 28
    r = EXEMPLO['resto_mod_233']
    for k, (est, nome, txt) in enumerate([
        (TIPO, tipo, 'como tipo: no exemplo, a chave do projeto deu este par à classe pedido. O sorteio vai de A1 a Z5: 230 tipos.'),
        (VERIF, ver, f'como verificador: escreve o resto r = {r}. A1 é o resto 0 e Z8 é o resto 232.'),
        (RESERVA, 'Z6', 'até Z9: reservados, fora do sorteio. O programador escolhe quando usar, até para várias classes.')]):
        corpo += [caixa(40, y - 14 + k * 28, 29, 20, est[0], est[1], r=3, sw=1.5), texto(54.5, y + k * 28, nome, 11, est[2], 700, 'middle', mono=True),
                  texto(80, y + k * 28, txt)]
    gravar('03-pares-ln.svg', 'Os 234 pares de letra e número',
           'O mesmo conjunto serve para o tipo (posições 1 e 2) e para o verificador (posições 3 e 4).', corpo, y + 78)


# ------------------------------------------------------------------ 05 camadas
def fig_camadas():
    rot = {'vizinhos_trocados': 'Dois vizinhos trocados', 'pulou_e_inseriu': 'Pulou um e digitou outro a mais',
           'texto_aleatorio': 'Texto qualquer de 16 caracteres', 'tres_errados': '3 caracteres errados', 'dois_errados': '2 caracteres errados',
           'dois_quaisquer_trocados': 'Dois caracteres quaisquer trocados', 'um_errado': '1 caractere errado',
           'dois_pares_trocados': 'Dois pares LN trocados', 'dois_grupos_trocados': 'Dois grupos trocados', 'inventado_no_formato': 'Inventado, no formato certo'}
    x0, larg, y, h, corpo = 270, 520, 122, 20, []
    corpo += [caixa(x0, 80, 12, 12, AZUL, r=3), texto(x0 + 19, 91, 'Barrado pela posição (sem cálculo)', 12, SUAVE),
              caixa(x0 + 232, 80, 12, 12, LARANJA, r=3), texto(x0 + 251, 91, 'Barrado pelo verificador', 12, SUAVE),
              texto(W - 40, 91, 'Aceito no fim', 12, SUAVE, 600, 'end')]
    for chave_, nome in rot.items():
        c = RES['camadas'][chave_]
        a = c['posicao'] * larg
        corpo.append(texto(x0 - 14, y + 14, nome, 13, ancora='end'))
        so_um = c['posicao'] > .999 or c['posicao'] == 0
        wa = larg if c['posicao'] > .999 else max(a - 1, 0)
        if wa:
            corpo += [caixa(x0, y, wa, h, AZUL), texto(x0 + 10, y + 14.5, '99,9999%' if chave_ == 'texto_aleatorio' else pct(c['posicao'], 0 if so_um else 1), 12, '#ffffff', 700)]
        if not c['posicao'] > .999:
            xb = x0 + (a + 1 if a else 0)
            corpo.append(caixa(xb, y, x0 + larg - xb, h, LARANJA))
            if x0 + larg - xb > 60:
                corpo.append(texto(xb + 10, y + 14.5, pct(c['verificador'], 1), 12, '#0b0b0b', 700))
        ac = c['aceito']
        corpo.append(texto(W - 40, y + 14, '0%' if ac == 0 else '1 em 207 milhões' if chave_ == 'texto_aleatorio' else pct(ac), 13, TINTA, 700, 'end'))
        y += 32
    assert round(1 / RES['camadas']['texto_aleatorio']['aceito'] / 1e6) == 207
    gravar('06-camadas.svg', 'Duas barreiras: a posição e depois o verificador',
           'Quanto cada uma barra, por tipo de erro. O caractere errado pode ser qualquer outra letra ou número, inclusive o zero.', corpo, y + 10)


# ------------------------------------------------------------------ 06 verificadores de mercado
def fig_mercado():
    nomes = [('luhn', 'Luhn', 'cartões'), ('ean13', 'EAN-13', 'código de barras'), ('crockford', 'Crockford', 'módulo 37'),
             ('iban', 'IBAN', 'módulo 97'), ('cpf', 'CPF', 'módulo 11, simulado'), ('lnln', 'LNLN', 'módulo 233')]
    paineis = [('vizinhos_trocados', 'Dois vizinhos trocados'), ('dois_errados', 'Dois caracteres errados'), ('inventado', 'Código inventado')]
    x0, pw, pgap, vmax, y0, passo, corpo = 170, 200, 58, .12, 124, 38, []
    for p, (chave_, tit) in enumerate(paineis):
        px = x0 + p * (pw + pgap)
        corpo.append(texto(px, 98, tit, 13, peso=700))
        base = y0 + len(nomes) * passo - 8
        for t in (0, .04, .08, .12):
            xx = px + t / vmax * pw
            corpo += [linha(xx, y0 - 12, xx, base, EIXO if t == 0 else GRADE), texto(xx, base + 16, pct(t, 0), 11, SUAVE, ancora='middle')]
        for k, (n, _, _) in enumerate(nomes):
            v = RES['mercado'][n][chave_]
            y = y0 + k * passo
            if v:
                corpo.append(barra(px, y, max(v / vmax * pw, 2), 16, AZUL if n == 'lnln' else CINZA))
            corpo.append(texto(px + v / vmax * pw + 7, y + 13, pct(v, 2 if v < .01 or n == 'iban' else 1) if v else '0%', 12, TINTA, 700 if n == 'lnln' else 400))
    for k, (_, a, b) in enumerate(nomes):
        corpo += [texto(x0 - 14, y0 + 7 + k * passo, a, 13, TINTA, 700, 'end'), texto(x0 - 14, y0 + 22 + k * passo, b, 11, SUAVE, ancora='end')]
    gravar('07-verificadores-mercado.svg', 'Erros que o verificador deixa passar: LNLN e verificadores conhecidos',
           'Menor é melhor. O erro troca letra por letra ou número por número, então só o verificador pode acusar.', corpo, y0 + len(nomes) * passo + 26)


# ------------------------------------------------------------------ 07 colisões
def fig_colisoes():
    f = RES['capacidade']['formatos']
    curvas = [('localizador6', 'Localizador de 6', 'caracteres', '55 mil'), ('lnln', 'LNLN, por tipo', '', '15,1 milhões'),
              ('uuid_v7_ms', 'UUID v7, no mesmo', 'milissegundo', '162 bilhões'), ('uuid_v4', 'UUID v4', '', '2,7 quintilhões')]
    x0, x1, y0, y1, lo, hi = 90, 920, 96, 376, 3, 20
    px = lambda e: x0 + (e - lo) / (hi - lo) * (x1 - x0)  # noqa: E731
    py = lambda p: y1 - p * (y1 - y0)                     # noqa: E731
    corpo = []
    for p in (0, .25, .5, .75, 1):
        corpo += [linha(x0, py(p), x1, py(p), EIXO if p == 0 else GRADE), texto(x0 - 10, py(p) + 4, pct(p, 0), 11, SUAVE, ancora='end')]
    corpo.append(linha(x0, py(.5), x1, py(.5), SUAVE, 1.5, "stroke-dasharray='6 4'"))
    nomes = {3: 'mil', 6: 'milhão', 9: 'bilhão', 12: 'trilhão', 15: 'quatrilhão', 18: 'quintilhão'}
    for e, n in nomes.items():
        corpo += [linha(px(e), y1, px(e), y1 + 5, EIXO), texto(px(e), y1 + 20, '1 ' + n if e > 3 else n, 11, SUAVE, ancora='middle')]
    corpo.append(texto((x0 + x1) / 2, y1 + 42, 'Quantidade de códigos já emitidos (cada marca é mil vezes a anterior)', 12, SUAVE, ancora='middle'))
    for chave_, a, b, quanto in curvas:
        d, cor = f[chave_], AZUL if chave_ == 'lnln' else '#8f8f8f'
        pts = []
        for k in range(0, (hi - lo) * 40 + 1):
            e = lo + k / 40
            pts.append(f'{px(e):.1f} {py(-math.expm1(-(10 ** (2 * e)) / (2 * d["espaco"]))):.1f}')
        corpo.append(f"<path d='M{' L'.join(pts)}' fill='none' stroke='{cor}' stroke-width='{2.5 if chave_ == 'lnln' else 2}' stroke-linejoin='round'/>")
        xm = px(math.log10(d['meia_chance']))
        corpo.append(f"<circle cx='{xm:.1f}' cy='{py(.5):.1f}' r='5' fill='{cor}' stroke='{FUNDO}' stroke-width='2'/>")
        lx, anc = (xm + 16, 'start') if chave_ != 'uuid_v4' else (xm - 16, 'end')
        ly = py(.5) + 24
        corpo += [caixa(lx - 4 if anc == 'start' else lx - 112, ly - 14, 116, 56 if b else 40, FUNDO, r=0)]
        corpo += [texto(lx, ly, quanto, 14, TINTA, 700, anc), texto(lx, ly + 17, a, 12, SUAVE, ancora=anc)] + ([texto(lx, ly + 32, b, 12, SUAVE, ancora=anc)] if b else [])
    gravar('08-colisoes.svg', 'Chance de já ter havido alguma colisão',
           'A linha tracejada marca 50%. Colidir não estraga dados: a restrição única recusa e o sistema sorteia outro código.', corpo, y1 + 62)


# ------------------------------------------------------------------ 04 chave e registro
def fig_chave():
    a, b = VETORES['derivacao_tipo'], VETORES['derivacao_tipo_outra_chave']['tipos']
    seta = lambda x, y: f"<path d='M{x} {y - 6} l7 6 l-7 6' fill='none' stroke='{SUAVE}' stroke-width='2'/>"  # noqa: E731

    def faixa(y, titulo, passos):
        c, x, w, gap = [texto(40, y, titulo, 14, peso=700)], 40, 202, 24
        for k, (l1, l2, est, mono) in enumerate(passos):
            c += [caixa(x, y + 14, w, 62, est[0], est[1], r=6, sw=1.5 if est is not LIVRE else 1),
                  texto(x + w / 2, y + 41, l1, 14, est[2], 700, 'middle', mono=mono), texto(x + w / 2, y + 61, l2, 12, SUAVE, ancora='middle')]
            if k < len(passos) - 1:
                c.append(seta(x + w + 9, y + 45))
            x += w + gap
        return c
    corpo = faixa(100, 'Uma vez por classe ou objeto', [
        ('chave + "pedido"', 'LNLN_CHAVE e nome da classe', LIVRE, True), ('HMAC-SHA256', 'resto por 230', LIVRE, True),
        (f"{EXEMPLO['tipo']} está livre?", 'se não, avisa e sorteia outro', LIVRE, False), (f"pedido = {EXEMPLO['tipo']}", 'gravado no registro', TIPO, True)])
    corpo += faixa(212, 'A cada registro novo', [
        (f"chave + {EXEMPLO['tipo']} + acaso", '16 bytes do sistema operacional', LIVRE, True), ('HMAC-SHA256', 'resto por 234⁶', LIVRE, True),
        (f"+ verificador {EXEMPLO['verificador']}", 'calculado, sem a chave', VERIF, True), (EXEMPLO['formatado'], 'repetiu no banco? sorteia outro', LIVRE, True)])
    y = 336
    corpo.append(texto(40, y, 'Mesmas classes, chaves diferentes', 14, peso=700))
    for k, rot in enumerate(['Projeto 1', 'Projeto 2']):
        corpo.append(texto(40, y + 60 + k * 34, rot, 13, SUAVE))
    for i, (p, q) in enumerate(zip(a, b)):
        x = 200 + i * 150
        corpo.append(texto(x, y + 30, p['classe'], 13, SUAVE, ancora='middle'))
        for k, par in enumerate((p['tipo'], q['tipo'])):
            corpo += [caixa(x - 22, y + 42 + k * 34, 44, 27, TIPO[0], TIPO[1], sw=1.5), texto(x, y + 60 + k * 34, par, 14, TIPO[2], 700, 'middle', mono=True)]
    gravar('04-chave-e-registro.svg', 'Da chave do projeto ao tipo e ao código',
           'A chave só diferencia um projeto do outro; não é uma chave de segurança. O registro impede repetir um tipo sorteado.', corpo, y + 122)


# ------------------------------------------------------------------ 09 tentativas
def fig_tentativas():
    d = next(x for x in RES['tentativas'] if x['registros'] == 1_000_000)
    itens = [('Número sequencial', d['sequencial'], '1: basta somar 1'), ('Localizador de 6 caracteres', d['localizador6'], num(d['localizador6']) ),
             ('LNLN, por tipo', d['lnln'], num(d['lnln'] / 1e6) + ' milhões'), ('UUID v4', d['uuid_v4'], '5,3 × 10³⁰')]
    assert f"{d['uuid_v4']:.1e}" == '5.3e+30'
    x0, larg, vmax, y, corpo = 240, 560, 32, 100, []
    fim = y + len(itens) * 38 - 8
    for e, rot in ((0, '1'), (6, '1 milhão'), (12, '1 trilhão'), (18, '10¹⁸'), (24, '10²⁴'), (30, '10³⁰')):
        xx = x0 + e / vmax * larg
        corpo += [linha(xx, y - 8, xx, fim, EIXO if e == 0 else GRADE), texto(xx, fim + 18, rot, 11, SUAVE, ancora='middle')]
    corpo.append(texto(x0 + larg / 2, fim + 40, 'Palpites até acertar um registro, em média (cada marca é um milhão de vezes a anterior)', 12, SUAVE, ancora='middle'))
    for rot, v, val in itens:
        meu, w = rot.startswith('LNLN'), math.log10(v) / vmax * larg
        corpo.append(texto(x0 - 12, y + 13, rot, 13, TINTA, 700 if meu else 400, 'end'))
        if w:
            corpo.append(barra(x0, y, w, 18, AZUL if meu else CINZA))
        corpo.append(texto(x0 + w + 8, y + 14, val, 13, TINTA, 700 if meu else 400))
        y += 38
    gravar('09-tentativas.svg', 'Palpites para cair no registro de outra pessoa',
           'Com 1 milhão de registros. O atacante conhece o formato, o tipo e o cálculo do verificador. A autorização continua obrigatória.', corpo, fim + 58)


# ------------------------------------------------------------------ 08 espaço
def fig_espaco():
    f, c = RES['capacidade']['formatos'], RES['capacidade']
    itens = [('Localizador de 6 caracteres', f['localizador6']['bits'], '6', 6), ('LNLN, por tipo', c['por_tipo_bits'], '16 (19)', 16),
             ('LNLN, todos os tipos', c['total_bits'], '16 (19)', 16), ('Snowflake', 63, 'até 19', 8), ('TSID', 64, '13', 8),
             ('UUID v7, parte sorteada', 74, '32 (36)', 16), ('ULID, parte sorteada', 80, '26', 16), ('UUID v4', 122, '32 (36)', 16),
             ('NanoID', 126, '21', 21), ('KSUID, parte sorteada', 128, '27', 20)]
    x0, larg, vmax, y, corpo = 230, 430, 128, 112, []
    fim = y + len(itens) * 30 - 6
    corpo += [texto(815, 92, 'Caracteres (com hífen)', 12, SUAVE, 600, 'end'), texto(W - 40, 92, 'Bytes no banco', 12, SUAVE, 600, 'end')]
    for t in range(0, 129, 32):
        corpo += [linha(x0 + t / vmax * larg, y - 8, x0 + t / vmax * larg, fim, EIXO if t == 0 else GRADE),
                  texto(x0 + t / vmax * larg, fim + 17, t, 11, SUAVE, ancora='middle')]
    corpo.append(texto(x0 + larg / 2, fim + 37, 'Bits (cada bit a mais dobra a quantidade de códigos)', 12, SUAVE, ancora='middle'))
    for rot, bits, car, byt in itens:
        meu = rot.startswith('LNLN')
        corpo += [texto(x0 - 12, y + 12, rot, 13, TINTA, 700 if meu else 400, 'end'), barra(x0, y, bits / vmax * larg, 16, AZUL if meu else CINZA),
                  texto(x0 + bits / vmax * larg + 8, y + 13, num(bits, 1) if bits % 1 else f'até {bits}' if 'v7' in rot else bits, 12, TINTA, 700 if meu else 400),
                  texto(815, y + 13, car, 13, TINTA, 700 if meu else 400, 'end'),
                  texto(W - 40, y + 13, byt, 13, TINTA, 700 if meu else 400, 'end')]
        y += 30
    gravar('10-espaco-amostral.svg', 'Quantos códigos cabem em cada formato',
           'O LNLN tem menos códigos possíveis que um UUID, em troca de um texto mais curto para ler e ditar.', corpo, fim + 56)


if __name__ == '__main__':
    fig_anatomia()
    fig_evolucao()
    fig_calculo()
    fig_pares()
    fig_camadas()
    fig_mercado()
    fig_colisoes()
    fig_chave()
    fig_tentativas()
    fig_espaco()
