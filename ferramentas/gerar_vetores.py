# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Gera ../vetores-teste.json a partir da implementação de referência em Python e copia os mesmos casos para o Apêndice D do ../LNLN.md.
Todas as implementações devem reproduzir o arquivo.  Uso: python ferramentas/gerar_vetores.py
"""
from __future__ import annotations

import hashlib
import hmac
import json
import random
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ / 'referencia' / 'python'))
import lnln  # noqa: E402
import registro  # noqa: E402

# Pública por definição: serve só para conferir implementações. Nunca use num sistema.
CHAVE_DE_TESTE = hashlib.sha256(b'LNLN 1.0.2: chave publica de teste').hexdigest()
MARCA = '<!-- daqui até o fim, texto gerado por ferramentas/gerar_vetores.py -->\n'
CLASSES = ['pedido', 'cliente', 'produto', 'pagamento', 'vendas.nota_fiscal', 'reserva', 'chamado', 'voucher']


def valido(dados: str) -> dict:
    canonico = lnln.montar(dados)
    soma = sum(p * lnln.valor_caractere(c) for p, c in zip(lnln.PESOS, dados))
    return {'dados_14': dados, 'soma_ponderada': soma, 'resto_mod_233': soma % lnln.MODULO,
            'verificador': canonico[2:4], 'canonico': canonico, 'formatado': lnln.formatar(canonico),
            'tipo': canonico[:2], 'inteiro': str(lnln.para_inteiro(canonico))}


def apendice(d: dict) -> str:
    """O Apêndice D da especificação: todos os casos do arquivo, em tabelas, e o cálculo do primeiro código, passo a passo."""
    chave, js = bytes.fromhex(d['chave_de_teste']), lambda x: json.dumps(x, ensure_ascii=False)
    cod = lambda x: f'`{x}`' if x else '—'  # noqa: E731
    tabela = lambda cab, linhas: '\n'.join('| ' + ' | '.join(map(str, x)) + ' |' for x in [cab, [':--'] * len(cab), *linhas])  # noqa: E731
    conta = lambda texto: hmac.new(chave, texto.encode(), hashlib.sha256).hexdigest()  # noqa: E731
    um, v = d['derivacao_id'][0], d['validos'][0]
    m_tipo, m_id = 'LNLN-1.0.2|tipo|pedido|0', f'LNLN-1.0.2|id|{um["tipo"]}|{um["sorteio_hex"]}'
    n = int(conta(m_id), 16) % 234 ** 6
    algarismos = [n // 234 ** i % 234 for i in range(5, -1, -1)]
    return f"""
### D.1 Um cálculo passo a passo

A chave de teste é pública. Nunca a use num sistema:

```
chave = {d['chave_de_teste']}
```

**O tipo da classe `pedido`**, com o registro vazio (seção 5.3):

```
mensagem = {m_tipo}
HMAC     = {conta(m_tipo)}
índice   = HMAC mod 230 = {int(conta(m_tipo), 16) % 230}
tipo     = {d['derivacao_tipo'][0]['tipo']}
```

**Um código desse tipo**, com um acaso fixo, só para o teste (seções 6 e 7):

```
acaso       = {um['sorteio_hex']}
mensagem    = {m_id}
HMAC        = {conta(m_id)}
n           = HMAC mod 234⁶ = {n}
algarismos  = {', '.join(map(str, algarismos))}
sorteados   = {v['dados_14'][2:]}
soma        = Σ PESOS[i] × valor(dados[i]) = {v['soma_ponderada']}
r           = soma mod 233 = {v['resto_mod_233']}
verificador = {v['verificador']}
código      = {v['canonico']}   (na tela: {v['formatado']})
```

### D.2 Sorteio do tipo

Com a chave de teste. "Ocupados" são os tipos que já estão no registro:

{tabela(['Classe', 'Ocupados', 'Tipo'], [[cod(x['classe']), ', '.join(x['usados']) or '—', cod(x['tipo'])] for x in d['derivacao_tipo']])}

Com outra chave e o registro vazio, os tipos mudam. Chave `{d['derivacao_tipo_outra_chave']['chave']}`:

