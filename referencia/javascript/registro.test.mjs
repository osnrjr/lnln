// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Testes do registro de tipos, os mesmos de ../python/test_lnln.py.  Rodar:  node --test registro.test.mjs
import { test, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync, unlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { REGEX_CANONICA, TIPO_DIFERENTE, VERSAO, formatar, montar, novaChave, tiposSorteaveis, validar } from './lnln.mjs';
import { Registro, RegistroAusente, RegistroInvalido, main } from './registro.mjs';

const VETORES = JSON.parse(readFileSync(new URL('../../vetores-teste.json', import.meta.url), 'utf8'));
const CHAVE = VETORES.chave_de_teste;
const SORTEAVEIS = tiposSorteaveis();
let pasta, arquivo, avisos;
const avisar = (texto) => avisos.push(texto);
const criar = (chave = CHAVE) => Registro.criar(arquivo, chave, avisar);
const abrir = (chave = CHAVE) => new Registro(arquivo, chave, avisar);
const gravar = (tipos) => writeFileSync(arquivo, JSON.stringify({ versao: VERSAO, tipos }));

beforeEach(() => {
  pasta = mkdtempSync(join(tmpdir(), 'lnln-'));
  arquivo = join(pasta, 'tipos.json');
  avisos = [];
});
afterEach(() => rmSync(pasta, { recursive: true }));

test('registrar é estável e não repete; esgotado, falha sem usar reservado', async () => {
  const r = await criar();
  const tipos = [];
  for (let i = 0; i < 230; i++) tipos.push(await r.registrar(`classe_${i}`));
  assert.deepEqual([...tipos].sort(), [...SORTEAVEIS].sort());
  await assert.rejects(r.registrar('mais_uma'), /cheio.*Escolha um reservado/);
  const reaberto = abrir(novaChave()); // outra chave não muda o que já existe
  assert.deepEqual([...reaberto.tipos.values()], tipos);
  assert.equal(await reaberto.registrar('classe_7'), tipos[7]);
  for (let i = 0; i < 10; i++) assert.equal(await r.registrar(`extra_${i}`, 'Z6'), 'Z6');
});

test('trocar ou perder a chave não afeta o que já foi distribuído', async () => {
  const antes = await criar();
  const ids = new Map();
  for (let i = 0; i < 40; i++) {
    await antes.registrar(`classe_${i}`);
    ids.set(`classe_${i}`, await antes.gerar(`classe_${i}`));
  }
  const depois = abrir(novaChave());
  for (let i = 0; i < 40; i++) await depois.registrar(`nova_${i}`);
  assert.equal(new Set(depois.tipos.values()).size, 80);
  for (const [classe, id] of ids) assert.deepEqual([depois.tipo(classe), depois.validar(id, classe).aviso], [antes.tipo(classe), null]);
  assert.equal(await abrir('').registrar('classe_0'), antes.tipo('classe_0'));
});

test('tipo com dono: avisa e sorteia o próximo', async () => {
  const [primeiro, segundo] = VETORES.derivacao_tipo.filter((v) => v.classe === 'pedido').map((v) => v.tipo);
  gravar([{ classe: 'antiga', tipo: primeiro }]);
  assert.equal(await abrir().registrar('pedido'), segundo);
  assert.match(avisos[0], new RegExp(`${primeiro} já pertence a antiga`));
});

test('reservado: só por escolha, serve a várias classes, e o ID ainda depende da chave', async () => {
  const r = await criar(''); // escolher não sorteia, então não usa a chave
  assert.equal(await r.registrar('sistema', 'Z9'), 'Z9');
  assert.match(readFileSync(arquivo, 'utf8'), /"reservado": true/);
  for (const [classe, tipo] of [['sistema', 'Z8'], ['outra', 'A1'], ['outra', 'Z5']]) await assert.rejects(r.registrar(classe, tipo), RangeError);
  await r.registrar('auditoria', 'Z9');
  assert.match(avisos[0], /Z9 também é o tipo de sistema.*tabela única/);
  await assert.rejects(r.gerar('sistema'));
  const id = await abrir().gerar('sistema');
  assert.deepEqual(abrir().classes(id), ['sistema', 'auditoria']);
  assert.equal(abrir().validar(id, 'auditoria').aviso, null);
});

test('registros simultâneos, em processos diferentes, não se perdem', async () => {
  await criar();
  const codigo = `import { Registro } from ${JSON.stringify(new URL('./registro.mjs', import.meta.url).href)};
    const [arquivo, chave, n] = process.argv.slice(1);
    const r = new Registro(arquivo, chave, () => {});
    process.stdin.once('data', async () => { for (let i = 0; i < 10; i++) await r.registrar('p' + n + '_' + i); process.exit(0); });
    console.log('pronto');`;
  const processos = [0, 1, 2, 3].map((n) => spawn(process.execPath, ['--input-type=module', '-e', codigo, arquivo, CHAVE, String(n)], { stdio: ['pipe', 'pipe', 'inherit'] }));
  const saidas = processos.map((p) => new Promise((ok) => { p.once('exit', ok); }));
  await Promise.all(processos.map((p) => new Promise((ok) => { p.stdout.once('data', ok); }))); // todos abriram o arquivo vazio
  for (const p of processos) p.stdin.write('\n');
  assert.deepEqual(await Promise.all(saidas), [0, 0, 0, 0]);
  const { tipos } = abrir();
  assert.deepEqual([tipos.size, new Set(tipos.values()).size], [40, 40]);
  assert.deepEqual(readdirSync(pasta), ['tipos.json']);
});

test('trava abandonada é apontada', async (t) => {
  const r = await criar();
  writeFileSync(`${arquivo}.trava`, '');
  const espera = Registro.ESPERA_TRAVA;
  t.after(() => { Registro.ESPERA_TRAVA = espera; });
  Registro.ESPERA_TRAVA = 0;
  await assert.rejects(r.registrar('pedido'), /apague .*trava/);
  assert.equal(abrir().tipos.size, 0);
});

test('gerar, validar e emitir por classe', async () => {
  const r = await criar();
  await r.registrar('pedido');
  await r.registrar('cliente');
  const id = await r.gerar('pedido');
  assert.deepEqual([r.validar(id).aviso, r.validar(id, 'pedido').aviso], [null, null]);
  assert.deepEqual(r.classes(id), ['pedido']);
  assert.deepEqual([r.validar(id, 'cliente').valido, r.validar(id, 'cliente').aviso], [true, TIPO_DIFERENTE]);
  await assert.rejects(r.gerar('nao_registrada'), RangeError);
  let vezes = 0;
  const emitido = await r.emitir('pedido', () => ++vezes === 2);
  assert.deepEqual([vezes, validar(emitido, r.tipo('pedido')).aviso], [2, null]);
});

test('registro ausente: para, orienta e não cria outro sozinho', async () => {
  assert.throws(() => abrir(), (e) => e instanceof RegistroAusente && /git.*refazer.*novo/.test(e.message));
  const r = await criar();
  await r.registrar('pedido');
  unlinkSync(arquivo); // sumiu com o sistema aberto
  await assert.rejects(r.registrar('cliente'), RegistroAusente);
  assert.deepEqual(readdirSync(pasta), []);
  await criar();
  await assert.rejects(criar(), /já existe/);
});

test('refazer pelos códigos gravados, sem a chave', async () => {
  const original = await criar();
  for (let i = 0; i < 20; i++) await original.registrar(`classe_${i}`);
  await original.registrar('sistema', 'Z9');
  await original.registrar('auditoria', 'Z9');
  const gravados = [];
  for (const c of original.tipos.keys()) gravados.push([c, await original.gerar(c)], [c, formatar(await original.gerar(c))]);
  const texto = readFileSync(arquivo, 'utf8');
  unlinkSync(arquivo);
  await Registro.refazer(arquivo, gravados);
  assert.equal(readFileSync(arquivo, 'utf8'), texto);
  await assert.rejects(Registro.refazer(arquivo, gravados), /já existe/);
});

test('refazer só grava depois das decisões', async () => {
  const gravados = [['pedido', 'Q9'], ['pedido', 'B3'], ['cliente', 'B3'], ['produto', 'E5']];
  await assert.rejects(Registro.refazer(arquivo, gravados), /pedido tem os tipos Q9, B3.*B3 está em pedido, cliente/);
  for (const atuais of [{ pedido: 'A1' }, { nao_existe: 'Q9', pedido: 'Q9' }]) {
    await assert.rejects(Registro.refazer(arquivo, gravados, { atuais, compartilhar: true }), /não é um tipo de/);
  }
  for (const ruim of ['Q9N5-S3F4-V6F3-Z3K6', 'K12WF22MT5RQ7L', '']) {
    await assert.rejects(Registro.refazer(arquivo, [['pedido', ruim]]), /Código inválido em pedido/);
  }
  assert.deepEqual(readdirSync(pasta), []);
  const r = await Registro.refazer(arquivo, gravados, { atuais: { pedido: 'Q9' }, compartilhar: true, chave: CHAVE, avisar });
  assert.deepEqual([...r.tipos], [['pedido', 'Q9'], ['cliente', 'B3'], ['produto', 'E5']]);
  assert.deepEqual(r.anteriores('pedido'), ['B3']);
  assert.deepEqual([...r.tipos.keys()].map((c) => r.usaTabelaUnica(c)), [true, true, false]);
  assert.equal(r.validar(montar(`B3${'A1'.repeat(6)}`), 'pedido').aviso, null); // tipo antigo segue reconhecido
  for (let i = 0; i < 227; i++) await r.registrar(`classe_${i}`); // Q9, B3 e E5 nunca voltam ao sorteio
  assert.deepEqual(['Q9', 'B3', 'E5'].map((t) => [...r.tipos.values()].filter((x) => x === t).length), [1, 1, 1]);
});

test('hífen geral e por classe, sem mudar o que se grava', async () => {
  const r = await criar();
  await r.registrar('pedido');
  await r.registrar('cliente');
  await r.definirHifen(false);
  await r.definirHifen(true, 'pedido');
  await r.registrar('produto'); // registrar não apaga a configuração
  assert.deepEqual(['pedido', 'cliente', 'produto', null].map((c) => abrir().mostraHifen(c)), [true, false, false, false]);
  const id = await r.gerar('pedido');
  assert.match(id, REGEX_CANONICA);
  assert.equal(r.exibir(id), formatar(id));
  await r.definirHifen(null, 'pedido');
  assert.equal(r.exibir(id), id);
  await assert.rejects(r.definirHifen(true, 'nao_registrada'), RangeError);
  await assert.rejects(r.definirHifen(null), RangeError);
  for (const v of VETORES.exibicao) {
    writeFileSync(arquivo, JSON.stringify(v.registro));
    assert.equal(abrir().exibir(v.entrada, v.classe), v.exibido);
  }
});

test('recusa abrir arquivo com conflito', () => {
  writeFileSync(arquivo, JSON.stringify(VETORES.registros.find((v) => v.erros[0] === 'TIPO_DUPLICADO').registro));
  assert.throws(() => abrir(), RegistroInvalido);
});

test('linha de comando', async (t) => {
  t.mock.method(console, 'warn', () => {});
  const env = join(pasta, '.env');
  const csv = join(pasta, 'codigos.csv');
  writeFileSync(env, `OUTRA=1\nLNLN_CHAVE="${CHAVE}"\n`);
  const rodar = async (...args) => {
    const saida = [];
    return [await main(args, (x) => saida.push(x), (x) => saida.push(x)), saida.join('\n')];
  };
  assert.match((await rodar('registrar', arquivo, 'pedido', '--env', env))[1], /Registro não encontrado/);
  assert.equal((await rodar('novo', arquivo))[0], 0);
  assert.equal((await rodar('novo', arquivo))[0], 1);
  assert.equal((await rodar('registrar', arquivo, 'pedido', 'cliente', '--env', env))[0], 0);
  assert.match((await rodar('conferir', arquivo))[1], /2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma/);
  assert.equal((await rodar('registrar', arquivo, 'um', 'dois', '--reservado', 'Z7'))[0], 1);
  assert.match((await rodar('registrar', arquivo, 'sistema', '--reservado', 'Z7'))[1], /Z7 sistema \(reservado; tabela única\)/);
  assert.match((await rodar('hifen', arquivo, 'nao'))[1], /cliente sem hífen/);
  assert.match((await rodar('hifen', arquivo, 'sim', 'pedido'))[1], /pedido com hífen\n.. cliente sem hífen/);
  assert.equal((await rodar('hifen', arquivo, 'sim', 'nao_existe'))[0], 1);
  assert.match((await rodar('chave'))[1], /^LNLN_CHAVE=[0-9a-f]{64}$/);
  for (const errado of [[], ['nada'], ['novo'], ['hifen', arquivo, 'talvez'], ['listar', arquivo, '--env', env]]) assert.equal((await rodar(...errado))[0], 2);
  writeFileSync(arquivo, readFileSync(arquivo, 'utf8').replace('cliente', 'pedido'));
  assert.equal((await rodar('conferir', arquivo))[0], 1);
  unlinkSync(arquivo);
  writeFileSync(csv, 'pedido,Q9\npedido, B3\ncliente,B3\n');
  assert.equal((await rodar('refazer', arquivo, csv))[0], 1);
  assert.match((await rodar('refazer', arquivo, csv, '--atual', 'pedido=Q9', '--compartilhar'))[1], /Q9 pedido \(tabela única; antes: B3\)/);
  unlinkSync(arquivo);
  for (const ruim of ['', 'pedido\n', 'classe,codigo\n']) {
    writeFileSync(csv, ruim);
    assert.equal((await rodar('refazer', arquivo, csv))[0], 1);
  }
  assert.equal(readdirSync(pasta).includes('tipos.json'), false);
});

test('chamado como programa, devolve o código de saída', async () => {
  const p = spawn(process.execPath, [fileURLToPath(new URL('./registro.mjs', import.meta.url)), 'conferir', arquivo], { stdio: 'ignore' });
  assert.equal(await new Promise((ok) => { p.once('exit', ok); }), 1);
});

test('os tipos TypeScript declaram exatamente o módulo e os membros de Registro', async () => {
  const tipos = readFileSync(new URL('./registro.d.mts', import.meta.url), 'utf8');
  const declarados = [...tipos.matchAll(/^export (?:class|function|const) (\w+)/gm)].map((m) => m[1]);
  assert.deepEqual(declarados.sort(), Object.keys(await import('./registro.mjs')).sort());
  const [corpo] = tipos.slice(tipos.indexOf('export class Registro {')).split('\n}');
  const membros = new Set([...corpo.matchAll(/^  (static )?(?:get )?(\w+)[(:]/gm)].map((m) => `${m[1] ?? ''}${m[2]}`));
  const estaticos = Object.getOwnPropertyNames(Registro).filter((k) => !['length', 'name', 'prototype'].includes(k));
  assert.deepEqual([...membros].sort(), [...Object.getOwnPropertyNames(Registro.prototype), ...estaticos.map((k) => `static ${k}`)].sort());
});
