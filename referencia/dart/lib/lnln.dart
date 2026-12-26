// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// LNLN 1.0.2: identificador interno legível por pessoas.
///
/// ```dart
/// import 'package:lnln/lnln.dart' as lnln;
///
/// lnln.validar('Q9N5-S3F4-V6F3-Z3K5').valido;   // true
/// lnln.gerar('Q9', chave);                      // no servidor; grave com UNIQUE
/// ```
///
/// Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../../exemplo/loja.dart).
///
/// Funciona no servidor, em aplicativos e na web. Num aplicativo ou na web, só valide e formate: a chave do projeto nunca pode
/// ir junto com o programa. Especificação: ../../../LNLN.md.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

const versao = '1.0.2';
const letras = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
const digitos = '123456789';
const pesos = [46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202];
const modulo = 233;

/// 26 letras × 9 números.
const pares = 234;

/// 234⁶: combinações dos 12 caracteres sorteados.
final porTipo = BigInt.from(pares).pow(6);

/// A1 a Z5.
const sorteaveis = 230;

/// Nunca saem do sorteio: só por escolha do programador.
const tiposReservados = ['Z6', 'Z7', 'Z8', 'Z9'];
const variavelChave = 'LNLN_CHAVE';

/// Erros de validação, na ordem em que são conferidos, e o aviso.
const tamanhoInvalido = 'TAMANHO_INVALIDO';
const formatoInvalido = 'FORMATO_INVALIDO';
const verificadorInvalido = 'VERIFICADOR_INVALIDO';
const tipoDiferente = 'TIPO_DIFERENTE';

final regexCanonica = RegExp(r'^(?:[A-Z][1-9]){8}$');
final regexTipo = RegExp(r'^[A-Z][1-9]$');
final regexClasse = RegExp(r'^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*$');
final _regexChave = RegExp(r'^[0-9a-fA-F]{64}$');
final _foraDoAlfabeto = RegExp('[^A-Za-z0-9]');

/// Todo erro do LNLN. Nenhuma mensagem mostra a chave.
class ErroLnln implements Exception {
  ErroLnln(this.mensagem);
  final String mensagem;
  @override
  String toString() => mensagem;
}

/// Chave ausente ou sem 64 dígitos hexadecimais.
class ChaveInvalida extends ErroLnln {
  ChaveInvalida() : super('Defina $variavelChave com 64 dígitos hexadecimais. Crie uma com: dart run lnln:registro chave');
}

/// Resposta de [validar]. [canonico] é vazio se o código for inválido.
class Resultado {
  const Resultado({this.erro, this.canonico = '', this.aviso});
  final String? erro;
  final String canonico;
  final String? aviso;
  bool get valido => erro == null;

  @override
  bool operator ==(Object outro) => outro is Resultado && outro.erro == erro && outro.canonico == canonico && outro.aviso == aviso;
  @override
  int get hashCode => Object.hash(erro, canonico, aviso);
  @override
  String toString() => 'Resultado(erro: $erro, canonico: $canonico, aviso: $aviso)';
}

/// Somente A–Z/0–9, em maiúsculas. Retira o resto ANTES de converter: nada de fora do ASCII pode virar letra.
String normalizar(String? valor) => (valor ?? '').replaceAll(_foraDoAlfabeto, '').toUpperCase();

/// Forma de exibição, LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave a forma sem hífens.
String formatar(String? valor, {bool hifen = true}) {
  final c = normalizar(valor);
  return hifen && c.length == 16 ? [for (var i = 0; i < 16; i += 4) c.substring(i, i + 4)].join('-') : c;
}

/// A=1 … Z=26; os números 1–9 valem o próprio número.
int valorCaractere(String c) {
  final i = c.length == 1 ? max(letras.indexOf(c), digitos.indexOf(c)) : -1;
  if (i < 0) throw ErroLnln('Caractere fora do alfabeto LNLN');
  return i + 1;
}

/// Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).
String calcularVerificador(String dados14) {
  if (dados14.length != 14) throw ErroLnln('São necessários 14 caracteres de dados; recebidos ${dados14.length}');
  var soma = 0;
  for (var i = 0; i < 14; i++) {
    soma += pesos[i] * valorCaractere(dados14[i]);
  }
  return _par(soma % modulo);
}

/// Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).
String _par(int indice) => letras[indice ~/ 9] + digitos[indice % 9];

/// Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.
String _emPares(BigInt n, int quantos) {
  final base = BigInt.from(pares);
  return [for (var i = quantos - 1; i >= 0; i--) _par((n ~/ base.pow(i) % base).toInt())].join();
}

/// Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.
String montar(String dados14) {
  final verificador = calcularVerificador(dados14);
  return dados14.substring(0, 2) + verificador + dados14.substring(2);
}

String _semVerificador(String canonico) => canonico.substring(0, 2) + canonico.substring(4);

/// Os 14 caracteres de dados (o identificador sem as posições 3 e 4).
String extrairDados(String? valor) {
  final c = normalizar(valor);
  if (c.length != 16) throw ErroLnln('O identificador canônico tem 16 caracteres');
  return _semVerificador(c);
}

/// O tipo da entidade (posições 1 e 2).
String extrairTipo(String? valor) {
  final c = normalizar(valor);
  return c.substring(0, min(2, c.length));
}