{tabela(['Classe', 'Tipo'], [[cod(x['classe']), cod(x['tipo'])] for x in d['derivacao_tipo_outra_chave']['tipos']])}

### D.3 Geração

{tabela(['Tipo', 'Acaso', 'Código'], [[cod(x['tipo']), cod(x['sorteio_hex']), cod(x['canonico'])] for x in d['derivacao_id']])}

### D.4 Códigos válidos

{tabela(['Código', 'Soma', 'Resto', 'Forma compacta'], [[cod(x['canonico']), x['soma_ponderada'], x['resto_mod_233'], x['inteiro']] for x in d['validos']])}

### D.5 Códigos inválidos

{tabela(['Entrada', 'Erro', 'Motivo'], [[cod(x['entrada']), cod(x['erro']), x['nota']] for x in d['invalidos']])}

### D.6 Normalização e tipo esperado

{tabela(['Entrada, entre aspas', 'Código'], [[cod(js(x['entrada'])), cod(x['canonico'])] for x in d['normalizacao']])}

{tabela(['Entrada', 'Tipo esperado', 'Aviso'], [[cod(x['entrada']), cod(js(x['tipo_esperado'])), cod(x['aviso'])] for x in d['tipo_esperado']])}

### D.7 Conferência do registro

{tabela(['Registro', 'Erros'], [[cod(js(x['registro'])), '<br>'.join(map(cod, x['erros'])) or 'nenhum'] for x in d['registros']])}

### D.8 Exibição

