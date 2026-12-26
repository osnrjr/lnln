// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Testes da implementação de referência LNLN 1.0.2.  Rodar:  node --test lnln.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  VERSAO, PESOS, MODULO, TIPOS_RESERVADOS, LETRAS, DIGITOS,
  montar, formatar, validar, gerar, candidatosCorrecao, extrairTipo, extrairDados,
  novaChave, paraInteiro, deInteiro, conferirRegistro, sortearTipo, exibir,
  tipoDaClasse, usaTabelaUnica, emitir,
} from './lnln.mjs';

const VETORES = JSON.parse(readFileSync(new URL('../../vetores-teste.json', import.meta.url), 'utf8'));
const EXEMPLO = VETORES.validos[0].canonico;
const CHAVE = VETORES.chave_de_teste;
const deHex = (h) => Uint8Array.from(h.match(/../g), (x) => parseInt(x, 16));

test('constantes normativas iguais às dos vetores', () => {
  assert.equal(VERSAO, VETORES.versao_especificacao);
  assert.deepEqual([...PESOS], VETORES.pesos);
  assert.equal(MODULO, VETORES.modulo);
  assert.deepEqual([...TIPOS_RESERVADOS], VETORES.tipos_reservados);
});

test('vetores válidos', () => {
  for (const v of VETORES.validos) {
    assert.equal(montar(v.dados_14), v.canonico);
    assert.equal(formatar(v.canonico), v.formatado);
    assert.equal(extrairTipo(v.formatado), v.tipo);
    assert.equal(extrairDados(v.formatado), v.dados_14);
    assert.equal(validar(v.formatado).valido, true);
    assert.equal(String(paraInteiro(v.formatado)), v.inteiro);
    assert.equal(deInteiro(BigInt(v.inteiro)), v.canonico);
  }
  assert.throws(() => paraInteiro('X'));
  assert.throws(() => deInteiro(234n ** 7n));
});

test('vetores inválidos com código de erro', () => {
  for (const v of VETORES.invalidos) assert.equal(validar(v.entrada).erro, v.erro, v.entrada);
});

test('normalização e tipo esperado', () => {
  for (const v of VETORES.normalizacao) assert.equal(validar(v.entrada).canonico, v.canonico);
  for (const v of VETORES.tipo_esperado) {
    const r = validar(v.entrada, v.tipo_esperado);
    assert.deepEqual([r.valido, r.aviso], [true, v.aviso]);
  }
  assert.equal(validar(EXEMPLO).aviso, null);
  for (const tipo of ['', 'q9', ['']]) assert.throws(() => validar(EXEMPLO, tipo), RangeError);
});

test('toda troca de um caractere e toda transposição são detectadas', () => {
  for (const { canonico: s } of VETORES.validos) {
    for (let i = 0; i < 16; i++) {
      for (const ch of LETRAS + DIGITOS + '0') {
        if (ch !== s[i]) assert.equal(validar(s.slice(0, i) + ch + s.slice(i + 1)).valido, false);
      }
      for (let j = i + 1; j < 16; j++) {
        if (s[i] === s[j]) continue;
        const t = [...s];
        [t[i], t[j]] = [t[j], t[i]];
        assert.equal(validar(t.join('')).valido, false);
      }
    }
  }
});

test('tipos e identificadores derivados da chave', async () => {
  for (const v of VETORES.derivacao_tipo) assert.equal(await sortearTipo(v.classe, v.usados, CHAVE), v.tipo);
  const [primeira, avisos] = [VETORES.derivacao_tipo[0], []];
  await sortearTipo(primeira.classe, [primeira.tipo], CHAVE, (t) => avisos.push(t));
  assert.deepEqual(avisos, [primeira.tipo]);
  const comuns = [...LETRAS].flatMap((l) => [...DIGITOS].map((n) => l + n)).filter((t) => !TIPOS_RESERVADOS.includes(t));
  assert.equal(comuns.length, 230);
  await assert.rejects(sortearTipo('pedido', comuns, CHAVE), /cheio/);
  assert.equal(await sortearTipo('pedido', comuns.slice(1), CHAVE), 'A1');
  const outra = VETORES.derivacao_tipo_outra_chave;
  for (const v of outra.tipos) assert.equal(await sortearTipo(v.classe, [], outra.chave), v.tipo);
  for (const v of VETORES.derivacao_id) assert.equal(await gerar(v.tipo, CHAVE, deHex(v.sorteio_hex)), v.canonico);
});

