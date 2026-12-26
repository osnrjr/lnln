// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// Registro de tipos do LNLN, para o servidor. Usa arquivos: não serve à web. Linha de comando em ../bin/registro.dart.
/// Especificação: ../../../LNLN.md, seção 5.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lnln.dart' as lnln;
import 'lnln.dart' show ErroLnln, Resultado, tiposReservados;

typedef Problema = ({String erro, String detalhe});
typedef _Item = Map<String, Object?>;

/// O registro tem conflito; [problemas] lista todos.
class RegistroInvalido extends ErroLnln {
  RegistroInvalido(this.problemas) : super([for (final p in problemas) '${p.erro}: ${p.detalhe}'].join('; '));
  final List<Problema> problemas;
}

/// O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.
class RegistroAusente extends ErroLnln {
  RegistroAusente(String caminho)
      : super('Registro não encontrado: $caminho. Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos códigos '
            'já gravados (refazer). Se o projeto está começando agora, crie um (novo).');
}

class RegistroExistente extends ErroLnln {
  RegistroExistente(String caminho) : super('O registro já existe: $caminho. Nada foi alterado.');
}

/// Outro processo está registrando, ou a trava foi abandonada.
class RegistroOcupado extends ErroLnln {
  RegistroOcupado(String trava) : super('Outro processo está registrando tipos. Se não houver nenhum, apague $trava');
}

class ClasseNaoRegistrada extends ErroLnln {
  ClasseNaoRegistrada(String classe) : super('Classe não registrada: ${jsonEncode(classe)}');
}

/// [Registro.refazer] depende de decisões do programador.
class FaltaDecidir extends ErroLnln {
  FaltaDecidir(List<String> duvidas) : super('Falta decidir. ${duvidas.join('; ')}');
}

/// 5 códigos seguidos já existiam.
class ColisoesSeguidas extends ErroLnln {
  ColisoesSeguidas(String classe) : super('5 códigos seguidos de $classe já existiam. Verifique o gerador e o banco.');
}

// ------------------------------------------------------------ conferência

String _classe(_Item item) => item['classe']! as String;
String _tipo(_Item item) => item['tipo']! as String;
List<String> _anteriores(_Item item) => ((item['anteriores'] ?? const <Object?>[]) as List<Object?>).cast<String>();

/// O tipo atual e, depois dele, os anteriores.
List<String> _tiposDoItem(_Item item) => [_tipo(item), ..._anteriores(item)];

bool _itemBemFormado(Object? item) {
  if (item is! _Item || !item.containsKey('classe') || !item.containsKey('tipo')) return false;
  final certos = item.entries.every((campo) => switch ((campo.key, campo.value)) {
        ('classe' || 'tipo', String()) || ('hifen', bool()) || ('reservado' || 'compartilhado', true) => true,
        ('anteriores', final List<Object?> lista) => lista.isNotEmpty && lista.every((t) => t is String),
        _ => false,
      });
  if (!certos) return false;
  final tipos = _tiposDoItem(item);
  return tipos.toSet().length == tipos.length; // os anteriores não se repetem nem incluem o tipo atual
}

/// Todos os problemas do conteúdo de um registro, já lido do JSON, na ordem em que aparecem. Vazio quer dizer íntegro.
List<Problema> conferirRegistro(Object? registro) {
  if (registro is! _Item ||
      registro['versao'] != lnln.versao ||
      registro['tipos'] is! List<Object?> ||
      (registro.containsKey('hifen') && registro['hifen'] is! bool) ||
      !registro.keys.every(const {'versao', 'hifen', 'tipos'}.contains)) {
    const esperado = 'esperado {"versao": "${lnln.versao}", "tipos": [...]} e, se quiser, "hifen": true ou false';
    return [(erro: 'ESTRUTURA_INVALIDA', detalhe: esperado)];
  }
  final problemas = <Problema>[];
  void apontar(String erro, String detalhe) => problemas.add((erro: erro, detalhe: detalhe));
  final porClasse = <String, String>{};
  final donos = <String, ({String classe, bool compartilha})>{};
  for (final (i, item) in (registro['tipos']! as List<Object?>).indexed) {
    if (!_itemBemFormado(item)) {
      apontar('ESTRUTURA_INVALIDA', 'item ${i + 1}');
      continue;
    }
    item as _Item;
    final (classe, tipo, compartilha) = (_classe(item), _tipo(item), item.containsKey('compartilhado'));
    final nome = jsonEncode(classe);
    if (!lnln.regexClasse.hasMatch(classe)) apontar('CLASSE_INVALIDA', nome);
    if (porClasse.containsKey(classe)) {
      apontar('CLASSE_DUPLICADA', '$nome aparece com ${jsonEncode(porClasse[classe])} e ${jsonEncode(tipo)}');
    } else {
      porClasse[classe] = tipo;
    }
    final marcado = item.containsKey('reservado');
    if (lnln.regexTipo.hasMatch(tipo) && tiposReservados.contains(tipo) != marcado) {
      apontar('TIPO_RESERVADO',
          '$nome usa $tipo ${marcado ? 'marcado como reservado, mas ele é um tipo comum' : 'sem a marca "reservado": true'}');
    }
    for (final t in _tiposDoItem(item)) {
      if (!lnln.regexTipo.hasMatch(t)) apontar('TIPO_INVALIDO', '$nome usa ${jsonEncode(t)}');
      final dono = donos.putIfAbsent(t, () => (classe: classe, compartilha: compartilha));
      if (dono.classe != classe && !tiposReservados.contains(t) && !(compartilha && dono.compartilha)) {
        apontar('TIPO_DUPLICADO', '${jsonEncode(t)} pertence a ${jsonEncode(dono.classe)} e a $nome');
      }
    }
  }
  return problemas;
}

