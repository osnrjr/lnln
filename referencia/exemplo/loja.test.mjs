// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Teste com dois usuários (especificação, seção 10.6).  Rodar, com Node 24:  node --test loja.test.mjs
import { describe, test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { gerar } from '../javascript/lnln.mjs';
import * as emJavaScript from './loja.mjs';

// Nem todo Node executa TypeScript: o do Ubuntu, por exemplo, não. Nele, só a versão em JavaScript é testada.
const emTypeScript = process.features.typescript ? await import('./loja.mts') : null;

const CHAVE = JSON.parse(readFileSync(new URL('../../vetores-teste.json', import.meta.url), 'utf8')).chave_de_teste;

for (const [linguagem, loja] of [['JavaScript', emJavaScript], ['TypeScript', emTypeScript]]) describe(linguagem, { skip: loja === null && 'este Node não executa TypeScript' }, () => {
  let bd, uuid, codigo;

  beforeEach(async () => {
    bd = loja.abrirBanco();
    ({ uuid, codigo } = await loja.criarPedido(bd, 'bruno', 'pedido de Bruno', CHAVE));
  });

  test('Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros', () => {
    assert.equal(loja.buscar(bd, 'ana', codigo, '198.51.100.7'), null);
    assert.equal(loja.ver(bd, 'ana', uuid), null);
    assert.equal(loja.alterar(bd, 'ana', uuid, 'trocado'), false);
    assert.equal(loja.excluir(bd, 'ana', uuid), false);
    assert.equal(loja.ver(bd, 'bruno', uuid), 'pedido de Bruno');
  });

  test('Bruno consegue tudo: a recusa a Ana veio da permissão', () => {
    assert.equal(loja.buscar(bd, 'bruno', codigo.toLowerCase(), '203.0.113.9'), uuid);
    assert.equal(loja.alterar(bd, 'bruno', uuid, 'novo'), true);
    assert.equal(loja.ver(bd, 'bruno', uuid), 'novo');
    assert.equal(loja.excluir(bd, 'bruno', uuid), true);
  });

  test('sem o dono na consulta, o UUID não protege', () => {
    assert.equal(loja.verERRADO(bd, 'ana', uuid), 'pedido de Bruno'); // IDOR
  });

  test('mesma resposta e registros diferentes', async () => {
    const errado = codigo.slice(0, -1) + (codigo.at(-1) === '1' ? '2' : '1');
    for (const digitado of [codigo, await gerar('Q9', CHAVE), errado, 'abc']) {
      assert.equal(loja.buscar(bd, 'ana', digitado, '198.51.100.7'), null);
    }
    const linhas = bd.prepare('SELECT * FROM evento ORDER BY rowid').all();
    assert.deepEqual(linhas.map((l) => l.evento), ['SEM_PERMISSAO', 'INEXISTENTE', 'VERIFICADOR_INVALIDO', 'TAMANHO_INVALIDO']);
    assert.equal(JSON.stringify(linhas).includes(codigo), false);
  });

  test('limite por usuário, sem atingir quem está na mesma rede', async () => {
    for (let i = 0; i < loja.MAXIMO; i++) loja.buscar(bd, 'ana', await gerar('Q9', CHAVE), '198.51.100.7');
    assert.throws(() => loja.buscar(bd, 'ana', codigo, '198.51.100.7'), loja.MuitasTentativas);
    assert.equal(loja.buscar(bd, 'bruno', codigo, '198.51.100.7'), uuid);
  });

  test('o banco aponta repetição e estrutura inválida com códigos diferentes', () => {
    const inserir = (c) => bd.prepare('INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)').run(c + Math.random(), c, 'x', 'x');
    assert.throws(() => inserir(codigo), { errcode: 2067 });
    assert.throws(() => inserir('A1A1A1A1A1A1A1A1'), { errcode: 275 }); // CHECK
  });
});
