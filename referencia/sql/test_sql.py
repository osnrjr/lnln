# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
"""
Confere o lnln.sql em bancos de verdade: extrai os modelos do próprio arquivo, grava códigos certos e errados e compara
o que cada banco aceitou com o validador em Python.

    python3 test_sql.py                                               só SQLite, que vem com o Python
    LNLN_PSQL="psql -d teste" python3 test_sql.py                     também PostgreSQL
    LNLN_MYSQL="mysql teste" LNLN_MARIADB="mariadb teste" python3 test_sql.py

Cada variável é o comando que abre o cliente num banco VAZIO, só para o teste: as tabelas pedido, livre, pedido_compacto,
lnln_emitido, lnln_tipo e resultado são apagadas e criadas de novo.
"""
from __future__ import annotations

import json
import os
import random
import re
import shlex
import sqlite3
import subprocess
import sys
import unittest
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path[:0] = [str(AQUI.parent / 'python'), str(AQUI.parents[1] / 'ferramentas')]
import comparar_motores  # noqa: E402
import lnln  # noqa: E402
import registro  # noqa: E402

SQL = (AQUI / 'lnln.sql').read_text(encoding='utf-8')
VETORES = json.loads((AQUI.parents[1] / 'vetores-teste.json').read_text(encoding='utf-8'))
TIPO = 'Q9'
ENTRADAS = comparar_motores.entradas()          # as mesmas do entradas-teste.json
TABELAS = ('pedido', 'livre', 'pedido_compacto', 'resultado', 'lnln_emitido', 'lnln_tipo')


def texto(valor: str | None) -> str:
    return 'NULL' if valor is None else "'" + valor.replace("'", "''") + "'"


def linha_tipo(classe: str, tipo: str, atual: bool, reservado: bool, compartilhado: bool) -> str:
    marcas = ', '.join(str(bool(x)).upper() for x in (atual, reservado, compartilhado))
    return f'INSERT INTO lnln_tipo (classe, tipo, atual, reservado, compartilhado) VALUES ({texto(classe)}, {texto(tipo)}, {marcas})'


def modelo(secao: str, inicio: str) -> str:
    """Comando comentado do lnln.sql, da linha que começa com `inicio` até o ponto e vírgula."""
    texto = re.split(r'^-- -{10,} ', SQL, flags=re.M)
    corpo = next(p for p in texto if p.startswith(secao))
    linhas = [re.sub(r'^-- ?', '', x) for x in corpo.split('\n')]
    i = next(n for n, x in enumerate(linhas) if x.startswith(inicio))
    f = next(n for n in range(i, len(linhas)) if linhas[n].rstrip().endswith(';'))
    return '\n'.join(linhas[i:f + 1])


def sem_tipo(comando: str) -> str:
    """O mesmo modelo, na tabela `livre` e sem a parte recomendada que confere o tipo."""
    comando = re.sub(rf"^.*= '{TIPO}'.*\n", '', comando, flags=re.M).replace(f", '{TIPO}')", ')')
    return comando.replace('chk_pedido', 'chk_livre').replace('TABLE pedido', 'TABLE livre')


def codigos() -> list[str]:
    """Códigos certos e errados, sem aspas nem espaços no fim (o CHAR do banco os descartaria antes de conferir)."""
    sorteio, chave = random.Random(102), VETORES['chave_de_teste']
    certos = [v['canonico'] for v in VETORES['validos']]
    certos += [lnln.gerar(TIPO, chave, sorteio.randbytes(16)) for _ in range(150)]
    todos = dict.fromkeys(certos)
    todos |= dict.fromkeys(v['entrada'] for v in VETORES['invalidos'] if v['entrada'].isascii() and len(v['entrada']) <= 16)
    base = certos[0]
    for i in range(16):
        todos |= dict.fromkeys(base[:i] + c + base[i + 1:] for c in lnln.LETRAS + lnln.DIGITOS + '0')
        todos |= dict.fromkeys(base[:i] + base[j] + base[i + 1:j] + base[i] + base[j + 1:] for j in range(i + 1, 16))
    todos |= dict.fromkeys([base.lower(), base[:15], ' ' + base[:15], base[:8] + '-' + base[8:15], base[:2] + 'Z9' + base[4:]])
    return list(todos)


