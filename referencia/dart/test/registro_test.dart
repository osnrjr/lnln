// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Testes do registro de tipos e da linha de comando.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:lnln/lnln.dart';
import 'package:lnln/registro.dart';
import 'package:test/test.dart';

import '../bin/registro.dart' as comando;
import 'comum.dart';

void main() {
  late Directory pasta;
  late String caminho;
  final avisos = <String>[];

  setUp(() {
    pasta = Directory.systemTemp.createTempSync('lnln-');
    caminho = '${pasta.path}/tipos.json';
    avisos.clear();
  });
  tearDown(() => pasta.deleteSync(recursive: true));

  Registro criar({String? com}) => Registro.criar(caminho, chave: com ?? chave, avisar: avisos.add);
  Registro abrir({String? com}) => Registro(caminho, chave: com ?? chave, avisar: avisos.add);
  String conteudo() => File(caminho).readAsStringSync();
  void escrever(String texto, [String? onde]) => File(onde ?? caminho).writeAsStringSync(texto);
  List<String> nomes() => [for (final e in pasta.listSync()) e.uri.pathSegments.last];

  test('conferir cada conflito', () {
    for (final v in casos('registros')) {
      expect([for (final p in conferirRegistro(v['registro'])) p.erro], v['erros']);
    }
    expect(conferirRegistro(null).single.erro, 'ESTRUTURA_INVALIDA');
  });

  test('registrar é estável e não repete', () {
    final r = criar();
    final tipos = [for (var i = 0; i < 230; i++) r.registrar('classe_$i')];
    expect([...tipos]..sort(), tiposSorteaveis());
    expect(() => r.registrar('mais_uma'), recusa(['cheio', 'escolha um reservado']));
    final reaberto = abrir(com: novaChave()); // outra chave não muda o que já existe
    expect(reaberto.tipos.values, tipos);
    expect(reaberto.registrar('classe_7'), tipos[7]);
    expect([
      for (final c in ['extra_1', 'extra_2']) r.registrar(c, reservado: 'Z6')
    ], [
      'Z6',
      'Z6'
    ]);
  });

  test('trocar ou perder a chave', () {
    final antes = criar();
    for (var i = 0; i < 40; i++) {
      antes.registrar('classe_$i');
    }
    final ids = {for (final classe in antes.tipos.keys) classe: antes.gerar(classe)};
    final depois = abrir(com: novaChave());
    for (var i = 0; i < 40; i++) {
      depois.registrar('nova_$i');
    }
    expect(depois.tipos.values.toSet(), hasLength(80));
    for (final MapEntry(key: classe, value: id) in ids.entries) {
      expect([depois.tipo(classe), depois.validar(id, classe).aviso], [antes.tipo(classe), null]);
    }
    expect(abrir(com: '').registrar('classe_0'), antes.tipo('classe_0'));
    expect(() => abrir(com: '').registrar('outra'), recusa<ChaveInvalida>());
  });

  test('tipo com dono: avisa e sorteia o próximo', () {
    final tipos = [
      for (final v in casos('derivacao_tipo'))
        if (v['classe'] == 'pedido') v.texto('tipo')
    ];
    escrever('{"versao": "1.0.2", "tipos": [{"classe": "antiga", "tipo": "${tipos[0]}"}]}');
    expect(abrir().registrar('pedido'), tipos[1]);
    expect(avisos.first, contains('${tipos[0]} já pertence a antiga'));
  });

  test('reservado só por escolha', () {
    final semChave = criar(com: ''); // escolher não sorteia, então não usa a chave
    expect(semChave.registrar('sistema', reservado: 'Z9'), 'Z9');
    expect(conteudo(), contains('"reservado": true'));
    for (final (classe, tipo) in [('sistema', 'Z8'), ('outra', 'A1'), ('outra', 'Z5'), ('outra', '')]) {
      expect(() => semChave.registrar(classe, reservado: tipo), recusa());
    }
    semChave.registrar('auditoria', reservado: 'Z9');
    expect(avisos.first, contains('Z9 também é o tipo de sistema. A tabela única'));
    expect(() => semChave.gerar('sistema'), recusa<ChaveInvalida>());
    final id = abrir().gerar('sistema');
    expect(abrir().classes(id), ['sistema', 'auditoria']);
    expect(abrir().validar(id, 'auditoria').aviso, isNull);
  });

  test('nome malicioso não altera o arquivo', () {
    final r = criar();
    final antes = conteudo();
    for (final classe in ['a", "tipo": "Z8', 'a\nb', 'a\n', 'Pedido', '', 'a..b', 'a\ud800']) {
      expect(() => r.registrar(classe, reservado: 'Z9'), recusa<RegistroInvalido>());
      expect(() => r.registrar(classe), recusa());
    }
    expect([
      conteudo(),
      nomes()
    ], [
      antes,
      ['tipos.json']
    ]);
  });

  test('registros simultâneos, em processos e em isolates, não se perdem', () async {
    criar();
    final filhos = [
      for (var n = 0; n < 3; n++)
        Process.run(
          Platform.resolvedExecutable,
          ['run', 'bin/registro.dart', 'registrar', caminho, for (var i = 0; i < 10; i++) 'p${n}_$i'],
          environment: {variavelChave: chave},
        ),
    ];
    final (onde, segredo) = (caminho, chave); // o isolate só recebe textos
    await Future.wait([for (var n = 0; n < 4; n++) Isolate.run(() => _registrarCinco(onde, segredo, n))]);
    for (final filho in await Future.wait(filhos)) {
      expect(filho.exitCode, 0, reason: '${filho.stderr}');
    }
    final tipos = abrir().tipos.values;
    expect([tipos.length, tipos.toSet().length], [50, 50]);
    expect(nomes(), ['tipos.json']);
  });

  test('trava abandonada é apontada', () {
    final r = criar();
    escrever('', '$caminho.trava');
    final espera = Registro.esperaTrava;
    Registro.esperaTrava = Duration.zero;
    addTearDown(() => Registro.esperaTrava = espera);
    expect(() => r.registrar('pedido'), recusa<RegistroOcupado>(['apague', 'tipos.json.trava']));
    expect(abrir().tipos, isEmpty);
  });

  test('gerar, validar e emitir por classe', () async {
    final r = criar()
      ..registrar('pedido')
      ..registrar('cliente')
      ..registrar('sistema', reservado: 'Z9');
    final id = r.gerar('pedido');
    expect([r.validar(id).aviso, r.validar(id, 'pedido').aviso], [null, null]);
    expect(r.validar(id, 'cliente'), Resultado(canonico: id, aviso: tipoDiferente));
    expect(r.classes(id), ['pedido']);
    expect(() => r.gerar('nao_registrada'), recusa<ClasseNaoRegistrada>());
    final recebidos = <String>[];
    final emitido = await r.emitir('sistema', (codigo, unica) async {
      expect(unica, isTrue);
      recebidos.add(codigo);
      return recebidos.length == 3;
    });
    expect([recebidos.toSet().length, recebidos.last], [3, emitido]);
    await expectLater(r.emitir('pedido', (_, unica) => unica), recusa<ColisoesSeguidas>());
    var vezes = 0;
    await expectLater(
        r.emitir('pedido', (_, __) {
          vezes++;
          throw const SocketException('banco');
        }),
        throwsA(isA<SocketException>()));
    expect(vezes, 1); // outro erro do banco não é colisão
  });

  test('registro ausente: para, orienta e não cria outro sozinho', () {
    expect(abrir, recusa<RegistroAusente>(['git', 'refazer', 'novo']));
    final r = criar()..registrar('pedido');
    File(caminho).deleteSync(); // sumiu com o sistema aberto
    expect(() => r.registrar('cliente'), recusa<RegistroAusente>());
    expect(nomes(), isEmpty);
    criar();
    expect(criar, recusa<RegistroExistente>());
    expect(() => Registro.criar('${pasta.path}/nao/tipos.json'), throwsA(isA<FileSystemException>()));
  });

  test('refazer pelos códigos gravados, sem a chave', () {
    final original = criar();
    for (var i = 0; i < 20; i++) {
      original.registrar('classe_$i');
    }
    for (final classe in ['sistema', 'auditoria']) {
      original.registrar(classe, reservado: 'Z9');
    }
    final gravados = [
      for (final classe in original.tipos.keys) ...[
        (classe: classe, codigo: original.gerar(classe)),
        (classe: classe, codigo: formatar(original.gerar(classe))),
      ],
    ];
    final antes = conteudo();
    File(caminho).deleteSync();
    Registro.refazer(caminho, gravados, chave: '');
    expect(conteudo(), antes);
    expect(() => Registro.refazer(caminho, gravados), recusa<RegistroExistente>());
  });

  test('refazer só grava depois das decisões', () {
    final gravados = [
      for (final (classe, codigo) in [('pedido', 'Q9'), ('pedido', 'B3'), ('cliente', 'B3'), ('produto', 'E5')])
        (classe: classe, codigo: codigo),
    ];
    expect(() => Registro.refazer(caminho, gravados),
        recusa<FaltaDecidir>(['pedido tem os tipos Q9, B3', 'B3 está em pedido, cliente: confirme']));
    for (final atuais in [
      {'pedido': 'A1'},
      {'nao_existe': 'Q9', 'pedido': 'Q9'},
    ]) {
      expect(() => Registro.refazer(caminho, gravados, atuais: atuais, compartilhar: true), recusa<FaltaDecidir>(['não é um tipo de']));
    }
    for (final ruim in ['Q9N5-S3F4-V6F3-Z3K6', 'K12WF22MT5RQ7L', '']) {
      expect(() => Registro.refazer(caminho, [(classe: 'pedido', codigo: ruim)]), recusa(['Código inválido em pedido']));
    }
    expect(nomes(), isEmpty);
    final r = Registro.refazer(caminho, gravados, atuais: {'pedido': 'Q9'}, compartilhar: true, chave: chave, avisar: avisos.add);
    expect(r.tipos, {'pedido': 'Q9', 'cliente': 'B3', 'produto': 'E5'});
    expect(r.anteriores('pedido'), ['B3']);
    expect(['pedido', 'cliente', 'produto'].map(r.usaTabelaUnica), [true, true, false]);
    expect(r.validar(montar('B3A1A1A1A1A1A1'), 'pedido').aviso, isNull); // tipo antigo segue reconhecido
    for (var i = 0; i < 227; i++) {
      r.registrar('classe_$i');
    }
    expect(r.tipos.values.toSet(), hasLength(230)); // Q9, B3 e E5 nunca voltam ao sorteio
  });

  test('hífen geral e por classe, sem mudar o que se grava', () {
    final r = criar()
      ..registrar('pedido')
      ..registrar('cliente')
      ..definirHifen(false)
      ..definirHifenDaClasse('pedido', true)
      ..registrar('produto'); // registrar não apaga a configuração
    expect(['pedido', 'cliente', 'produto', null].map(abrir().mostraHifen), [true, false, false, false]);
    final id = r.gerar('pedido');
    expect([normalizar(id), r.exibir(id)], [id, formatar(id)]);
    r.definirHifenDaClasse('pedido', null);
    expect(r.exibir(id), id);
    expect(() => r.definirHifenDaClasse('nao_registrada', true), recusa<ClasseNaoRegistrada>());
    for (final v in casos('exibicao')) {
      escrever(jsonEncode(v['registro']));
      expect(abrir().exibir(v.texto('entrada'), v['classe'] as String?), v['exibido']);
    }
  });

  test('recusa arquivo com conflito ou que não é JSON', () {
    escrever(jsonEncode(casos('registros').firstWhere((v) => v.textos('erros').contains('TIPO_DUPLICADO'))['registro']));
    expect(abrir, recusa<RegistroInvalido>(['TIPO_DUPLICADO']));
    for (final ruim in ['', '{', '{"versao": "1.0.2", "tipos": []}x']) {
      escrever(ruim);
      expect(abrir, recusa(['JSON']));
    }
  });

  test('linha de comando', () {
    // Roda o comando, compara o código de saída e procura o texto.
    void rodar(int codigo, String trecho, List<String> args) {
      final saida = <String>[];
      expect(comando.rodar(args, saida.add, saida.add), codigo, reason: '$args: $saida');
      expect(saida.join('\n'), contains(trecho));
    }

    final (env, csv) = ('${pasta.path}/.env', '${pasta.path}/codigos.csv');
    escrever('OUTRA=1\r\nLNLN_CHAVE="$chave"\r\n', env);
    rodar(1, 'Registro não encontrado', ['registrar', caminho, 'pedido', '--env', env]);
    rodar(0, 'Registro novo', ['novo', caminho]);
    rodar(1, 'já existe', ['novo', caminho]);
    escrever('OUTRA=1\n', csv);
    rodar(1, 'Defina LNLN_CHAVE', ['registrar', caminho, 'pedido', '--env', csv]);
    rodar(0, 'pedido com hífen\n', ['registrar', caminho, 'pedido', 'cliente', '--env', env]);
    rodar(0, '2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma', ['conferir', caminho]);
    rodar(1, 'uma classe por vez', ['registrar', caminho, 'um', 'dois', '--reservado', 'Z7']);
    rodar(0, 'Z7 sistema (reservado; tabela única)', ['registrar', caminho, 'sistema', '--reservado=Z7']);
    rodar(0, 'cliente sem hífen', ['hifen', caminho, 'nao']);
    rodar(0, 'pedido com hífen\n', ['hifen', caminho, 'sim', 'pedido']);
    rodar(0, 'cliente sem hífen', ['listar', caminho]);
    rodar(1, 'não registrada', ['hifen', caminho, 'sim', 'nao_existe']);
    rodar(1, 'com ou sem', ['hifen', caminho, 'geral']);
    rodar(0, 'LNLN_CHAVE=', ['chave']);
    for (final errado in [
      <String>[],
      ['nada'],
      ['novo'],
      ['hifen', caminho, 'talvez'],
      ['listar', caminho, '--env', env],
      ['registrar', caminho, 'x', '--env'],
    ]) {
      rodar(2, 'Erro', errado);
    }
    escrever(conteudo().replaceAll('cliente', 'pedido'));
    rodar(1, 'CLASSE_DUPLICADA', ['conferir', caminho]);
    File(caminho).deleteSync();
    escrever('pedido,Q9\r\npedido, B3\n"cliente",B3\n', csv);
    rodar(1, 'Falta decidir', ['refazer', caminho, csv]);
    rodar(2, 'classe=tipo', ['refazer', caminho, csv, '--atual', 'pedido']);
    rodar(0, 'Q9 pedido (tabela única; antes: B3)', ['refazer', caminho, csv, '--atual', 'pedido=Q9', '--compartilhar']);
    File(caminho).deleteSync();
    for (final ruim in ['', 'pedido\n', 'classe,codigo\n']) {
      escrever(ruim, csv);
      rodar(1, 'Erro', ['refazer', caminho, csv]);
    }
    expect(File(caminho).existsSync(), isFalse);
  });
}

void _registrarCinco(String caminho, String chave, int n) {
  final r = Registro(caminho, chave: chave, avisar: (_) {});
  for (var i = 0; i < 5; i++) {
    r.registrar('t${n}_$i');
  }
}
