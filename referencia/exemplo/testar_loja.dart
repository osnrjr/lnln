// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Teste com dois usuários (especificação, seção 10.6).  Rodar:  dart test testar_loja.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:lnln/lnln.dart' as lnln;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'loja.dart';

const rede = '198.51.100.7';
final vetores = jsonDecode(File('../../vetores-teste.json').readAsStringSync()) as Map<String, Object?>;

String sortear() => lnln.gerar(tipoPedido, vetores['chave_de_teste']! as String);

void main() {
  late Database bd;
  late String uuid, codigo;

  // Cada teste recebe um banco novo, com um pedido de Bruno.
  setUp(() {
    bd = abrirBanco(File('esquema.sql').readAsStringSync());
    (:uuid, :codigo) = criarPedido(bd, 'bruno', 'pedido de Bruno', sortear);
  });
  tearDown(() => bd.close());

  test('Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros', () {
    expect(buscar(bd, 'ana', codigo, rede), isNull);
    expect(ver(bd, 'ana', uuid), isNull);
    expect(alterar(bd, 'ana', uuid, 'trocado'), isFalse);
    expect(excluir(bd, 'ana', uuid), isFalse);
    expect(ver(bd, 'bruno', uuid), 'pedido de Bruno');
  });

  test('Bruno consegue tudo: a recusa a Ana veio da permissão', () {
    expect(buscar(bd, 'bruno', codigo.toLowerCase(), '203.0.113.9'), uuid);
    expect(alterar(bd, 'bruno', uuid, 'novo'), isTrue);
    expect(ver(bd, 'bruno', uuid), 'novo');
    expect(excluir(bd, 'bruno', uuid), isTrue);
  });

  test('sem o dono na consulta, nem o UUID protege', () {
    expect(uuid, matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
    expect(verERRADO(bd, 'ana', uuid), 'pedido de Bruno'); // IDOR
  });

  test('mesma resposta para quem pergunta, registros diferentes para quem observa', () {
    final errado = codigo.substring(0, 15) + (codigo[15] == '1' ? '2' : '1');
    for (final digitado in [codigo, sortear(), errado, 'abc']) {
      expect(buscar(bd, 'ana', digitado, rede), isNull);
    }
    final linhas = bd.select('SELECT * FROM evento ORDER BY rowid');
    expect([for (final l in linhas) l['evento']], ['SEM_PERMISSAO', 'INEXISTENTE', 'VERIFICADOR_INVALIDO', 'TAMANHO_INVALIDO']);
    expect(linhas.rows.join(), isNot(contains(codigo)));
  });

  test('limite por usuário: Ana é barrada, e Bruno, na mesma rede, não', () {
    for (var i = 0; i < maximo; i++) {
      buscar(bd, 'ana', sortear(), rede);
    }
    expect(() => buscar(bd, 'ana', codigo, rede), throwsA(isA<MuitasTentativas>()));
    expect(buscar(bd, 'bruno', codigo, rede), uuid);
  });

  test('código repetido pede outro sorteio; código inválido, não', () {
    final outro = sortear();
    final sorteios = [codigo, outro].iterator;
    expect(criarPedido(bd, 'ana', 'x', () => (sorteios..moveNext()).current).codigo, outro);
    var vezes = 0;
    String invalido() {
      vezes++;
      return 'A1A1A1A1A1A1A1A1';
    }

    expect(
      () => criarPedido(bd, 'ana', 'x', invalido),
      throwsA(isA<SqliteException>().having((e) => e.message, 'mensagem', contains('CHECK'))),
    );
    expect(vezes, 1);
  });
}
