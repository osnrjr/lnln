// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import 'dart:convert';
import 'dart:io';

import 'package:lnln/lnln.dart';
import 'package:test/test.dart';

typedef Caso = Map<String, Object?>;

final vetores = jsonDecode(File('../../vetores-teste.json').readAsStringSync()) as Caso;
final chave = vetores['chave_de_teste']! as String;

List<Caso> casos(String nome, [Caso? origem]) => ((origem ?? vetores)[nome]! as List<Object?>).cast<Caso>();

extension Campos on Caso {
  String texto(String campo) => this[campo]! as String;

  /// O campo pode ser um texto ou uma lista deles.
  List<String> textos(String campo) => switch (this[campo]) { final String t => [t], final v => (v! as List<Object?>).cast<String>() };
}

/// Confere que é recusado com erro da espécie T, com esses trechos na mensagem.
Matcher recusa<T extends ErroLnln>([List<String> trechos = const []]) =>
    throwsA(isA<T>().having((e) => e.mensagem, 'mensagem', allOf([for (final t in trechos) contains(t), isNotEmpty])));