test('registro de tipos: cada conflito é apontado', () => {
  for (const v of VETORES.registros) assert.deepEqual(conferirRegistro(v.registro).map((p) => p.erro), v.erros);
  assert.equal(conferirRegistro(null)[0].erro, 'ESTRUTURA_INVALIDA');
});

test('exibição com ou sem hífen, geral e por classe', () => {
  for (const v of VETORES.exibicao) assert.equal(exibir(v.entrada, v.registro, v.classe), v.exibido);
});

test('emissão: sorteia outro código quando o banco recusa', async () => {
  const registro = { versao: VERSAO, tipos: [{ classe: 'pedido', tipo: 'Q9' }, { classe: 'sistema', tipo: 'Z9', reservado: true }] };
  assert.equal(tipoDaClasse(registro, 'pedido'), 'Q9');
  assert.deepEqual([usaTabelaUnica(registro, 'pedido'), usaTabelaUnica(registro, 'sistema')], [false, true]);
  const recebidos = [];
  const codigo = await emitir(registro, 'sistema', CHAVE, (c, unica) => { recebidos.push([c, unica]); return recebidos.length === 3; });
  assert.equal(new Set(recebidos.map(([c]) => c)).size, 3);
  assert.deepEqual(recebidos.at(-1), [codigo, true]);
  await assert.rejects(emitir(registro, 'pedido', CHAVE, () => false), /já existiam/);
  await assert.rejects(emitir(registro, 'pedido', CHAVE, () => { throw new TypeError('banco'); }), TypeError);
  await assert.rejects(emitir(registro, 'outra', CHAVE, () => true), RangeError);
  const conflito = { versao: VERSAO, tipos: [{ classe: 'a', tipo: 'Q9' }, { classe: 'b', tipo: 'Q9' }] };
  await assert.rejects(emitir(conflito, 'a', CHAVE, () => true), /TIPO_DUPLICADO/);
});

test('geração: válidos, tipo preservado; chave e tipo errados recusados', async () => {
  for (let k = 0; k < 300; k++) assert.equal(validar(await gerar('R1', CHAVE), 'R1').valido, true);
  for (const tipo of ['R0', '1R', 'r1', 'R', 'R11', '11', '', 11, null]) await assert.rejects(gerar(tipo, CHAVE));
  for (const chave of [undefined, '', 'abc', CHAVE.slice(1), `${CHAVE.slice(1)}g`]) await assert.rejects(gerar('R1', chave));
  const quaseChave = `${CHAVE.slice(1)}g`;
  await assert.rejects(gerar('R1', quaseChave), (erro) => !erro.message.includes(quaseChave.slice(0, 8)));
  assert.match(novaChave(), /^[0-9a-f]{64}$/);
});

test('candidatos de correção incluem o original', () => {
  const errado = EXEMPLO.slice(0, -1) + (EXEMPLO.at(-1) === '1' ? '2' : '1');
  assert.ok(candidatosCorrecao(errado).includes(EXEMPLO));
  assert.deepEqual(candidatosCorrecao(EXEMPLO), []);
});

test('os tipos TypeScript declaram exatamente o que o módulo exporta', async () => {
  const tipos = readFileSync(new URL('./lnln.d.mts', import.meta.url), 'utf8');
  const declarados = [...tipos.matchAll(/^export (?:const|function) (\w+)/gm)].map((m) => m[1]);
  assert.deepEqual(declarados.sort(), Object.keys(await import('./lnln.mjs')).sort());
});
