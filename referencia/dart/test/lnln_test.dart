// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Testes do motor, os mesmos de ../../python/test_lnln.py.  Rodar:  dart test
library;

import 'package:lnln/lnln.dart';
import 'package:test/test.dart';

import 'comum.dart';

void main() {
  test('constantes normativas', () {
    expect([versao, pesos, modulo, tiposReservados],
        [vetores['versao_especificacao'], vetores['pesos'], vetores['modulo'], vetores['tipos_reservados']]);
  });

  test('vetores válidos', () {
    for (final v in casos('validos')) {
      final (canonico, formatado) = (v.texto('canonico'), v.texto('formatado'));
      expect(montar(v.texto('dados_14')), canonico);
      expect(formatar(canonico), formatado);
      expect([extrairTipo(formatado), extrairDados(formatado)], [v['tipo'], v['dados_14']]);
      expect(validar(formatado), Resultado(canonico: canonico));
      expect('${paraInteiro(formatado)}', v['inteiro']);
      expect(deInteiro(BigInt.parse(v.texto('inteiro'))), canonico);
    }
    expect(() => paraInteiro('X'), recusa());
    for (final n in [BigInt.from(-1), BigInt.from(pares) * porTipo]) {
      expect(() => deInteiro(n), recusa());
    }
  });

  test('vetores inválidos', () {
    for (final v in casos('invalidos')) {
      expect(validar(v['entrada'] as String?), Resultado(erro: v.texto('erro')));
    }
    expect(validar(null).erro, tamanhoInvalido);
  });

  test('normalização e tipo esperado', () {
    for (final v in casos('normalizacao')) {
      expect(validar(v.texto('entrada')).canonico, v['canonico']);
    }
    expect(normalizar('i1-\u0131\u0130\u017f\u212a\u00df'), 'I1'); // letras de fora do ASCII nunca viram I, S nem K
    for (final v in casos('tipo_esperado')) {
      final r = validar(v.texto('entrada'), tiposEsperados: v.textos('tipo_esperado'));
      expect([r.valido, r.aviso], [true, v['aviso']]);
    }
    for (final tipo in ['', 'q9', 'Q9\n']) {
      expect(() => validar(casos('validos').first.texto('canonico'), tiposEsperados: [tipo]), recusa());
    }
  });

  test('toda troca de um caractere e toda transposição são detectadas', () {
    for (final v in casos('validos')) {
      final s = v.texto('canonico');
      for (var i = 0; i < 16; i++) {
        for (final ch in '$letras${digitos}0'.split('').where((ch) => ch != s[i])) {
          expect(validar(s.replaceRange(i, i + 1, ch)).valido, isFalse, reason: '$s: troca na posição ${i + 1}');
        }
        for (var j = i + 1; j < 16; j++) {
          final trocado = s.replaceRange(i, i + 1, s[j]).replaceRange(j, j + 1, s[i]);
          expect(validar(trocado).valido, trocado == s, reason: '$s: transposição ${i + 1}-${j + 1}');
        }
      }
    }
  });

  test('derivação da chave', () {
    for (final v in casos('derivacao_tipo')) {
      expect(sortearTipo(v.texto('classe'), v.textos('usados'), chave), v['tipo']);
    }
    final outra = vetores['derivacao_tipo_outra_chave']! as Caso;
    for (final v in casos('tipos', outra)) {
      expect(sortearTipo(v.texto('classe'), [], outra.texto('chave')), v['tipo']);
    }
    for (final v in casos('derivacao_id')) {
      final hex = v.texto('sorteio_hex');
      final sorteio = [for (var i = 0; i < 32; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
      expect(gerar(v.texto('tipo'), chave, sorteio: sorteio), v['canonico']);
    }
    final todos = tiposSorteaveis();
    expect(todos.toSet().difference(tiposReservados.toSet()), hasLength(230));
    expect(() => sortearTipo('pedido', todos, chave), recusa(['cheio']));
    expect(sortearTipo('pedido', todos.skip(1), chave), 'A1');
  });

  test('geração', () {
    final codigos = {for (var i = 0; i < 300; i++) gerar('R1', chave)};
    expect(codigos, hasLength(300));
    for (final codigo in codigos) {
      expect(validar(codigo, tiposEsperados: ['R1']), Resultado(canonico: codigo));
    }
    for (final tipo in ['R0', '1R', 'r1', 'R', 'R11', '11', '', 'R1\n']) {
      expect(() => gerar(tipo, chave), recusa());
    }
    for (final sorteio in [
      <int>[],
      [for (var i = 0; i < 16; i++) 256],
    ]) {
      expect(() => gerar('R1', chave, sorteio: sorteio), recusa());
    }
  });

  test('chave obrigatória e nunca exibida', () {
    final quase = '${chave.substring(1)}g';
    for (final ruim in [null, '', 'abc', chave.substring(1), quase, '$chave\n']) {
      expect(() => gerar('R1', ruim), throwsA(isA<ChaveInvalida>().having((e) => '$e', 'texto', isNot(contains(quase.substring(0, 8))))));
    }
    expect(novaChave(), matches(r'^[0-9a-f]{64}$'));
  });

  test('candidatos de correção', () {
    final certo = casos('validos').first.texto('canonico');
    expect(candidatosCorrecao(certo.substring(0, 15) + (certo[15] == '1' ? '2' : '1')), contains(certo));
    expect(candidatosCorrecao(certo), isEmpty);
  });
}
