// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Foundation

public struct Problema: Equatable, Sendable {
    public let erro: String
    public let detalhe: String
}

/// Uma classe do registro. Guarda os campos na ordem do arquivo.
private struct Item {
    var campos: Json

    var classe: String { texto("classe") }
    var tipo: String { texto("tipo") }
    var anteriores: [String] {
        guard case .lista(let lista) = campos["anteriores"] else { return [] }
        return lista.compactMap { if case .texto(let t) = $0 { t } else { nil } }
    }
    var hifen: Bool? { if case .logico(let h) = campos["hifen"] { h } else { nil } }
    /// O tipo atual e, depois dele, os anteriores.
    var tipos: [String] { [tipo] + anteriores }

    private func texto(_ nome: String) -> String { if case .texto(let t) = campos[nome] { t } else { "" } }

    func tem(_ marca: String) -> Bool { campos[marca] != nil }

    init(_ campos: [Json.Campo]) { self.campos = .objeto(campos) }

    /// nil se estiver malformado.
    init?(_ valor: Json) {
        guard case .objeto(let campos) = valor, valor["classe"] != nil, valor["tipo"] != nil else { return nil }
        self.campos = valor
        let certos = campos.allSatisfy { campo in
            switch (campo.nome, campo.valor) {
            case ("classe", .texto), ("tipo", .texto), ("hifen", .logico), ("reservado", .logico(true)), ("compartilhado", .logico(true)):
                true
            case ("anteriores", .lista(let lista)): !lista.isEmpty && lista.allSatisfy { if case .texto = $0 { true } else { false } }
            default: false
            }
        }
        // os anteriores não se repetem nem incluem o tipo atual
        guard certos, Set(tipos.map(exato)).count == tipos.count else { return nil }
    }

    mutating func definirHifen(_ hifen: Bool?) {
        guard case .objeto(var lista) = campos else { return }
        lista.removeAll { $0.nome == "hifen" }
        if let hifen { lista.append(.init("hifen", .logico(hifen))) }
        campos = .objeto(lista)
    }
}

/// Para comparar textos ainda não conferidos: o Swift considera iguais textos diferentes, como "K" e o sinal de kelvin.
private func exato(_ texto: String) -> [UInt8] { Array(texto.utf8) }

private func reservado(_ tipo: String) -> Bool { Lnln.tiposReservados.contains(tipo) }

/// O conteúdo do arquivo.
private struct Estado {
    var hifen = true
    var itens = [Item]()

    init(itens: [Item] = []) { self.itens = itens }

    init(lendo caminho: String) throws {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: URL(fileURLWithPath: caminho))
        } catch CocoaError.fileReadNoSuchFile {
            throw ErroLnln.registroAusente(caminho)
        }
        let registro: Json
        do { registro = try Json(lendo: bytes) } catch { throw ErroLnln.dados("\(caminho) não é um JSON válido: \(error)") }
        let problemas = Registro.conferir(registro)
        guard problemas.isEmpty else { throw ErroLnln.registroInvalido(problemas) }
        if case .logico(let h) = registro["hifen"] { hifen = h }
        if case .lista(let lista) = registro["tipos"] { itens = lista.compactMap { Item($0) } }
    }

    func procurar(_ classe: String) -> Item? { itens.first { $0.classe == classe } }

    func item(_ classe: String) throws -> Item {
        guard let item = procurar(classe) else { throw ErroLnln.classeNaoRegistrada(classe) }
        return item
    }

    func classes(_ tipo: String) -> [String] { itens.filter { $0.tipos.contains(tipo) }.map(\.classe) }

    func gravar(_ caminho: String) throws {
        let campos = itens.map(\.campos)
        let problemas = Registro.conferir(.objeto([.init("versao", .texto(Lnln.versao)), .init("tipos", .lista(campos))]))
        guard problemas.isEmpty else { throw ErroLnln.registroInvalido(problemas) }  // nada com conflito chega ao arquivo
        let lista = campos.isEmpty ? "[]" : "[\n" + campos.map { "    \($0.escrito)" }.joined(separator: ",\n") + "\n  ]"
        let texto = "{\n  \"versao\": \"\(Lnln.versao)\",\n  \"hifen\": \(hifen),\n  \"tipos\": \(lista)\n}\n"
        // .atomic: escreve ao lado e troca de uma vez
        try Data(texto.utf8).write(to: URL(fileURLWithPath: caminho), options: .atomic)
    }
}

/// Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira.
private func comTrava(_ caminho: String, espera: TimeInterval, _ acao: () throws -> Void) throws {
    let trava = URL(fileURLWithPath: caminho + ".trava")
    let limite = Date(timeIntervalSinceNow: espera)
    while true {
        do {
            try Data().write(to: trava, options: .withoutOverwriting)
            break
        } catch CocoaError.fileWriteFileExists {
            guard Date() < limite else { throw ErroLnln.registroOcupado(trava: trava.path) }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
    defer { try? FileManager.default.removeItem(at: trava) }
    try acao()
}

/// Registro de tipos: decide e guarda, num arquivo JSON, qual tipo (par LN) identifica cada classe/objeto. É para o servidor.
///
/// O tipo é sorteado a partir da chave do projeto e do nome da classe. Depois de atribuído, vale o que está no arquivo: trocar ou perder
/// a chave não muda nenhum tipo existente.
///
/// Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias tarefas ao mesmo tempo.
/// Linha de comando em ../registro. Especificação: ../../../../LNLN.md, seção 5.
public final class Registro: @unchecked Sendable {
    public typealias Avisar = @Sendable (String) -> Void

    public let caminho: String
    private let chave: String?
    private let avisar: Avisar
    private let esperaTrava: TimeInterval
    private let cadeado = NSLock()  // protege _estado
    private var _estado: Estado
    private var estado: Estado { cadeado.withLock { _estado } }

    public static let naSaidaDeErros: Avisar = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }

    /// Abre um registro existente. Sem `chave`, usa LNLN_CHAVE do ambiente. `esperaTrava` é quanto esperar, em segundos, por outro
    /// processo que esteja registrando.
    public init(
        _ caminho: String, chave: String? = nil, esperaTrava: TimeInterval = 10, avisar: @escaping Avisar = Registro.naSaidaDeErros
    ) throws {
        self.caminho = caminho
        self.chave = chave ?? ProcessInfo.processInfo.environment[Lnln.variavelChave]
        self.esperaTrava = esperaTrava
        self.avisar = avisar
        _estado = try Estado(lendo: caminho)
    }

    /// Começa o registro vazio de um projeto novo. Recusa se o arquivo já existir.
    public static func criar(_ caminho: String, chave: String? = nil, avisar: @escaping Avisar = naSaidaDeErros) throws -> Registro {
        try estrear(caminho, [])
        return try Registro(caminho, chave: chave, avisar: avisar)
    }

    private static func estrear(_ caminho: String, _ itens: [Item]) throws {
        try comTrava(caminho, espera: 10) {
            // attributesOfItem não segue atalhos: um atalho quebrado também conta como existente
            if (try? FileManager.default.attributesOfItem(atPath: caminho)) != nil { throw ErroLnln.registroExistente(caminho) }
            try Estado(itens: itens).gravar(caminho)
        }
    }

    /// Relê o arquivo, com a trava, aplica a mudança, grava e só depois troca o estado em memória. `acao` devolve se houve mudança.
    private func mudar(_ acao: (inout Estado) throws -> Bool) throws {
        try comTrava(caminho, espera: esperaTrava) {
            var novo = try Estado(lendo: caminho)  // outro processo pode ter gravado desde a abertura
            if try acao(&novo) { try novo.gravar(caminho) }
            cadeado.withLock { _estado = novo }
        }
    }

    // MARK: - conferência

    /// Todos os problemas do conteúdo de um registro, na ordem em que aparecem. Vazio quer dizer íntegro.
    public static func conferir(_ registro: Json) -> [Problema] {
        guard case .objeto(let campos) = registro, registro["versao"] == .texto(Lnln.versao), case .lista(let lista) = registro["tipos"],
            campos.allSatisfy({ campo in
                switch (campo.nome, campo.valor) {
                case ("versao", _), ("tipos", _), ("hifen", .logico): true
                default: false
                }
            })
        else {
            let esperado = "esperado {\"versao\": \"\(Lnln.versao)\", \"tipos\": [...]} e, se quiser, \"hifen\": true ou false"
            return [Problema(erro: "ESTRUTURA_INVALIDA", detalhe: esperado)]
        }
        var problemas = [Problema]()
        func apontar(_ erro: String, _ detalhe: String) { problemas.append(Problema(erro: erro, detalhe: detalhe)) }
        var porClasse = [[UInt8]: String]()
        var donos = [[UInt8]: (classe: String, compartilha: Bool)]()
        for (i, valor) in lista.enumerated() {
            guard let item = Item(valor) else {
                apontar("ESTRUTURA_INVALIDA", "item \(i + 1)")
                continue
            }
            let (classe, tipo, nome) = (item.classe, item.tipo, Json.aspas(item.classe))
            if !Lnln.classeBemFormada(classe) { apontar("CLASSE_INVALIDA", nome) }
            if let outro = porClasse[exato(classe)] {
                apontar("CLASSE_DUPLICADA", "\(nome) aparece com \(Json.aspas(outro)) e \(Json.aspas(tipo))")
            } else {
                porClasse[exato(classe)] = tipo
            }
            let (marcado, compartilha) = (item.tem("reservado"), item.tem("compartilhado"))
            if Lnln.tipoBemFormado(tipo), reservado(tipo) != marcado {
                let motivo = marcado ? "marcado como reservado, mas ele é um tipo comum" : "sem a marca \"reservado\": true"
                apontar("TIPO_RESERVADO", "\(nome) usa \(tipo) \(motivo)")
            }
            for t in item.tipos {
                if !Lnln.tipoBemFormado(t) { apontar("TIPO_INVALIDO", "\(nome) usa \(Json.aspas(t))") }
                guard let dono = donos[exato(t)] else {
                    donos[exato(t)] = (classe, compartilha)
                    continue
                }
                if exato(dono.classe) != exato(classe), !reservado(t), !(compartilha && dono.compartilha) {
                    apontar("TIPO_DUPLICADO", "\(Json.aspas(t)) pertence a \(Json.aspas(dono.classe)) e a \(nome)")
                }
            }
        }
        return problemas
    }

    // MARK: - tipos

    /// Classe e tipo atual, na ordem do registro.
    public var tipos: [(classe: String, tipo: String)] { estado.itens.map { ($0.classe, $0.tipo) } }

    public func tipo(_ classe: String) throws -> String { try estado.item(classe).tipo }

    /// Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.
    public func anteriores(_ classe: String) throws -> [String] { try estado.item(classe).anteriores }

    /// Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.
    public func classes(_ valor: String?) -> [String] { estado.classes(Lnln.extrairTipo(valor)) }

    /// Se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).
    public func usaTabelaUnica(_ classe: String) throws -> Bool {
        let item = try estado.item(classe)
        return item.tem("reservado") || item.tem("compartilhado")
    }

    /// Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
    ///
    /// Sem `reservado`, o tipo é sorteado; se já tiver dono, avisa e sorteia o próximo. Com `reservado` (Z6 a Z9), usa o tipo escolhido,
    /// que pode já servir a outras classes.
    @discardableResult
    public func registrar(_ classe: String, reservado escolhido: String? = nil) throws -> String {
        if let escolhido, !reservado(escolhido) {
            let aceitos = Lnln.tiposReservados.joined(separator: ", ")
            throw ErroLnln.dados("\(Json.aspas(escolhido)) não é um tipo reservado. Só \(aceitos) podem ser escolhidos")
        }
        try mudar { atual in
            if let item = atual.procurar(classe) {
                if let escolhido, escolhido != item.tipo {
                    throw ErroLnln.dados("\(classe) já tem o tipo \(item.tipo), que não pode mudar")
                }
                return false
            }
            atual.itens.append(try escolhido.map { escolher(atual, classe, $0) } ?? sortear(atual, classe))
            return true
        }
        return try tipo(classe)
    }

    private func sortear(_ atual: Estado, _ classe: String) throws -> Item {
        let tipo = try Lnln.sortearTipo(classe: classe, usados: atual.itens.flatMap(\.tipos), chave: chave) { t in
            avisar("Aviso: \(t) já pertence a \(atual.classes(t).last ?? "outra"). Sorteando o próximo tipo para \(classe).")
        }
        return Item([.init("classe", .texto(classe)), .init("tipo", .texto(tipo))])
    }

    private func escolher(_ atual: Estado, _ classe: String, _ tipo: String) -> Item {
        let outras = atual.classes(tipo)
        if !outras.isEmpty {
            avisar("Aviso: \(tipo) também é o tipo de \(outras.joined(separator: ", ")). A tabela única impede códigos iguais entre elas.")
        }
        return Item([.init("classe", .texto(classe)), .init("tipo", .texto(tipo)), .init("reservado", .logico(true))])
    }

    // MARK: - registro perdido

    /// Recria um registro perdido a partir dos códigos já gravados. Basta um código, ou só os 2 primeiros caracteres, de cada tipo que
    /// aparece em cada tabela. Não usa a chave.
    ///
    /// Duas situações dependem do programador; sem a decisão, lança `faltaDecidir` e nada é gravado:
    /// - classe com mais de um tipo: `atuais` (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
    /// - tipo sorteável em mais de uma classe: com `compartilhar`, elas passam a usar a tabela única.
    public static func refazer(
        _ caminho: String, codigos: some Sequence<(classe: String, codigo: String)>, atuais: [String: String] = [:],
        compartilhar: Bool = false, chave: String? = nil, avisar: @escaping Avisar = naSaidaDeErros
    ) throws -> Registro {
        var (porClasse, porTipo) = (Agrupado(), Agrupado())
        for (classe, codigo) in codigos {
            let limpo = Lnln.normalizar(codigo)
            if limpo.utf8.count != 2, let erro = Lnln.validar(limpo).erro {
                throw ErroLnln.dados("Código inválido em \(classe): \(Json.aspas(codigo)) (\(erro.rawValue))")
            }
            let tipo = Lnln.extrairTipo(limpo)
            porClasse.incluir(tipo, em: classe)
            porTipo.incluir(classe, em: tipo)
        }
        let divididos = porTipo.grupos.filter { $0.valores.count > 1 && !reservado($0.nome) }
        var duvidas = porClasse.grupos.filter { $0.valores.count > 1 && atuais[$0.nome] == nil }
            .map { "\($0.nome) tem os tipos \($0.valores.joined(separator: ", ")): escolha o atual" }
        duvidas += atuais.sorted { $0.key < $1.key }.filter { !porClasse[$0.key].contains($0.value) }
            .map { "\($0.value) não é um tipo de \($0.key)" }
        if !compartilhar {
            duvidas += divididos.map { "\($0.nome) está em \($0.valores.joined(separator: ", ")): confirme o compartilhamento" }
        }
        guard duvidas.isEmpty else { throw ErroLnln.faltaDecidir(duvidas) }
        let itens = porClasse.grupos.map { classe, tipos in
            let atual = atuais[classe] ?? tipos[0]
            var campos: [Json.Campo] = [.init("classe", .texto(classe)), .init("tipo", .texto(atual))]
            if reservado(atual) { campos.append(.init("reservado", .logico(true))) }
            if divididos.contains(where: { $0.valores.contains(classe) }) { campos.append(.init("compartilhado", .logico(true))) }
            if tipos.count > 1 { campos.append(.init("anteriores", .lista(tipos.filter { $0 != atual }.map(Json.texto)))) }
            return Item(campos)
        }
        try estrear(caminho, itens)
        return try Registro(caminho, chave: chave, avisar: avisar)
    }

    // MARK: - códigos

    /// Um código para a classe. Para gravar, prefira `emitir`.
    public func gerar(_ classe: String) throws -> String { try Lnln.gerar(tipo: tipo(classe), chave: chave) }

    /// Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes.
    ///
    /// `gravar` recebe o código e se a tabela única é usada. Deve, numa só transação, inserir na tabela da classe e, se for o caso, em
    /// lnln_emitido; devolve false (com a transação desfeita) quando a restrição de unicidade recusar. Qualquer outro erro do banco deve
    /// seguir adiante.
    public func emitir(_ classe: String, gravar: (_ codigo: String, _ tabelaUnica: Bool) throws -> Bool) throws -> String {
        for _ in 0..<5 {
            let codigo = try gerar(classe)
            if try gravar(codigo, usaTabelaUnica(classe)) { return codigo }
        }
        throw ErroLnln.colisoesSeguidas(classe: classe)
    }

    /// O mesmo, para bancos assíncronos.
    public func emitir(_ classe: String, gravar: (_ codigo: String, _ tabelaUnica: Bool) async throws -> Bool) async throws -> String {
        for _ in 0..<5 {
            let codigo = try gerar(classe)
            if try await gravar(codigo, usaTabelaUnica(classe)) { return codigo }
        }
        throw ErroLnln.colisoesSeguidas(classe: classe)
    }

    /// Confere a estrutura e avisa se o tipo não for de nenhuma classe do registro.
    public func validar(_ valor: String?) throws -> Lnln.Resultado {
        try Lnln.validar(valor, tiposEsperados: estado.itens.flatMap(\.tipos))
    }

    /// Confere a estrutura e avisa se o tipo não for da classe.
    public func validar(_ valor: String?, classe: String) throws -> Lnln.Resultado {
        try Lnln.validar(valor, tiposEsperados: estado.item(classe).tipos)
    }

    // MARK: - exibição

    /// Exibição geral, com ou sem hífen. Pode mudar a qualquer momento, porque não altera nenhum código gravado.
    public func definirHifen(_ hifen: Bool) throws {
        try mudar { atual in
            atual.hifen = hifen
            return true
        }
    }

    /// Exibição só de uma classe. Com nil, ela volta a seguir a geral.
    public func definirHifen(_ hifen: Bool?, classe: String) throws {
        try mudar { atual in
            guard let i = atual.itens.firstIndex(where: { $0.classe == classe }) else { throw ErroLnln.classeNaoRegistrada(classe) }
            atual.itens[i].definirHifen(hifen)
            return true
        }
    }

    /// O que vale para a classe: a configuração dela ou, se não houver, a geral.
    public func mostraHifen(_ classe: String? = nil) -> Bool {
        let e = estado
        return classe.flatMap(e.procurar)?.hifen ?? e.hifen
    }

    /// O código como deve aparecer na tela. Sem `classe`, ela é deduzida do tipo; num tipo com várias classes não há como deduzir, e vale
    /// a configuração geral.
    public func exibir(_ valor: String?, classe: String? = nil) -> String {
        let donas = classes(valor)
        return Lnln.formatar(valor, hifen: mostraHifen(classe ?? (donas.count == 1 ? donas[0] : nil)))
    }
}

/// Grupos de textos sem repetição, na ordem em que aparecem.
private struct Agrupado {
    private(set) var grupos = [(nome: String, valores: [String])]()
    private var posicoes = [String: Int]()

    subscript(nome: String) -> [String] { posicoes[nome].map { grupos[$0].valores } ?? [] }

    mutating func incluir(_ valor: String, em nome: String) {
        guard let i = posicoes[nome] else {
            posicoes[nome] = grupos.count
            grupos.append((nome, [valor]))
            return
        }
        if !grupos[i].valores.contains(valor) { grupos[i].valores.append(valor) }
    }
}