class SQLite:
    secao, prefixo = 'SQLite', 'CREATE TABLE pedido'

    def __init__(self):
        self.bd = sqlite3.connect(':memory:', isolation_level=None)
        self.bd.execute('PRAGMA foreign_keys = ON')

    def rodar(self, comandos: list[str]) -> None:
        """Executa todos; os que o banco recusar por restrição são ignorados."""
        for c in comandos:
            try:
                self.bd.execute(c)
            except sqlite3.IntegrityError:
                pass

    def ler(self, consulta: str) -> list[str]:
        return ['|'.join(map(str, linha)) for linha in self.bd.execute(consulta)]

    def fechar(self) -> None:
        self.bd.close()


class PorComando:
    """PostgreSQL, MySQL e MariaDB, pelo cliente de linha de comando. O cliente segue adiante depois de cada recusa."""

    def __init__(self, variavel: str, opcoes: list[str]):
        self.comando = shlex.split(os.environ[variavel]) + opcoes
        self.postgres = variavel == 'LNLN_PSQL'
        self.secao, self.prefixo = ('PostgreSQL' if self.postgres else 'MySQL'), 'ALTER TABLE pedido'
        self.recusas = r'violates|value too long' if self.postgres else r'^ERROR (1062|1366|1406|1452|3819|4025) '

    def _chamar(self, texto: str) -> subprocess.CompletedProcess:
        return subprocess.run(self.comando, input=texto, capture_output=True, text=True, timeout=120)

    def rodar(self, comandos: list[str]) -> None:
        r = self._chamar('\n'.join(c if c.rstrip().endswith(';') else c + ';' for c in comandos))
        erros = [x for x in r.stderr.split('\n') if re.match(r'(psql.*)?ERROR|.*FATAL', x) and not re.search(self.recusas, x)]
        if erros:
            raise AssertionError('\n'.join(erros[:5]))

    def ler(self, consulta: str) -> list[str]:
        r = self._chamar(consulta + ';')
        if r.returncode:
            raise AssertionError(r.stderr)
        return [x.replace('\t', '|') for x in r.stdout.split('\n') if x]

    def fechar(self) -> None:
        self.rodar([f'DROP TABLE IF EXISTS {t}' for t in TABELAS])