// ------------------------------------------------------------ arquivo

/// O conteúdo do arquivo. Nunca é alterado: cada mudança cria outro.
class _Estado {
  _Estado(this.hifen, this.itens);

  factory _Estado.ler(String caminho) {
    final Object? registro;
    try {
      registro = jsonDecode(File(caminho).readAsStringSync());
    } on PathNotFoundException {
      throw RegistroAusente(caminho);
    } on FormatException catch (erro) {
      throw ErroLnln('$caminho não é um JSON válido: ${erro.message}');
    }
    final problemas = conferirRegistro(registro);
    if (problemas.isNotEmpty) throw RegistroInvalido(problemas);
    registro as _Item;
    return _Estado((registro['hifen'] ?? true) as bool, (registro['tipos']! as List<Object?>).cast<_Item>());
  }

  final bool hifen;
  final List<_Item> itens;

  _Item? procurar(String? classe) => itens.where((i) => _classe(i) == classe).firstOrNull;
  _Item item(String classe) => procurar(classe) ?? (throw ClasseNaoRegistrada(classe));
  List<String> classes(String tipo) => [
        for (final i in itens)
          if (_tiposDoItem(i).contains(tipo)) _classe(i),
      ];

  void gravar(String caminho) {
    final problemas = conferirRegistro({'versao': lnln.versao, 'tipos': itens});
    if (problemas.isNotEmpty) throw RegistroInvalido(problemas); // nada com conflito chega ao arquivo
    final lista = itens.isEmpty ? '[]' : '[\n${itens.map((i) => '    ${_emLinha(i)}').join(',\n')}\n  ]';
    final texto = '{\n  "versao": "${lnln.versao}",\n  "hifen": $hifen,\n  "tipos": $lista\n}\n';
    File('$caminho.novo')
      ..writeAsStringSync(texto)
      ..renameSync(caminho);
  }
}

/// Numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.
String _emLinha(Object? valor) => switch (valor) {
      final _Item campos => '{${campos.entries.map((c) => '${jsonEncode(c.key)}: ${_emLinha(c.value)}').join(', ')}}',
      final List<Object?> lista => '[${lista.map(_emLinha).join(', ')}]',
      _ => jsonEncode(valor),
    };

/// Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira.
T _comTrava<T>(String caminho, T Function() acao) {
  final trava = File('$caminho.trava');
  final tempo = Stopwatch()..start();
  while (true) {
    try {
      trava.createSync(exclusive: true);
      break;
    } on PathExistsException {
      if (tempo.elapsed >= Registro.esperaTrava) throw RegistroOcupado(trava.path);
      sleep(const Duration(milliseconds: 50));
    }
  }
  try {
    return acao();
  } finally {
    trava.deleteSync();
  }
}

void _estrear(String caminho, List<_Item> itens) => _comTrava(caminho, () {
      if (FileSystemEntity.typeSync(caminho, followLinks: false) != FileSystemEntityType.notFound) throw RegistroExistente(caminho);
      _Estado(true, itens).gravar(caminho);
    });