/// Confere na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.
///
/// O tipo não invalida: se o código não for de nenhum dos [tiposEsperados], continua válido e traz o aviso [tipoDiferente].
/// Quem decide é a busca na tabela da classe.
Resultado validar(String? valor, {Iterable<String>? tiposEsperados}) {
  final c = normalizar(valor);
  if (c.length != 16) return const Resultado(erro: tamanhoInvalido);
  if (!regexCanonica.hasMatch(c)) return const Resultado(erro: formatoInvalido);
  if (montar(_semVerificador(c)) != c) return const Resultado(erro: verificadorInvalido);
  tiposEsperados?.forEach(_exigirTipo);
  final confere = tiposEsperados == null || tiposEsperados.contains(c.substring(0, 2));
  return Resultado(canonico: c, aviso: confere ? null : tipoDiferente);
}

void _exigirTipo(String tipo) {
  if (!regexTipo.hasMatch(tipo)) throw ErroLnln('Tipo inválido: use uma letra A–Z e um número 1–9 (ex.: R1)');
}

// ------------------------------------------------------------ chave e geração

final _acaso = Random.secure(); // recusa, em vez de enfraquecer, se o sistema não tiver um gerador seguro

List<int> _sortearBytes(int quantos) => [for (var i = 0; i < quantos; i++) _acaso.nextInt(256)];

String _emHex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

/// Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.
String novaChave() => _emHex(_sortearBytes(32));

/// HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo [divisor].
///
/// Usa BigInt porque, na web, um int só é exato até 2⁵³.
BigInt _derivar(String? chave, String uso, String contexto, String complemento, BigInt divisor) {
  if (chave == null || !_regexChave.hasMatch(chave)) throw ChaveInvalida();
  final bytes = [for (var i = 0; i < 64; i += 2) int.parse(chave.substring(i, i + 2), radix: 16)];
  final resumo = Hmac(sha256, bytes).convert(utf8.encode('LNLN-$versao|$uso|$contexto|$complemento'));
  return BigInt.parse(_emHex(resumo.bytes), radix: 16) % divisor;
}

/// Cria um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema.
///
/// [sorteio] serve só para testes: com ele, o resultado é sempre o mesmo. A unicidade NÃO é garantida aqui: use UNIQUE no banco
/// e tente de novo em caso de colisão (`Registro.emitir`).
String gerar(String tipo, String? chave, {List<int>? sorteio}) {
  _exigirTipo(tipo);
  sorteio ??= _sortearBytes(16);
  if (sorteio.length != 16 || sorteio.any((b) => b < 0 || b > 255)) throw ErroLnln('O sorteio tem 16 bytes');
  return montar(tipo + _emPares(_derivar(chave, 'id', tipo, _emHex(sorteio), porTipo), 6));
}

/// Tipo de uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra classe, chama
/// [aoColidir] com ele e repete com a tentativa seguinte. Nunca devolve um reservado.
String sortearTipo(String classe, Iterable<String> usados, String? chave, {void Function(String tipo)? aoColidir}) {
  if (!regexClasse.hasMatch(classe)) {
    throw ErroLnln('Nome de classe inválido: ${jsonEncode(classe)}. Use minúsculas sem acento (ex.: pedido, vendas.pedido)');
  }
  final ocupados = usados.toSet();
  if (ocupados.containsAll(tiposSorteaveis())) {
    throw ErroLnln('Registro cheio: os $sorteaveis tipos sorteáveis já têm dono. Para continuar, escolha um reservado (Z6 a Z9), '
        'que aceita várias classes');
  }
  for (var tentativa = 0;; tentativa++) {
    final tipo = _par(_derivar(chave, 'tipo', classe, '$tentativa', BigInt.from(sorteaveis)).toInt());
    if (!ocupados.contains(tipo)) return tipo;
    aoColidir?.call(tipo);
  }
}

/// Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.
List<String> tiposSorteaveis() => [for (var i = 0; i < sorteaveis; i++) _par(i)];

// ------------------------------------------------------------ forma compacta e correção

/// Forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits.
///
/// Fora da web, `.toInt()` é exato e serve a uma coluna BIGINT.
BigInt paraInteiro(String? valor) {
  final r = validar(valor);
  if (!r.valido) throw ErroLnln('Identificador inválido: ${r.erro}');
  final dados = _semVerificador(r.canonico);
  var n = BigInt.zero;
  for (var i = 0; i < 14; i += 2) {
    n = n * BigInt.from(pares) + BigInt.from(letras.indexOf(dados[i]) * 9 + digitos.indexOf(dados[i + 1]));
  }
  return n;
}

/// Identificador canônico a partir da forma compacta.
String deInteiro(BigInt n) {
  if (n.isNegative || n >= BigInt.from(pares) * porTipo) throw ErroLnln('Inteiro fora do intervalo do LNLN');
  return montar(_emPares(n, 7));
}

/// Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e nunca corrija
/// automaticamente.
List<String> candidatosCorrecao(String? valor) {
  final c = normalizar(valor);
  if (validar(c).erro != verificadorInvalido) return [];
  return [
    for (var i = 0; i < 16; i++)
      for (final ch in (i.isEven ? letras : digitos).split(''))
        if (validar(c.replaceRange(i, i + 1, ch)).valido) c.replaceRange(i, i + 1, ch),
  ];
}