class Modelos:
    """Os mesmos testes para todos os bancos. As subclasses dizem como abrir cada um."""

    def abrir(self):
        raise NotImplementedError

    def setUp(self):
        self.banco = self.abrir()
        self.addCleanup(self.banco.fechar)
        self.banco.rodar([f'DROP TABLE IF EXISTS {t}' for t in TABELAS])

    def adaptar(self, comando: str) -> str:
        """O que os comentários do lnln.sql mandam ajustar em cada banco."""
        if 'classe GLOB' in comando and self.banco.secao != 'SQLite':
            regra = re.search(rf'^--   {self.banco.secao}\S*:\s+(CHECK .*)$', SQL, re.M)[1]
            comando = re.sub(r'(?m)^  CHECK \(classe GLOB.*$', lambda _: f'  {regra}', comando)
        if self.banco.secao == 'PostgreSQL':
            return comando.replace('id_interno CHAR(16) NOT NULL', 'id_interno CHAR(16) COLLATE "C" NOT NULL')
        if self.banco.secao == 'MySQL':
            return re.sub(r'\);\s*$', ') CHARACTER SET ascii COLLATE ascii_bin;', comando)
        return comando

    def criar_pedido(self) -> None:
        comando = modelo(self.banco.secao, self.banco.prefixo)
        if self.banco.secao == 'SQLite':
            self.banco.rodar([comando, sem_tipo(comando)])
            return
        if self.banco.secao == 'PostgreSQL':
            self.banco.rodar([SQL[SQL.index('CREATE OR REPLACE FUNCTION'):SQL.index('$$;') + 3]])
        self.banco.rodar(['CREATE TABLE pedido (id INTEGER)', 'CREATE TABLE livre (id INTEGER)', comando, sem_tipo(comando)])

    def test_estrutura_igual_a_do_validador(self):
        self.criar_pedido()
        casos = codigos()
        self.banco.rodar([f"INSERT INTO {t} (id_interno) VALUES ('{c}')" for t in ('pedido', 'livre') for c in casos])
        certos = {c for c in casos if c == lnln.normalizar(c) and lnln.validar(c)}
        self.assertGreater(len(certos), 150)
        self.assertGreater(len(casos) - len(certos), 500)
        self.assertEqual(set(self.banco.ler('SELECT id_interno FROM livre')), certos)
        self.assertEqual(set(self.banco.ler('SELECT id_interno FROM pedido')), {c for c in certos if c[:2] == TIPO})

    def test_repetido_e_recusado_e_nulo_e_aceito(self):
        self.criar_pedido()
        c = next(v['canonico'] for v in VETORES['validos'] if v['tipo'] == TIPO)
        self.banco.rodar([f"INSERT INTO pedido (id_interno) VALUES ('{c}')"] * 2 + ['INSERT INTO pedido (id_interno) VALUES (NULL)'] * 2)
        self.assertEqual(self.banco.ler('SELECT COUNT(*), COUNT(id_interno) FROM pedido'), ['3|1'])

    def test_forma_compacta_so_aceita_a_faixa_do_tipo(self):
        self.banco.rodar([modelo('Forma compacta', 'CREATE TABLE pedido_compacto')])
        primeiro, ultimo = (lnln.para_inteiro(lnln.montar(TIPO + p * 6)) for p in ('A1', 'Z9'))
        self.banco.rodar([f'INSERT INTO pedido_compacto VALUES ({n})' for n in (primeiro - 1, primeiro, primeiro, ultimo, ultimo + 1)])
        self.assertEqual(self.banco.ler('SELECT id_interno FROM pedido_compacto ORDER BY 1'), [str(primeiro), str(ultimo)])

    def test_tabela_unica_impede_o_mesmo_codigo_em_duas_classes(self):
        self.banco.rodar([self.adaptar(modelo('Tabela única', 'CREATE TABLE lnln_emitido'))])
        c = lnln.gerar('Z9', VETORES['chave_de_teste'], bytes(16))
        self.banco.rodar([f"INSERT INTO lnln_emitido (id_interno, classe) VALUES ('{c}', '{x}')" for x in ('um', 'dois')])
        self.assertEqual(self.banco.ler('SELECT classe FROM lnln_emitido'), ['um'])

    def test_registro_de_tipos(self):
        self.banco.rodar([self.adaptar(modelo('Registro de tipos no banco', 'CREATE TABLE lnln_tipo'))])
        casos = [                       # classe, tipo, atual, reservado, compartilhado, aceito?
            ('pedido', 'Q9', 1, 0, 0, True), ('cliente', 'Q9', 1, 0, 0, False), ('cliente', 'A2', 1, 0, 0, True),
            ('pedido', 'B2', 1, 0, 0, False), ('pedido', 'B2', 0, 0, 0, True), ('produto', 'B2', 1, 0, 0, False),
            ('sistema', 'Z9', 1, 1, 0, True), ('rotina', 'Z9', 1, 1, 0, True), ('outra', 'Z8', 1, 0, 0, False),
            ('outra', 'C3', 1, 1, 0, False), ('um', 'B3', 1, 0, 1, True), ('dois', 'B3', 1, 0, 1, True),
            ('ruim', 'A0', 1, 0, 0, False), ('ruim', '1A', 1, 0, 0, False), ('ruim', 'a1', 1, 0, 0, False),
        ]
        v = lambda b: 'TRUE' if b else 'FALSE'  # noqa: E731
        self.banco.rodar([f"INSERT INTO lnln_tipo (classe, tipo, atual, reservado, compartilhado) VALUES ('{c}', '{t}', {v(a)}, {v(r)}, {v(s)})"
                          for c, t, a, r, s, _ in casos])
        self.assertEqual(set(self.banco.ler('SELECT classe, tipo FROM lnln_tipo')), {f'{c}|{t}' for c, t, *_, ok in casos if ok})


    # ------------------------------------------------------------ entradas do entradas-teste.json
    def test_entradas_textos(self):
        """Os 9.002 textos: o banco só guarda a forma canônica de um código válido."""
        self.criar_pedido()
        casos = list(dict.fromkeys(t for t, in ENTRADAS['validar'] if t))
        base = next(c for c in casos if lnln.validar(c))
        casos += [base + fim for fim in (' ', '\n', '\t', '-', 'A')]
        self.banco.rodar([f'INSERT INTO livre (id_interno) VALUES ({texto(c)})' for c in casos])
        certos = {c for c in casos if c == lnln.normalizar(c) and lnln.validar(c)}
        self.assertEqual(set(self.banco.ler('SELECT id_interno FROM livre')), certos)
        self.assertEqual(set(self.banco.ler('SELECT id_interno, substr(id_interno, 1, 2) FROM livre')), {f'{c}|{lnln.extrair_tipo(c)}' for c in certos})

    def test_entradas_gerados(self):
        self.criar_pedido()
        gerados = {c for a in ENTRADAS['gerar'] if (c := comparar_motores.responder('gerar', a)) != 'ERRO'}
        self.banco.rodar([f'INSERT INTO livre (id_interno) VALUES ({texto(c)})' for c in gerados])
        self.assertEqual(set(self.banco.ler('SELECT id_interno FROM livre')), gerados)

    def test_entradas_inteiros(self):
        limites = re.search(r'BETWEEN 0 AND \d+', SQL)[0]
        comando = re.sub(r'BETWEEN \d+ AND \d+', limites, modelo('Forma compacta', 'CREATE TABLE pedido_compacto'))
        inteiros = [n for n, in ENTRADAS['de_inteiro']]
        inteiros += [n for a in ENTRADAS['para_inteiro'] if (n := comparar_motores.responder('para_inteiro', a)) != 'ERRO']
        self.banco.rodar([comando, *(f'INSERT INTO pedido_compacto VALUES ({n})' for n in dict.fromkeys(inteiros))])
        certos = {n for n in inteiros if comparar_motores.responder('de_inteiro', [n]) != 'ERRO'}
        self.assertEqual(set(self.banco.ler('SELECT id_interno FROM pedido_compacto')), certos)

    def criar_tipos(self) -> None:
        self.banco.rodar([self.adaptar(modelo('Registro de tipos no banco', 'CREATE TABLE lnln_tipo'))])

    def test_entradas_tipos_e_classes(self):
        self.criar_tipos()
        ch = 'AQZaz0159-ſ'
        tipos = [a + b for a in ch for b in ch] + ['', 'Q', 'Q95', 'Q9 x', *lnln.tipos_sorteaveis(), *lnln.TIPOS_RESERVADOS]
        tipos = list(dict.fromkeys(tipos))
        self.banco.rodar([linha_tipo(f'c{i}', t, True, t in lnln.TIPOS_RESERVADOS, False) for i, t in enumerate(tipos)])
        self.assertEqual(set(self.banco.ler('SELECT tipo FROM lnln_tipo')), {*lnln.tipos_sorteaveis(), *lnln.TIPOS_RESERVADOS})
        self.banco.rodar(['DELETE FROM lnln_tipo'])
        classes = [c for c in dict.fromkeys(a[0] for a in ENTRADAS['sortear_tipo']) if len(c) <= 100] + ['a.b.c', '.a', 'a.1', 'a b', 'a-b', '_a', 'a\n', 'aB']
        self.banco.rodar([linha_tipo(c, 'Z9', True, True, False) for c in classes])
        self.assertEqual(set(self.banco.ler('SELECT classe FROM lnln_tipo')), {c for c in classes if registro.NOME_CLASSE.fullmatch(c)})

    def test_entradas_registros(self):
        """Registro certo cabe inteiro na tabela, sem conflito; com erro, perde alguma linha ou aparece na conferência."""
        self.criar_tipos()
        comandos, esperado = ['CREATE TABLE resultado (n INTEGER, linhas INTEGER, conflitos INTEGER)'], {}
        conferencia = modelo('Registro de tipos no banco', 'SELECT tipo').rstrip(';')
        for n, (g,) in enumerate(ENTRADAS['conferir_registro']):
            erros = [e for e, _ in registro.conferir(g)]
            if 'ESTRUTURA_INVALIDA' in erros:                    # não há como escrever em colunas
                continue
            linhas = [linha_tipo(i['classe'], t, k == 0, 'reservado' in i if k == 0 else t in lnln.TIPOS_RESERVADOS, 'compartilhado' in i)
                      for i in g['tipos'] for k, t in enumerate([i['tipo'], *i.get('anteriores', [])])]
            esperado[n] = (len(linhas), erros, g)
            comandos += [*linhas, f'INSERT INTO resultado SELECT {n}, COUNT(*), (SELECT COUNT(*) FROM ({conferencia}) AS c) FROM lnln_tipo',
                         'DELETE FROM lnln_tipo']
        self.banco.rodar(comandos)
        obtido = {int(n): (int(linhas), int(conflitos)) for n, linhas, conflitos in (x.split('|') for x in self.banco.ler('SELECT * FROM resultado'))}
        diferentes = [(e, g) for n, (total, e, g) in esperado.items() if (obtido[n] == (total, 0)) != (not e)]
        self.assertGreater(len(esperado), 800)
        self.assertEqual(len(diferentes), 0, f'{len(diferentes)} de {len(esperado)}: {diferentes[:4]}')

    def test_entradas_passos_do_registro(self):
        self.criar_tipos()
        tipos: dict[str, str] = {}
        for i in range(1, 121):
            tipos[f'c{i}'] = registro.sortear_tipo(f'c{i}', tipos.values(), VETORES['chave_de_teste'])
        self.banco.rodar([linha_tipo(c, t, True, False, False) for c, t in tipos.items()])
        self.banco.rodar([linha_tipo(c, 'Z9', True, True, False) for c in ('sistema', 'auditoria')])
        self.banco.rodar([                                       # todos recusados
            linha_tipo('c1', tipos['c1'], True, False, False), linha_tipo('Errada', 'Z9', True, True, False),
            linha_tipo('sistema', 'Z8', True, True, False), linha_tipo('nova', tipos['c1'], True, False, False)])
        self.banco.rodar(["UPDATE lnln_tipo SET hifen = TRUE WHERE classe IN ('c3', 'c5')", "UPDATE lnln_tipo SET hifen = NULL WHERE classe = 'c5'",
                          "UPDATE lnln_tipo SET hifen = TRUE WHERE classe = 'nao_existe'"])
        certo = {f'{c}|{t}' for c, t in (tipos | {'sistema': 'Z9', 'auditoria': 'Z9'}).items()}
        self.assertEqual(set(self.banco.ler('SELECT classe, tipo FROM lnln_tipo WHERE atual')), certo)
        self.assertEqual(self.banco.ler('SELECT classe FROM lnln_tipo WHERE hifen IS NOT NULL'), ['c3'])
        self.assertEqual(self.banco.ler(modelo('Registro de tipos no banco', 'SELECT tipo').rstrip(';')), [])

    def test_consultas_de_apoio(self):
        """Refazer o registro, achar repetidos entre tabelas, preencher a tabela única e exigir a chave estrangeira."""
        self.criar_pedido()
        um, dois, outro = (lnln.gerar(t, VETORES['chave_de_teste'], bytes([n] * 16)) for n, t in enumerate((TIPO, TIPO, 'A1')))
        self.banco.rodar([f'INSERT INTO {t} (id_interno) VALUES ({texto(c)})' for t, c in
                          (('pedido', um), ('pedido', dois), ('pedido', None), ('livre', um), ('livre', outro))])
        consulta = lambda inicio: re.search(rf'^--   ({inicio}.*);$', SQL, re.M)[1]  # noqa: E731
        self.assertEqual(self.banco.ler(consulta("SELECT DISTINCT 'pedido'")), [f'pedido|{TIPO}'])
        self.assertEqual(self.banco.ler(consulta('SELECT id_interno FROM pedido INTERSECT').replace('cliente', 'livre')), [um])
        self.banco.rodar([self.adaptar(modelo('Tabela única', 'CREATE TABLE lnln_emitido')), consulta('INSERT INTO lnln_emitido')])
        self.assertEqual(set(self.banco.ler('SELECT id_interno, classe FROM lnln_emitido')), {f'{um}|pedido', f'{dois}|pedido'})
        chave = re.search(r'^--   (FOREIGN KEY .*)$', SQL, re.M)[1]
        self.banco.rodar([self.adaptar(f'CREATE TABLE resultado (id_interno CHAR(16) NOT NULL, {chave});'),
                          *(f'INSERT INTO resultado VALUES ({texto(c)})' for c in (um, outro))])
        self.assertEqual(self.banco.ler('SELECT id_interno FROM resultado'), [um])