/// Registro de tipos: decide e guarda, num arquivo JSON, qual tipo (par LN) identifica cada classe/objeto.
///
/// O tipo é sorteado a partir da chave do projeto e do nome da classe. Depois de atribuído, vale o que está no arquivo: trocar ou
/// perder a chave não muda nenhum tipo existente.
///
/// Recusa abrir ou gravar um registro com conflito.
class Registro {
  /// Abre um registro existente. Sem [chave], usa LNLN_CHAVE do ambiente. Sem [avisar], os avisos de tipo já ocupado vão para a
  /// saída de erros.
  Registro(this.caminho, {String? chave, void Function(String texto)? avisar})
      : _chave = chave ?? Platform.environment[lnln.variavelChave],
        _avisar = avisar ?? stderr.writeln,
        _estado = _Estado.ler(caminho);

  /// Começa o registro vazio de um projeto novo. Recusa se o arquivo já existir.
  factory Registro.criar(String caminho, {String? chave, void Function(String texto)? avisar}) {
    _estrear(caminho, []);
    return Registro(caminho, chave: chave, avisar: avisar);
  }

  /// Recria um registro perdido a partir dos códigos já gravados. Basta um código, ou só os 2 primeiros caracteres, de cada tipo
  /// que aparece em cada tabela. Não usa a chave.
  ///
  /// Duas situações dependem do programador; sem a decisão, [FaltaDecidir] e nada é gravado:
  /// - classe com mais de um tipo: [atuais] (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
  /// - tipo sorteável em mais de uma classe: com [compartilhar], elas passam a usar a tabela única.
  factory Registro.refazer(
    String caminho,
    Iterable<({String classe, String codigo})> codigos, {
    Map<String, String> atuais = const {},
    bool compartilhar = false,
    String? chave,
    void Function(String texto)? avisar,
  }) {
    final porClasse = <String, Set<String>>{}; // na ordem em que aparecem
    final porTipo = <String, Set<String>>{};
    for (final (:classe, :codigo) in codigos) {
      final limpo = lnln.normalizar(codigo);
      final erro = lnln.validar(limpo).erro;
      if (limpo.length != 2 && erro != null) throw ErroLnln('Código inválido em $classe: ${jsonEncode(codigo)} ($erro)');
      final tipo = limpo.substring(0, 2);
      porClasse.putIfAbsent(classe, () => {}).add(tipo);
      porTipo.putIfAbsent(tipo, () => {}).add(classe);
    }
    porTipo.removeWhere((tipo, donas) => donas.length == 1 || tiposReservados.contains(tipo)); // só os divididos
    final duvidas = [
      for (final MapEntry(key: classe, value: tipos) in porClasse.entries)
        if (tipos.length > 1 && !atuais.containsKey(classe)) '$classe tem os tipos ${tipos.join(', ')}: escolha o atual',
      for (final MapEntry(key: classe, value: tipo) in atuais.entries)
        if (!(porClasse[classe]?.contains(tipo) ?? false)) '$tipo não é um tipo de $classe',
      if (!compartilhar)
        for (final MapEntry(key: tipo, value: donas) in porTipo.entries) '$tipo está em ${donas.join(', ')}: confirme o compartilhamento',
    ];
    if (duvidas.isNotEmpty) throw FaltaDecidir(duvidas);
    _estrear(caminho, [
      for (final MapEntry(key: classe, value: tipos) in porClasse.entries)
        {
          'classe': classe,
          'tipo': atuais[classe] ?? tipos.first,
          if (tiposReservados.contains(atuais[classe] ?? tipos.first)) 'reservado': true,
          if (porTipo.values.any((donas) => donas.contains(classe))) 'compartilhado': true,
          if (tipos.length > 1) 'anteriores': [...tipos.where((t) => t != (atuais[classe] ?? tipos.first))],
        },
    ]);
    return Registro(caminho, chave: chave, avisar: avisar);
  }

  /// Quanto esperar por outro processo que esteja registrando.
  static Duration esperaTrava = const Duration(seconds: 10);

  final String caminho;
  final String? _chave;
  final void Function(String texto) _avisar;
  _Estado _estado;

  /// Relê o arquivo, com a trava, grava o que [acao] devolver e só depois troca o estado em memória.
  void _mudar(_Estado Function(_Estado atual) acao) => _comTrava(caminho, () {
        final atual = _Estado.ler(caminho); // outro processo pode ter gravado desde a abertura
        final novo = acao(atual);
        if (!identical(novo, atual)) novo.gravar(caminho);
        _estado = novo;
      });

  // ---------------------------------------------------------- tipos

  /// Classe → tipo atual, na ordem do registro.
  Map<String, String> get tipos => {for (final i in _estado.itens) _classe(i): _tipo(i)};

  /// [ClasseNaoRegistrada] se ela não estiver no registro.
  String tipo(String classe) => _tipo(_estado.item(classe));

  /// Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.
  List<String> anteriores(String classe) => [..._anteriores(_estado.item(classe))];

