// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Administra o registro de tipos do LNLN (a opção --env lê a chave de um arquivo .env).
///
///     dart run lnln:registro chave                                      cria uma chave para o .env
///     dart run lnln:registro novo tipos.json                            começa o registro de um projeto novo
///     dart run lnln:registro registrar tipos.json pedido cliente --env .env
///     dart run lnln:registro registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
///     dart run lnln:registro hifen tipos.json nao                       exibição geral: sim ou nao
///     dart run lnln:registro hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
///     dart run lnln:registro refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
///     dart run lnln:registro conferir tipos.json                        sai com erro se houver conflito
///     dart run lnln:registro listar tipos.json
///
/// Saída: 0 certo, 1 recusado, 2 comando escrito errado.
library;

import 'dart:convert';
import 'dart:io';

import 'package:lnln/lnln.dart' as lnln;
import 'package:lnln/registro.dart';

/// Comando escrito errado.
class Uso implements Exception {
  Uso(this.motivo);
  final String motivo;
}

typedef Opcoes = Map<String, List<String>>;

/// Nome → opções (true = pede valor) e quantidade de argumentos; sem máximo, aceita quantos vierem.
const acoes = <String, ({Map<String, bool> opcoes, int minimo, int? maximo})>{
  'chave': (opcoes: {}, minimo: 0, maximo: 0),
  'novo': (opcoes: {}, minimo: 1, maximo: 1),
  'registrar': (opcoes: {'env': true, 'reservado': true}, minimo: 2, maximo: null),
  'refazer': (opcoes: {'atual': true, 'compartilhar': false}, minimo: 2, maximo: 2),
  'hifen': (opcoes: {}, minimo: 2, maximo: null),
  'conferir': (opcoes: {}, minimo: 1, maximo: 1),
  'listar': (opcoes: {}, minimo: 1, maximo: 1),
};

void main(List<String> args) {
  stdout.encoding = utf8;
  stderr.encoding = utf8;
  exitCode = rodar(args, stdout.writeln, stderr.writeln);
}

int rodar(List<String> args, void Function(String) saida, void Function(String) erros) {
  try {
    executar(args, erros).forEach(saida);
    return 0;
  } on Uso catch (e) {
    erros('Erro: ${e.motivo}. Os comandos estão no começo de bin/registro.dart');
    return 2;
  } on Exception catch (e) {
    erros('Erro: $e');
    return 1;
  }
}

List<String> executar(List<String> argv, void Function(String) avisar) {
  final nome = argv.firstOrNull;
  final acao = acoes[nome] ?? (throw Uso('use registro ${acoes.keys.join('|')}'));
  final (args, opcoes) = separar(argv.skip(1), acao.opcoes);
  if (args.length < acao.minimo || args.length > (acao.maximo ?? args.length)) throw Uso('$nome: quantidade de argumentos incorreta');
  if (nome == 'chave') return ['${lnln.variavelChave}=${lnln.novaChave()}'];
  final arquivo = args.first;
  if (nome == 'novo') {
    Registro.criar(arquivo);
    return ['Registro novo: $arquivo. Versione este arquivo junto com o código.'];
  }
  if (nome == 'refazer') refazer(arquivo, args[1], opcoes);
  final env = opcoes['env']?.last;
  final r = Registro(arquivo, chave: env == null ? null : chaveDoEnv(ler(env)), avisar: avisar);
  switch (nome) {
    case 'registrar':
      registrar(r, args.sublist(1), opcoes['reservado']?.last);
    case 'hifen':
      definirHifen(r, args[1], args.sublist(2));
    case 'conferir':
      return [resumir(r)];
  }
  return [for (final classe in r.tipos.keys) descrever(r, classe)];
}

(List<String>, Opcoes) separar(Iterable<String> argv, Map<String, bool> aceitas) {
  final args = <String>[];
  final opcoes = <String, List<String>>{};
  final resto = argv.iterator;
  while (resto.moveNext()) {
    final texto = resto.current;
    if (!texto.startsWith('--')) {
      args.add(texto);
      continue;
    }
    final igual = texto.indexOf('=');
    final nome = texto.substring(2, igual < 0 ? null : igual);
    final pedeValor = aceitas[nome];
    if (pedeValor == null || (!pedeValor && igual >= 0)) throw Uso('opção desconhecida: $texto');
    var valor = igual < 0 ? '' : texto.substring(igual + 1);
    if (pedeValor && igual < 0) valor = resto.moveNext() ? resto.current : throw Uso('--$nome pede um valor');
    opcoes.putIfAbsent(nome, () => []).add(valor);
  }
  return (args, opcoes);
}

