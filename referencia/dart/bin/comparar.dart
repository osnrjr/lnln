// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.
library;

import 'dart:convert';
import 'dart:io';

import 'package:lnln/registro.dart';

import 'operacoes.dart';

Future<void> main() async {
  final entrada = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map<String, Object?>;
  final registros = entrada.remove('conferir_registro') as List<Object?>? ?? [];
  final respostas = responderTudo(entrada);
  respostas['conferir_registro'] = [
    for (final args in registros.cast<List<Object?>>()) [for (final p in conferirRegistro(args.first)) p.erro],
  ];
  stdout.encoding = utf8;
  stdout.writeln(jsonEncode(respostas));
}