  /// Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.
  List<String> classes(String? valor) => _estado.classes(lnln.extrairTipo(valor));

  /// Se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).
  bool usaTabelaUnica(String classe) {
    final item = _estado.item(classe);
    return item.containsKey('reservado') || item.containsKey('compartilhado');
  }

  /// Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
  ///
  /// Sem [reservado], o tipo é sorteado; se já tiver dono, avisa e sorteia o próximo. Com [reservado] (Z6 a Z9), usa o tipo
  /// escolhido, que pode já servir a outras classes.
  String registrar(String classe, {String? reservado}) {
    if (reservado != null && !tiposReservados.contains(reservado)) {
      throw ErroLnln('${jsonEncode(reservado)} não é um tipo reservado. Só ${tiposReservados.join(', ')} podem ser escolhidos');
    }
    _mudar((atual) {
      final existente = atual.procurar(classe);
      if (existente == null) {
        final novo = reservado == null ? _sortear(atual, classe) : _escolher(atual, classe, reservado);
        return _Estado(atual.hifen, [...atual.itens, novo]);
      }
      if (reservado != null && reservado != _tipo(existente)) {
        throw ErroLnln('$classe já tem o tipo ${_tipo(existente)}, que não pode mudar');
      }
      return atual;
    });
    return tipo(classe);
  }

  _Item _sortear(_Estado atual, String classe) {
    final tipo = lnln.sortearTipo(classe, atual.itens.expand(_tiposDoItem), _chave, aoColidir: (t) {
      _avisar('Aviso: $t já pertence a ${atual.classes(t).last}. Sorteando o próximo tipo para $classe.');
    });
    return {'classe': classe, 'tipo': tipo};
  }

  _Item _escolher(_Estado atual, String classe, String tipo) {
    final outras = atual.classes(tipo);
    if (outras.isNotEmpty) {
      _avisar('Aviso: $tipo também é o tipo de ${outras.join(', ')}. A tabela única impede códigos iguais entre elas.');
    }
    return {'classe': classe, 'tipo': tipo, 'reservado': true};
  }

  // ---------------------------------------------------------- códigos

  /// Um código para a classe. Para gravar, prefira [emitir].
  String gerar(String classe) => lnln.gerar(tipo(classe), _chave);

  /// Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes.
  ///
  /// [gravar] deve, numa só transação, inserir na tabela da classe e, se `tabelaUnica`, também em lnln_emitido; devolve false (com
  /// a transação desfeita) quando a restrição de unicidade recusar. Qualquer outro erro do banco deve seguir adiante.
  Future<String> emitir(String classe, FutureOr<bool> Function(String codigo, bool tabelaUnica) gravar) async {
    for (var i = 0; i < 5; i++) {
      final codigo = gerar(classe);
      if (await gravar(codigo, usaTabelaUnica(classe))) return codigo;
    }
    throw ColisoesSeguidas(classe);
  }

  /// Confere a estrutura e avisa se o tipo não for da classe (ou, sem [classe], de nenhuma do registro).
  Resultado validar(String? valor, [String? classe]) => lnln.validar(
        valor,
        tiposEsperados: classe == null ? _estado.itens.expand(_tiposDoItem) : _tiposDoItem(_estado.item(classe)),
      );

  // ---------------------------------------------------------- exibição

  /// Exibição geral, com ou sem hífen. Pode mudar a qualquer momento, porque não altera nenhum código gravado.
  void definirHifen(bool hifen) => _mudar((atual) => _Estado(hifen, atual.itens));

  /// Exibição só de uma classe. Com null, ela volta a seguir a geral.
  void definirHifenDaClasse(String classe, bool? hifen) => _mudar((atual) {
        atual.item(classe);
        return _Estado(atual.hifen, [
          for (final i in atual.itens)
            if (_classe(i) != classe)
              i
            else
              {
                ...{...i}..remove('hifen'),
                if (hifen != null) 'hifen': hifen
              },
        ]);
      });

  /// O que vale para a classe: a configuração dela ou, se não houver, a geral.
  bool mostraHifen([String? classe]) => (_estado.procurar(classe)?['hifen'] ?? _estado.hifen) as bool;

  /// O código como deve aparecer na tela. Sem [classe], ela é deduzida do tipo; num tipo com várias classes não há como deduzir, e
  /// vale a configuração geral.
  String exibir(String? valor, [String? classe]) => lnln.formatar(valor, hifen: mostraHifen(classe ?? _unica(classes(valor))));
}

String? _unica(List<String> lista) => lista.length == 1 ? lista.first : null;