class SQLiteTests(Modelos, unittest.TestCase):
    def abrir(self):
        return SQLite()

    def test_exemplo_usa_a_mesma_restricao(self):
        juntar = lambda s: ' '.join(s.split())  # noqa: E731
        restricao = modelo('SQLite', 'CREATE TABLE pedido')
        restricao = restricao[restricao.index('id_interno GLOB'):restricao.rindex('% 233 = 0')]
        self.assertIn(juntar(restricao), juntar((AQUI.parent / 'exemplo' / 'esquema.sql').read_text(encoding='utf-8')))


@unittest.skipUnless(os.environ.get('LNLN_PSQL'), 'defina LNLN_PSQL para testar o PostgreSQL')
class PostgreSQLTests(Modelos, unittest.TestCase):
    def abrir(self):
        return PorComando('LNLN_PSQL', ['-X', '-q', '-A', '-t'])

    def test_entradas_funcao(self):
        """lnln_valido responde por texto: só a forma canônica vale, e o segundo argumento exige o tipo."""
        self.criar_pedido()
        casos = [(t, None) for t, in ENTRADAS['validar']] + [(t, e) for t, e in ENTRADAS['validar_com_tipo'] if isinstance(e, str)]
        valores = ', '.join(f'({i}, {texto(t)}, {texto(e)})' for i, (t, e) in enumerate(casos))
        aceitos = set(self.banco.ler(f'SELECT i FROM (VALUES {valores}) AS v (i, t, e) WHERE lnln_valido(t, e)'))
        certo = lambda t, e: bool(t) and t == lnln.normalizar(t) and bool(lnln.validar(t)) and e in (None, t[:2])  # noqa: E731
        self.assertEqual(aceitos, {str(i) for i, (t, e) in enumerate(casos) if certo(t, e)})


@unittest.skipUnless(os.environ.get('LNLN_MYSQL'), 'defina LNLN_MYSQL para testar o MySQL')
class MySQLTests(Modelos, unittest.TestCase):
    def abrir(self):
        return PorComando('LNLN_MYSQL', ['--force', '--batch', '--skip-column-names', '--default-character-set=utf8mb4'])


@unittest.skipUnless(os.environ.get('LNLN_MARIADB'), 'defina LNLN_MARIADB para testar o MariaDB')
class MariaDBTests(Modelos, unittest.TestCase):
    def abrir(self):
        return PorComando('LNLN_MARIADB', ['--force', '--batch', '--skip-column-names', '--default-character-set=utf8mb4'])


if __name__ == '__main__':
    unittest.main()
