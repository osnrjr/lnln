// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
/**
 * O exemplo de loja.mjs em TypeScript: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite. Requer Node 24,
 * que executa este arquivo sem compilar.
 *
 * O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta. Os tipos também não:
 * o compilador aceita verERRADO sem reclamar. `usuario` vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
 */
import { DatabaseSync } from 'node:sqlite';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { emitir, validar, type Erro, type Registro } from '../javascript/lnln.mjs';

export type Evento = Erro | 'INEXISTENTE' | 'SEM_PERMISSAO';
export interface PedidoCriado {
  uuid: string;
  codigo: string;
}

const REGISTRO: Registro = { versao: '1.0.2', tipos: [{ classe: 'pedido', tipo: 'Q9' }] }; // num projeto, vem do tipos.json
export const MAXIMO = 10; // falhas por minuto e por usuário; ajuste ao uso real
const JANELA = 60;
const REPETIDO = 2067; // SQLITE_CONSTRAINT_UNIQUE

/** Num sistema web: resposta 429. */
export class MuitasTentativas extends Error {}

export function abrirBanco(caminho = ':memory:'): DatabaseSync {
  const bd = new DatabaseSync(caminho);
  bd.exec(readFileSync(new URL('./esquema.sql', import.meta.url), 'utf8'));
  return bd;
}

/** Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes. */
export async function criarPedido(bd: DatabaseSync, usuario: string, descricao: string, chave: string | undefined): Promise<PedidoCriado> {
  let uuid = '';
  const codigo = await emitir(REGISTRO, 'pedido', chave, (novo) => {
    uuid = randomUUID();
    try {
      bd.prepare('INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)').run(uuid, novo, usuario, descricao);
      return true;
    } catch (erro) {
      if (erro instanceof Error && 'errcode' in erro && erro.errcode === REPETIDO) return false;
      throw erro;
    }
  });
  return { uuid, codigo };
}

// ---------------------------------------------------------------- rotas: UUID e dono
export function ver(bd: DatabaseSync, usuario: string, uuid: string): string | null {
  const linha = bd.prepare('SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?').get(uuid, usuario);
  return linha ? String(linha.descricao) : null;
}

export function alterar(bd: DatabaseSync, usuario: string, uuid: string, descricao: string): boolean {
  return Number(bd.prepare('UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?').run(descricao, uuid, usuario).changes) === 1;
}

export function excluir(bd: DatabaseSync, usuario: string, uuid: string): boolean {
  return Number(bd.prepare('DELETE FROM pedido WHERE uuid = ? AND dono = ?').run(uuid, usuario).changes) === 1;
}

/** NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha. */
export function verERRADO(bd: DatabaseSync, _usuario: string, uuid: string): string | null {
  const linha = bd.prepare('SELECT descricao FROM pedido WHERE uuid = ?').get(uuid);
  return linha ? String(linha.descricao) : null;
}

// ---------------------------------------------------------------- busca: LNLN e dono
/**
 * UUID do pedido, para abrir a página, ou null. Código inválido, inexistente ou de outra pessoa dão a
 * MESMA resposta; só o registro interno os distingue.
 */
export function buscar(bd: DatabaseSync, usuario: string, digitado: string, origem: string): string | null {
  const agora = Date.now() / 1000;
  const contagem = bd.prepare('SELECT COUNT(*) AS falhas FROM evento WHERE usuario = ? AND quando > ?').get(usuario, agora - JANELA);
  if (Number(contagem?.falhas) >= MAXIMO) throw new MuitasTentativas();
  const r = validar(digitado);
  let evento: Evento;
  if (r.valido) {
    const pedido = bd.prepare('SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?').get(r.canonico, usuario);
    if (pedido) return String(pedido.uuid);
    evento = bd.prepare('SELECT 1 FROM pedido WHERE id_interno = ?').get(r.canonico) ? 'SEM_PERMISSAO' : 'INEXISTENTE';
  } else {
    evento = r.erro;
  }
  bd.prepare('INSERT INTO evento VALUES (?, ?, ?, ?, ?)').run(agora, usuario, origem, 'busca de pedido', evento); // sem o código
  return null;
}