void registrar(Registro r, List<String> classes, String? reservado) {
  if (reservado != null && classes.length > 1) throw lnln.ErroLnln('com --reservado, informe uma classe por vez');
  for (final classe in classes) {
    r.registrar(classe, reservado: reservado);
  }
}

void definirHifen(Registro r, String escolha, List<String> classes) {
  final hifen = switch (escolha) { 'sim' => true, 'nao' => false, 'geral' => null, _ => throw Uso('hifen: use sim, nao ou geral') };
  if (classes.isEmpty) r.definirHifen(hifen ?? (throw lnln.ErroLnln('o padrão geral precisa ser com ou sem hífen')));
  for (final classe in classes) {
    r.definirHifenDaClasse(classe, hifen);
  }
}

String ler(String caminho) {
  if (caminho != '-') return File(caminho).readAsStringSync();
  final bytes = <int>[];
  for (var b = stdin.readByteSync(); b >= 0; b = stdin.readByteSync()) {
    bytes.add(b);
  }
  return utf8.decode(bytes);
}

/// A chave do arquivo ou, se não estiver nele, um texto vazio, que será recusado se for preciso sortear.
String chaveDoEnv(String texto) {
  final linha = RegExp('^(?:export )?[ \\t]*${lnln.variavelChave}[ \\t]*=(.*)\$', multiLine: true).firstMatch(texto);
  return (linha?[1] ?? '').trim().replaceAll(RegExp('^[\'"]+|[\'"]+\$'), '');
}

void refazer(String arquivo, String origem, Opcoes opcoes) {
  String limpar(String campo) => campo.trim().replaceAll(RegExp(r'^"|"$'), '').trim();
  final codigos = [
    for (final linha in const LineSplitter().convert(ler(origem)))
      if (linha.trim().isNotEmpty)
        switch (linha.split(',')) {
          [final classe, final codigo] => (classe: limpar(classe), codigo: limpar(codigo)),
          _ => throw lnln.ErroLnln('$origem: esperado "classe,código" em cada linha; encontrado ${jsonEncode(linha)}'),
        },
  ];
  if (codigos.isEmpty) throw lnln.ErroLnln('$origem está vazio: não há códigos para refazer o registro');
  final atuais = <String, String>{};
  for (final texto in opcoes['atual'] ?? const <String>[]) {
    final igual = texto.indexOf('=');
    if (igual < 0) throw Uso('--atual: use classe=tipo, por exemplo pedido=Q9');
    atuais[texto.substring(0, igual)] = texto.substring(igual + 1);
  }
  Registro.refazer(arquivo, codigos, atuais: atuais, compartilhar: opcoes.containsKey('compartilhar'));
}

String resumir(Registro r) {
  final emUso = {
    for (final MapEntry(key: classe, value: tipo) in r.tipos.entries) ...[tipo, ...r.anteriores(classe)],
  }..removeAll(lnln.tiposReservados);
  final unica = r.tipos.keys.where(r.usaTabelaUnica).join(', ');
  return 'Registro íntegro: ${emUso.length} de ${lnln.sorteaveis} tipos sorteáveis em uso; classes que usam a tabela única: '
      '${unica.isEmpty ? 'nenhuma' : unica}.';
}

String descrever(Registro r, String classe) {
  final (tipo, antes) = (r.tipo(classe), r.anteriores(classe));
  final notas = [
    if (lnln.tiposReservados.contains(tipo)) 'reservado',
    if (r.usaTabelaUnica(classe)) 'tabela única',
    if (antes.isNotEmpty) 'antes: ${antes.join(', ')}',
  ].join('; ');
  return '$tipo $classe${notas.isEmpty ? '' : ' ($notas)'} ${r.mostraHifen(classe) ? 'com' : 'sem'} hífen';
}
