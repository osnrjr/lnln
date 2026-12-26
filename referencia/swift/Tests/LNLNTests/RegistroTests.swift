// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Testes do registro de tipos e da linha de comando. Cada teste usa uma pasta temporária.

import Foundation
import Testing

@testable import LNLN
@testable import registro

/// Guarda textos vindos de várias tarefas.
final class Coletor: @unchecked Sendable {
    private let cadeado = NSLock()
    private var itens = [String]()
    var tudo: [String] { cadeado.withLock { itens } }
    func incluir(_ t: String) { cadeado.withLock { itens.append(t) } }
}

@Suite final class RegistroDeTipos {
    let pasta: URL
    let caminho: String
    let avisos = Coletor()

    init() throws {
        pasta = FileManager.default.temporaryDirectory.appendingPathComponent("lnln-\(UUID())")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: false)
        caminho = pasta.appendingPathComponent("tipos.json").path
    }

    deinit { try? FileManager.default.removeItem(at: pasta) }

    func criar(com chave: String = chave) throws -> Registro { try .criar(caminho, chave: chave, avisar: avisos.incluir) }
    func abrir(com chave: String = chave) throws -> Registro { try Registro(caminho, chave: chave, avisar: avisos.incluir) }
    func conteudo() throws -> String { try String(contentsOfFile: caminho, encoding: .utf8) }
    func escrever(_ texto: String, em onde: String? = nil) throws {
        try Data(texto.utf8).write(to: URL(fileURLWithPath: onde ?? caminho))
    }
    func apagar() throws { try FileManager.default.removeItem(atPath: caminho) }
    func nomes() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: pasta.path) }

    @Test func conferirCadaConflito() throws {
        for v in vetores.casos("registros") { #expect(Registro.conferir(v.campo("registro")).map(\.erro) == v.textos("erros")) }
        #expect(Registro.conferir(.nulo).map(\.erro) == ["ESTRUTURA_INVALIDA"])
        // "K" e o sinal de kelvin são iguais para o Swift, mas não são o mesmo tipo
        let parecidos = #"{"versao": "1.0.2", "tipos": [{"classe": "a", "tipo": "K1"}, {"classe": "b", "tipo": "\u212a1"}]}"#
        #expect(try Registro.conferir(Json(lendo: parecidos.utf8)).map(\.erro) == ["TIPO_INVALIDO"])
    }

    @Test func registrarEEstavelENaoRepete() throws {
        let r = try criar()
        let tipos = try (0..<230).map { try r.registrar("classe_\($0)") }
        #expect(tipos.sorted() == Lnln.tiposSorteaveis())
        recusa("cheio", "escolha um reservado") { try r.registrar("mais_uma") }
        let reaberto = try abrir(com: Lnln.novaChave())  // outra chave não muda o que já existe
        #expect(reaberto.tipos.map(\.tipo) == tipos)
        #expect(try reaberto.registrar("classe_7") == tipos[7])
        #expect(try ["extra_1", "extra_2"].map { try r.registrar($0, reservado: "Z6") } == ["Z6", "Z6"])
    }

    @Test func trocarOuPerderAChave() throws {
        let antes = try criar()
        for i in 0..<40 { try antes.registrar("classe_\(i)") }
        let ids = try antes.tipos.map { ($0.classe, $0.tipo, try antes.gerar($0.classe)) }
        let depois = try abrir(com: Lnln.novaChave())
        for i in 0..<40 { try depois.registrar("nova_\(i)") }
        #expect(Set(depois.tipos.map(\.tipo)).count == 80)
        for (classe, tipo, id) in ids {
            #expect(try depois.tipo(classe) == tipo)
            #expect(try depois.validar(id, classe: classe).aviso == nil)
        }
        #expect(try abrir(com: "").registrar("classe_0") == ids[0].1)
        #expect(throws: ErroLnln.chaveInvalida) { try self.abrir(com: "").registrar("outra") }
    }

    @Test func tipoComDonoAvisaESorteiaOProximo() throws {
        let tipos = vetores.casos("derivacao_tipo").filter { $0.texto("classe") == "pedido" }.map { $0.texto("tipo") }
        try escrever(#"{"versao": "1.0.2", "tipos": [{"classe": "antiga", "tipo": "\#(tipos[0])"}]}"#)
        #expect(try abrir().registrar("pedido") == tipos[1])
        #expect(avisos.tudo.first?.contains("\(tipos[0]) já pertence a antiga") == true)
    }

    @Test func reservadoSoPorEscolha() throws {
        let semChave = try criar(com: "")  // escolher não sorteia, então não usa a chave
        #expect(try semChave.registrar("sistema", reservado: "Z9") == "Z9")
        #expect(try conteudo().contains(#""reservado": true"#))
        for (classe, tipo) in [("sistema", "Z8"), ("outra", "A1"), ("outra", "Z5"), ("outra", "")] {
            recusa { try semChave.registrar(classe, reservado: tipo) }
        }
        try semChave.registrar("auditoria", reservado: "Z9")
        #expect(avisos.tudo.first?.contains("Z9 também é o tipo de sistema. A tabela única") == true)
        #expect(throws: ErroLnln.chaveInvalida) { try semChave.gerar("sistema") }
        let id = try abrir().gerar("sistema")
        #expect(try abrir().classes(id) == ["sistema", "auditoria"])
        #expect(try abrir().validar(id, classe: "auditoria").aviso == nil)
    }

    @Test func nomeMaliciosoNaoAlteraOArquivo() throws {
        let r = try criar()
        let antes = try conteudo()
        for classe in [#"a", "tipo": "Z8"#, "a\nb", "a\n", "Pedido", "", "a..b", "a.", "9a", "a\u{301}", "\u{212A}"] {
            recusa("CLASSE_INVALIDA") { try r.registrar(classe, reservado: "Z9") }
            recusa("Nome de classe inválido") { try r.registrar(classe) }
        }
        #expect(try conteudo() == antes && nomes() == ["tipos.json"])
    }

    @Test func registrosSimultaneosNaoSePerdem() async throws {
        _ = try criar()
        // processos: o programa fica ao lado do executável de testes
        let programa = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("registro")
        let filhos = try (0..<3).map { n in
            let p = Process()
            p.executableURL = programa
            p.arguments = ["registrar", caminho] + (0..<10).map { "p\(n)_\($0)" }
            p.environment = [Lnln.variavelChave: chave]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            return p
        }
        // tarefas: quatro no mesmo objeto
        let r = try abrir()
        try await withThrowingTaskGroup(of: Void.self) { grupo in
            for n in 0..<4 { grupo.addTask { for i in 0..<5 { try r.registrar("t\(n)_\(i)") } } }
            try await grupo.waitForAll()
        }
        for p in filhos {
            p.waitUntilExit()
            #expect(p.terminationStatus == 0)
        }
        let tipos = try abrir().tipos.map(\.tipo)
        #expect(tipos.count == 50 && Set(tipos).count == 50)
        #expect(try nomes() == ["tipos.json"])
    }

    @Test func travaAbandonadaEApontada() throws {
        _ = try criar()
        try escrever("", em: caminho + ".trava")
        let r = try Registro(caminho, chave: chave, esperaTrava: 0)
        recusa("apague", "tipos.json.trava") { try r.registrar("pedido") }
        #expect(try abrir().tipos.isEmpty)
    }

    @Test func gerarValidarEEmitirPorClasse() async throws {
        struct ErroDoBanco: Error {}
        let r = try criar()
        for classe in ["pedido", "cliente"] { try r.registrar(classe) }
        try r.registrar("sistema", reservado: "Z9")
        let id = try r.gerar("pedido")
        #expect(try r.validar(id).aviso == nil && r.validar(id, classe: "pedido").aviso == nil)
        #expect(try r.validar(id, classe: "cliente") == Lnln.Resultado(canonico: id, aviso: .tipoDiferente))
        #expect(r.classes(id) == ["pedido"])
        #expect(throws: ErroLnln.classeNaoRegistrada("nao_registrada")) { try r.gerar("nao_registrada") }
        let recebidos = Coletor()
        let emitido = try await r.emitir("sistema") { codigo, unica in
            await Task.yield()
            #expect(unica)
            recebidos.incluir(codigo)
            return recebidos.tudo.count == 3
        }
        #expect(Set(recebidos.tudo).count == 3 && recebidos.tudo.last == emitido)
        try emitirSemEsperar(r)
        var vezes = 0
        await #expect(throws: ErroDoBanco.self) {
            try await r.emitir("pedido") { _, _ in
                vezes += 1
                await Task.yield()
                throw ErroDoBanco()
            }
        }
        #expect(vezes == 1)  // outro erro do banco não é colisão
    }

    private func emitirSemEsperar(_ r: Registro) throws {
        var vezes = 0
        #expect(throws: ErroLnln.colisoesSeguidas(classe: "pedido")) {
            try r.emitir("pedido") { _, unica in
                vezes += 1
                return unica
            }
        }
        #expect(vezes == 5)
        #expect(try Lnln.validar(r.emitir("pedido") { _, _ in true }).valido)
    }

    @Test func registroAusenteOrientaENaoCriaOutro() throws {
        recusa("git", "refazer", "novo") { try abrir() }
        let r = try criar()
        try r.registrar("pedido")
        try apagar()  // sumiu com o sistema aberto
        #expect(throws: ErroLnln.registroAusente(caminho)) { try r.registrar("cliente") }
        #expect(try nomes().isEmpty)
        _ = try criar()
        #expect(throws: ErroLnln.registroExistente(caminho)) { try self.criar() }
        #expect(throws: CocoaError.self) { try Registro.criar(self.pasta.path + "/nao/tipos.json") }
    }

    @Test func refazerPelosCodigosGravadosSemAChave() throws {
        let original = try criar()
        for i in 0..<20 { try original.registrar("classe_\(i)") }
        for classe in ["sistema", "auditoria"] { try original.registrar(classe, reservado: "Z9") }
        let gravados = try original.tipos.flatMap { c in
            [(classe: c.classe, codigo: try original.gerar(c.classe)), (c.classe, Lnln.formatar(try original.gerar(c.classe)))]
        }
        let antes = try conteudo()
        try apagar()
        _ = try Registro.refazer(caminho, codigos: gravados, chave: "")
        #expect(try conteudo() == antes)
        #expect(throws: ErroLnln.registroExistente(caminho)) { try Registro.refazer(self.caminho, codigos: gravados) }
    }

    @Test func refazerSoGravaDepoisDasDecisoes() throws {
        let gravados = [(classe: "pedido", codigo: "Q9"), ("pedido", "B3"), ("cliente", "B3"), ("produto", "E5")]
        recusa("pedido tem os tipos Q9, B3", "B3 está em pedido, cliente: confirme") { try Registro.refazer(caminho, codigos: gravados) }
        for atuais in [["pedido": "A1"], ["nao_existe": "Q9", "pedido": "Q9"]] {
            recusa("não é um tipo de") { try Registro.refazer(caminho, codigos: gravados, atuais: atuais, compartilhar: true) }
        }
        for ruim in ["Q9N5-S3F4-V6F3-Z3K6", "K12WF22MT5RQ7L", ""] {
            recusa("Código inválido em pedido") { try Registro.refazer(caminho, codigos: [(classe: "pedido", codigo: ruim)]) }
        }
        #expect(try nomes().isEmpty)
        let r = try Registro.refazer(
            caminho, codigos: gravados, atuais: ["pedido": "Q9"], compartilhar: true, chave: chave, avisar: avisos.incluir)
        #expect(r.tipos.map { "\($0.classe) \($0.tipo)" } == ["pedido Q9", "cliente B3", "produto E5"])
        #expect(try r.anteriores("pedido") == ["B3"])
        #expect(try ["pedido", "cliente", "produto"].map(r.usaTabelaUnica) == [true, true, false])
        #expect(try r.validar(Lnln.montar("B3A1A1A1A1A1A1"), classe: "pedido").aviso == nil)  // tipo antigo segue reconhecido
        for i in 0..<227 { try r.registrar("classe_\(i)") }
        #expect(Set(r.tipos.map(\.tipo)).count == 230)  // Q9, B3 e E5 nunca voltam ao sorteio
    }

    @Test func hifenGeralEPorClasse() throws {
        let r = try criar()
        for classe in ["pedido", "cliente"] { try r.registrar(classe) }
        try r.definirHifen(false)
        try r.definirHifen(true, classe: "pedido")
        try r.registrar("produto")  // registrar não apaga a configuração
        let reaberto = try abrir()
        #expect(["pedido", "cliente", "produto", nil].map { reaberto.mostraHifen($0) } == [true, false, false, false])
        let id = try r.gerar("pedido")
        #expect(Lnln.normalizar(id) == id && r.exibir(id) == Lnln.formatar(id))
        try r.definirHifen(nil, classe: "pedido")
        #expect(r.exibir(id) == id)
        #expect(throws: ErroLnln.classeNaoRegistrada("nao_registrada")) { try r.definirHifen(true, classe: "nao_registrada") }
        for v in vetores.casos("exibicao") {
            try escrever(v.campo("registro").escrito)
            #expect(try abrir().exibir(v.texto("entrada"), classe: v["classe"]?.texto) == v.texto("exibido"))
        }
    }

    @Test func recusaArquivoComConflitoOuQueNaoEJson() throws {
        let duplicado = try #require(vetores.casos("registros").first { $0.textos("erros").contains("TIPO_DUPLICADO") })
        try escrever(duplicado.campo("registro").escrito)
        recusa("TIPO_DUPLICADO") { try abrir() }
        for ruim in ["", "{", #"{"versao": "1.0.2", "tipos": []}x"#] {
            try escrever(ruim)
            recusa("não é um JSON válido") { try abrir() }
        }
    }

    @Test func linhaDeComando() throws {
        // Roda o comando, compara o código de saída e procura o texto.
        func rodar(_ codigo: Int32, _ trecho: String, _ args: String..., em local: SourceLocation = #_sourceLocation) {
            let saida = Coletor()
            #expect(Comando.rodar(args, saida: saida.incluir, erros: saida.incluir) == codigo, "\(saida.tudo)", sourceLocation: local)
            #expect(saida.tudo.joined(separator: "\n").contains(trecho), "\(saida.tudo)", sourceLocation: local)
        }
        let (env, csv) = (pasta.path + "/.env", pasta.path + "/codigos.csv")
        try escrever("OUTRA=1\r\nexport LNLN_CHAVE=\"\(chave)\"\r\n", em: env)
        rodar(1, "Registro não encontrado", "registrar", caminho, "pedido", "--env", env)
        rodar(0, "Registro novo", "novo", caminho)
        rodar(1, "já existe", "novo", caminho)
        try escrever("OUTRA=1\n", em: csv)
        rodar(1, "Defina LNLN_CHAVE", "registrar", caminho, "pedido", "--env", csv)
        rodar(0, "pedido com hífen\n", "registrar", caminho, "pedido", "cliente", "--env", env)
        rodar(0, "2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma", "conferir", caminho)
        rodar(1, "uma classe por vez", "registrar", caminho, "um", "dois", "--reservado", "Z7")
        rodar(0, "Z7 sistema (reservado; tabela única)", "registrar", caminho, "sistema", "--reservado=Z7")
        rodar(0, "cliente sem hífen", "hifen", caminho, "nao")
        rodar(0, "pedido com hífen\n", "hifen", caminho, "sim", "pedido")
        rodar(0, "pedido sem hífen\n", "hifen", caminho, "geral", "pedido")
        rodar(0, "cliente sem hífen", "listar", caminho)
        rodar(1, "não registrada", "hifen", caminho, "sim", "nao_existe")
        rodar(1, "com ou sem", "hifen", caminho, "geral")
        rodar(0, "LNLN_CHAVE=", "chave")
        rodar(2, "Erro")
        rodar(2, "Erro", "nada")
        rodar(2, "Erro", "novo")
        rodar(2, "Erro", "hifen", caminho, "talvez")
        rodar(2, "opção desconhecida", "listar", caminho, "--env", env)
        rodar(2, "pede um valor", "registrar", caminho, "x", "--env")
        try escrever(conteudo().replacingOccurrences(of: "cliente", with: "pedido"))
        rodar(1, "CLASSE_DUPLICADA", "conferir", caminho)
        try apagar()
        try escrever("pedido,Q9\r\npedido, B3\n\"cliente\",B3\n", em: csv)
        rodar(1, "Falta decidir", "refazer", caminho, csv)
        rodar(2, "classe=tipo", "refazer", caminho, csv, "--atual", "pedido")
        rodar(0, "Q9 pedido (tabela única; antes: B3)", "refazer", caminho, csv, "--atual", "pedido=Q9", "--compartilhar")
        try apagar()
        for ruim in ["", "pedido\n", "classe,codigo\n"] {
            try escrever(ruim, em: csv)
            rodar(1, "Erro", "refazer", caminho, csv)
        }
        #expect(!FileManager.default.fileExists(atPath: caminho))
    }
}
