// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
///
/// O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta. `usuario` vem sempre da sessão, no
/// servidor, e nunca do que a pessoa enviou. Num aplicativo, esta parte também fica no servidor: o que está no aparelho pode ser
/// alterado por quem o usa.
library;

import 'dart:math';

import 'package:lnln/lnln.dart' as lnln;
import 'package:sqlite3/sqlite3.dart';

const tipoPedido = 'Q9'; // num projeto, vem do tipos.json
const maximo = 10; // falhas por minuto e por usuário; ajuste ao uso real
const _janela = 60;
const _repetido = 2067; // SQLITE_CONSTRAINT_UNIQUE

/// Num sistema web: resposta 429.
class MuitasTentativas implements Exception {}

Database abrirBanco(String esquema) => sqlite3.openInMemory()..execute(esquema);

final _acaso = Random.secure();

/// UUID v4: 122 bits do gerador seguro.
String _novoUuid() {
  final b = [for (var i = 0; i < 16; i++) _acaso.nextInt(256)];
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return [
    for (final (de, ate) in [(0, 8), (8, 12), (12, 16), (16, 20), (20, 32)]) hex.substring(de, ate),
  ].join('-');
}

/// Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes.
///
/// [gerar] sorteia o código: num projeto, `() => lnln.gerar(tipoPedido, chave)`.
({String uuid, String codigo}) criarPedido(Database bd, String usuario, String descricao, String Function() gerar) {
  for (var i = 0; i < 5; i++) {
    final (uuid, codigo) = (_novoUuid(), gerar());
    try {
      bd.execute('INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)', [uuid, codigo, usuario, descricao]);
      return (uuid: uuid, codigo: codigo);
    } on SqliteException catch (erro) {
      if (erro.extendedResultCode != _repetido) rethrow; // senão, sorteia outro
    }
  }
  throw StateError('5 códigos seguidos já existiam. Verifique o gerador e o banco.');
}

/// A primeira coluna da primeira linha, ou null se não houver linha.
Object? _primeiro(Database bd, String sql, List<Object?> valores) => bd.select(sql, valores).rows.firstOrNull?.first;

// ------------------------------------------------------------ rotas: UUID e dono

String? ver(Database bd, String usuario, String uuid) =>
    _primeiro(bd, 'SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?', [uuid, usuario]) as String?;

bool alterar(Database bd, String usuario, String uuid, String descricao) {
  bd.execute('UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?', [descricao, uuid, usuario]);
  return bd.updatedRows == 1;
}

bool excluir(Database bd, String usuario, String uuid) {
  bd.execute('DELETE FROM pedido WHERE uuid = ? AND dono = ?', [uuid, usuario]);
  return bd.updatedRows == 1;
}

/// NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.
String? verERRADO(Database bd, String usuario, String uuid) =>
    _primeiro(bd, 'SELECT descricao FROM pedido WHERE uuid = ?', [uuid]) as String?;

// ------------------------------------------------------------ busca: LNLN e dono

/// UUID do pedido, para abrir a página, ou null. Código inválido, inexistente ou de outra pessoa dão a MESMA resposta; só o registro
/// interno os distingue.
String? buscar(Database bd, String usuario, String? digitado, String origem) {
  final agora = DateTime.now().millisecondsSinceEpoch / 1000;
  final falhas = _primeiro(bd, 'SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?', [usuario, agora - _janela])! as int;
  if (falhas >= maximo) throw MuitasTentativas();
  final r = lnln.validar(digitado);
  var evento = r.erro;
  if (r.valido) {
    final uuid = _primeiro(bd, 'SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?', [r.canonico, usuario]) as String?;
    if (uuid != null) return uuid;
    final existe = _primeiro(bd, 'SELECT 1 FROM pedido WHERE id_interno = ?', [r.canonico]) != null;
    evento = existe ? 'SEM_PERMISSAO' : 'INEXISTENTE';
  }
  bd.execute('INSERT INTO evento VALUES (?, ?, ?, ?, ?)', [agora, usuario, origem, 'busca de pedido', evento]); // sem o código
  return null;
}