{tabela(['Registro', 'Entrada', 'Classe informada', 'Como aparece'], [[cod(js(x['registro'])), cod(x['entrada']), cod(x['classe']), cod(x['exibido'])] for x in d['exibicao']])}
"""


def main() -> None:
    rng = random.Random(102)
    # Tipos: cada classe conhece os tipos já dados às anteriores. O último caso força a segunda tentativa.
    tipos, usados = [], []
    for classe in CLASSES:
        tipos.append({'classe': classe, 'usados': list(usados), 'tipo': registro.sortear_tipo(classe, usados, CHAVE_DE_TESTE)})
        usados.append(tipos[-1]['tipo'])
    tipos.append({'classe': 'pedido', 'usados': [usados[0]], 'tipo': registro.sortear_tipo('pedido', [usados[0]], CHAVE_DE_TESTE)})
    outra = hashlib.sha256(b'LNLN 1.0.2: segunda chave publica de teste').hexdigest()

    ids = [{'tipo': t, 'sorteio_hex': s.hex(), 'canonico': lnln.gerar(t, CHAVE_DE_TESTE, s)}
           for t, s in [(usados[0], bytes(range(16)))] + [(rng.choice(usados), rng.randbytes(16)) for _ in range(9)] + [('Z9', bytes(range(16)))]]
    exemplo = ids[0]['canonico']
    sortear = lambda: lnln.extrair_dados(lnln.gerar(rng.choice(lnln.tipos_sorteaveis()), CHAVE_DE_TESTE, rng.randbytes(16)))  # noqa: E731
    validos, restos = [valido(lnln.extrair_dados(exemplo))], set()
    while restos != {0, 232}:                      # restos extremos: verificadores A1 e Z8
        v = valido(sortear())
        if v['resto_mod_233'] in {0, 232} - restos:
            restos.add(v['resto_mod_233'])
            validos.append(v)
    validos += [valido(d) for d in ('A1' * 7, 'Z6' + 'A1' * 6, 'Z9' * 7)] + [valido(sortear()) for _ in range(35)]

    c, f = exemplo, lnln.formatar(exemplo)
    g = f.split('-')
    outra_letra = lambda x: 'M' if x != 'M' else 'N'  # noqa: E731
    invalidos = [
        ('', 'TAMANHO_INVALIDO', 'vazio'),
        (f[:-1], 'TAMANHO_INVALIDO', '15 caracteres'),
        (f + 'X', 'TAMANHO_INVALIDO', '17 caracteres'),
        ('K12W-F22M-T5R-Q7L', 'TAMANHO_INVALIDO', '14 caracteres (formato das versões de construção)'),
        (f'{g[0]}-{g[1]}-{g[2]}-{g[3][:3]}0', 'FORMATO_INVALIDO', 'o número 0 não pertence ao alfabeto'),
        (f'{g[0]}-{g[1][0]}S{g[1][2:]}-{g[2]}-{g[3]}', 'FORMATO_INVALIDO', 'letra S no lugar de um número'),
        (c[1] + c[0] + c[2:], 'FORMATO_INVALIDO', 'vizinhos trocados: letra e número fora de posição'),
        (c[:4] + c[5:] + 'K', 'FORMATO_INVALIDO', 'uma letra pulada: o resto desloca uma posição'),
        (c[:12] + outra_letra(c[12]) + c[13:], 'VERIFICADOR_INVALIDO', 'uma letra errada'),
        (c[:8] + c[10] + c[9] + c[8] + c[11:], 'VERIFICADOR_INVALIDO', 'duas letras trocadas de lugar'),
        ('-'.join([g[0], g[2], g[1], g[3]]), 'VERIFICADOR_INVALIDO', 'grupos 2 e 3 trocados de lugar'),
        (outra_letra(c[0]) + c[1:], 'VERIFICADOR_INVALIDO', 'tipo alterado sem recalcular o verificador'),
        (c[:2] + 'Z9' + c[4:], 'VERIFICADOR_INVALIDO', 'o par Z9 nunca é emitido como verificador'),
        (c.replace('S', 'ſ', 1), 'TAMANHO_INVALIDO', 'ſ (U+017F) não é a letra S: é removido, e não convertido'),
        (c.replace('S', 'ß', 1), 'TAMANHO_INVALIDO', 'ß (U+00DF) não vira SS: é removido'),
    ]
    a, b = usados[:2]
    item = lambda classe, tipo: {'classe': classe, 'tipo': tipo}  # noqa: E731
    reg = lambda *itens: {'versao': lnln.VERSAO, 'tipos': list(itens)}  # noqa: E731
    registros = [
        (reg(), []),
        (reg(item('pedido', a), item('cliente', b)), []),
        (reg(item('pedido', a), item('cliente', a)), ['TIPO_DUPLICADO']),
        (reg(item('pedido', a), item('pedido', b)), ['CLASSE_DUPLICADA']),
        (reg(item('pedido', a), item('pedido', a)), ['CLASSE_DUPLICADA']),
        (reg(item('pedido', a), item('sistema', 'Z9') | {'reservado': True}), []),
        (reg(item('pedido', 'Z6'), item('cliente', 'Z9')), ['TIPO_RESERVADO', 'TIPO_RESERVADO']),
        (reg(item('pedido', a) | {'reservado': True}), ['TIPO_RESERVADO']),
        (reg(item('pedido', a) | {'reservado': False}), ['ESTRUTURA_INVALIDA']),
        (reg(item('um', 'Z9') | {'reservado': True}, item('dois', 'Z9') | {'reservado': True}), []),
        (reg(item('um', 'Z9') | {'reservado': True}, item('um', 'Z8') | {'reservado': True}), ['CLASSE_DUPLICADA']),
        (reg(item('pedido', 'A0'), item('cliente', '1A')), ['TIPO_INVALIDO', 'TIPO_INVALIDO']),
        (reg(item('Pedido', a), item('', b)), ['CLASSE_INVALIDA', 'CLASSE_INVALIDA']),
        (reg({'classe': 'pedido'}), ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a) | {'hifen': False}, item('cliente', b)) | {'hifen': True}, []),
        (reg(item('pedido', a) | {'hifen': 'nao'}), ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a)) | {'hifen': None}, ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a)) | {'outro': 1}, ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a) | {'anteriores': ['B3', 'Z9']}, item('cliente', b)), []),
        (reg(item('pedido', a) | {'anteriores': ['B3']}, item('cliente', 'B3')), ['TIPO_DUPLICADO']),
        (reg(item('pedido', a) | {'anteriores': [a]}), ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a) | {'anteriores': []}), ['ESTRUTURA_INVALIDA']),
        (reg(item('pedido', a) | {'anteriores': ['b3']}), ['TIPO_INVALIDO']),
        (reg(item('um', 'B3') | {'compartilhado': True}, item('dois', 'B3') | {'compartilhado': True}), []),
        (reg(item('um', 'B3') | {'compartilhado': True}, item('dois', 'B3')), ['TIPO_DUPLICADO']),
        (reg(item('um', 'B3') | {'compartilhado': True}, item('dois', 'B3') | {'compartilhado': True}, item('tres', 'B3')), ['TIPO_DUPLICADO']),
        (reg(item('um', 'B3') | {'compartilhado': False}), ['ESTRUTURA_INVALIDA']),
        ({'versao': '1.0.1', 'tipos': []}, ['ESTRUTURA_INVALIDA']),
    ]
    z = lnln.montar('Z9' + c[4:])
    par_z9 = [item('um', 'Z9') | {'reservado': True, 'hifen': False}, item('dois', 'Z9') | {'reservado': True}]
    exibicao = [                                   # (registro, código, classe informada, como aparece)
        (reg(item('pedido', a)), c, None, f),
        (reg(item('pedido', a)) | {'hifen': False}, f, None, c),
        (reg(item('pedido', a) | {'hifen': True}) | {'hifen': False}, c, None, f),
        (reg(item('pedido', a) | {'hifen': False}) | {'hifen': True}, c, 'pedido', c),
        (reg(*par_z9), z, 'um', z), (reg(*par_z9), z, 'dois', lnln.formatar(z)), (reg(*par_z9), z, None, lnln.formatar(z)),
    ]
    saida = {
        'versao_especificacao': lnln.VERSAO, 'pesos': list(lnln.PESOS), 'modulo': lnln.MODULO,
        'tipos_reservados': list(lnln.TIPOS_RESERVADOS),
        'chave_de_teste': CHAVE_DE_TESTE, 'aviso': 'A chave de teste é pública. Nunca use num sistema.',
        'derivacao_tipo': tipos,
        'derivacao_tipo_outra_chave': {'chave': outra, 'tipos': [item(x, registro.sortear_tipo(x, [], outra)) for x in CLASSES[:4]]},
        'derivacao_id': ids, 'validos': validos,
        'invalidos': [{'entrada': e, 'erro': x, 'nota': n} for e, x, n in invalidos],
        'normalizacao': [{'entrada': f" {f.lower().replace('-', ' ', 1)} ", 'canonico': c, 'nota': 'minúsculas, espaços e hífens'}],
        'tipo_esperado': [
            {'entrada': c, 'tipo_esperado': a, 'aviso': None}, {'entrada': c, 'tipo_esperado': [b, a], 'aviso': None},
            {'entrada': c, 'tipo_esperado': b, 'aviso': 'TIPO_DIFERENTE'}, {'entrada': c, 'tipo_esperado': [], 'aviso': 'TIPO_DIFERENTE'},
        ],
        'registros': [{'registro': r, 'erros': e} for r, e in registros],
        'exibicao': [{'registro': r, 'entrada': x, 'classe': k, 'exibido': y} for r, x, k, y in exibicao],
    }
    assert 'S' in c, 'os casos com ſ e ß dependem de um S no exemplo'
    for v in saida['invalidos']:                   # o arquivo nunca sai em desacordo com a referência
        assert lnln.validar(v['entrada']).erro == v['erro'], v
    for v in saida['registros']:
        assert [e for e, _ in registro.conferir(v['registro'])] == v['erros'], v
    (RAIZ / 'vetores-teste.json').write_text(json.dumps(saida, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    especificacao = RAIZ / 'LNLN.md'
    antes, marca, _ = especificacao.read_text(encoding='utf-8').partition(MARCA)
    assert marca, 'o Apêndice D não foi encontrado na especificação'
    especificacao.write_text(antes + marca + apendice(saida), encoding='utf-8')
    print(f"{len(validos)} válidos, {len(invalidos)} inválidos, {len(tipos)} tipos, {len(ids)} IDs, {len(registros)} registros")
    print('exemplo', f, [(t['classe'], t['tipo']) for t in tipos], saida['derivacao_tipo_outra_chave']['tipos'])


if __name__ == '__main__':
    main()
