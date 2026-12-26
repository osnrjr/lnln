// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// As operações do motor para a comparação. Não usa arquivos: também roda compilado para a web.
library;

import 'package:lnln/lnln.dart' as lnln;

Map<String, Object?> responderTudo(Map<String, Object?> entrada) => {
      for (final MapEntry(key: operacao, value: casos) in entrada.entries)
        operacao: [for (final args in (casos! as List<Object?>).cast<List<Object?>>()) _responder(operacao, args)],
    };

Object? _responder(String operacao, List<Object?> args) {
  try {
    return _operacoes[operacao]!(args);
  } on lnln.ErroLnln {
    return 'ERRO';
  }
}

List<Object?> _campos(lnln.Resultado r) => [r.valido, r.erro, r.canonico, r.aviso];
String? _texto(Object? valor) => valor as String?;
List<String> _textos(Object? valor) => valor is String ? [valor] : (valor! as List<Object?>).cast();

final _operacoes = <String, Object? Function(List<Object?>)>{
  'normalizar': (a) => lnln.normalizar(_texto(a[0])),
  'formatar': (a) => lnln.formatar(_texto(a[0]), hifen: a.length < 2 || a[1]! as bool),
  'validar': (a) => _campos(lnln.validar(_texto(a[0]))),
  'validar_com_tipo': (a) => _campos(lnln.validar(_texto(a[0]), tiposEsperados: _textos(a[1]))),
  'extrair_tipo': (a) => lnln.extrairTipo(_texto(a[0])),
  'extrair_dados': (a) => lnln.extrairDados(_texto(a[0])),
  'para_inteiro': (a) => '${lnln.paraInteiro(_texto(a[0]))}',
  'de_inteiro': (a) => lnln.deInteiro(BigInt.parse(_texto(a[0])!)),
  'candidatos_correcao': (a) => lnln.candidatosCorrecao(_texto(a[0])),
  'gerar': (a) {
    final hex = _texto(a[2])!;
    return lnln.gerar(_texto(a[0]) ?? '', _texto(a[1]), sorteio: [
      for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  },
  'sortear_tipo': (a) {
    final avisos = <String>[];
    return [lnln.sortearTipo(_texto(a[0]) ?? '', _textos(a[1]), _texto(a[2]), aoColidir: avisos.add), avisos];
  },
  'tipos_sorteaveis': (_) => lnln.tiposSorteaveis(),
};
