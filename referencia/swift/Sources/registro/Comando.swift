// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Foundation
import LNLN

/// Administra o registro de tipos do LNLN (a opção --env lê a chave de um arquivo .env).
///
///     swift run registro chave                                      cria uma chave para o .env
///     swift run registro novo tipos.json                            começa o registro de um projeto novo
///     swift run registro registrar tipos.json pedido cliente --env .env
///     swift run registro registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
///     swift run registro hifen tipos.json nao                       exibição geral: sim ou nao
///     swift run registro hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
///     swift run registro refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
///     swift run registro conferir tipos.json                        sai com erro se houver conflito
///     swift run registro listar tipos.json
///
/// Saída: 0 certo, 1 recusado, 2 comando escrito errado.
struct Comando {
    /// Comando escrito errado.
    struct Uso: Error {
        let motivo: String
        init(_ motivo: String) { self.motivo = motivo }
    }

    typealias Opcoes = [String: [String]]
    typealias Saida = @Sendable (String) -> Void

    /// Nome → opções (true = pede valor) e quantidade de argumentos.
    private static let acoes: KeyValuePairs<String, (opcoes: [String: Bool], argumentos: ClosedRange<Int>)> = [
        "chave": ([:], 0...0),
        "novo": ([:], 1...1),
        "registrar": (["env": true, "reservado": true], 2...Int.max),
        "refazer": (["atual": true, "compartilhar": false], 2...2),
        "hifen": ([:], 2...Int.max),
        "conferir": ([:], 1...1),
        "listar": ([:], 1...1),
    ]

    static func rodar(_ argumentos: [String], saida: Saida, erros: @escaping Saida) -> Int32 {
        do {
            try executar(argumentos, avisar: erros).forEach(saida)
            return 0
        } catch let uso as Uso {
            erros("Erro: \(uso.motivo). Os comandos estão no começo de Sources/registro/Comando.swift")
            return 2
        } catch let erro as ErroLnln {
            erros("Erro: \(erro)")
        } catch {
            erros("Erro: \(error.localizedDescription)")
        }
        return 1
    }

    private static func executar(_ argumentos: [String], avisar: @escaping Saida) throws -> [String] {
        guard let nome = argumentos.first, let acao = acoes.first(where: { $0.key == nome })?.value else {
            throw Uso("use registro \(acoes.map(\.key).joined(separator: "|"))")
        }
        let (args, opcoes) = try separar(argumentos.dropFirst(), aceitas: acao.opcoes)
        guard acao.argumentos.contains(args.count) else { throw Uso("\(nome): quantidade de argumentos incorreta") }
        if nome == "chave" { return ["\(Lnln.variavelChave)=\(Lnln.novaChave())"] }
        let arquivo = args[0]
        if nome == "novo" {
            _ = try Registro.criar(arquivo)
            return ["Registro novo: \(arquivo). Versione este arquivo junto com o código."]
        }
        if nome == "refazer" { try refazer(arquivo, args[1], opcoes) }
        let chave = try opcoes["env"]?.last.map { chaveDoEnv(try ler($0)) }
        let r = try Registro(arquivo, chave: chave, avisar: avisar)
        switch nome {
        case "registrar": try registrar(r, args.dropFirst(), reservado: opcoes["reservado"]?.last)
        case "hifen": try definirHifen(r, args[1], args.dropFirst(2))
        case "conferir": return [try resumir(r)]
        default: break
        }
        return try r.tipos.map { try descrever(r, $0.classe) }
    }

    private static func separar(_ argumentos: ArraySlice<String>, aceitas: [String: Bool]) throws -> ([String], Opcoes) {
        var (args, opcoes, resto) = ([String](), Opcoes(), argumentos.makeIterator())
        while let texto = resto.next() {
            guard texto.hasPrefix("--") else {
                args.append(texto)
                continue
            }
            let partes = texto.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let pedeValor = aceitas[partes[0]], pedeValor || partes.count == 1 else { throw Uso("opção desconhecida: \(texto)") }
            var valor = partes.count > 1 ? partes[1] : ""
            if pedeValor, partes.count == 1 {
                guard let seguinte = resto.next() else { throw Uso("--\(partes[0]) pede um valor") }
                valor = seguinte
            }
            opcoes[partes[0], default: []].append(valor)
        }
        return (args, opcoes)
    }

    private static func registrar(_ r: Registro, _ classes: ArraySlice<String>, reservado: String?) throws {
        if reservado != nil, classes.count > 1 { throw ErroLnln.dados("com --reservado, informe uma classe por vez") }
        for classe in classes { try r.registrar(classe, reservado: reservado) }
    }

    private static func definirHifen(_ r: Registro, _ escolha: String, _ classes: ArraySlice<String>) throws {
        guard let hifen = ["sim": true, "nao": false, "geral": nil][escolha] as Bool?? else { throw Uso("hifen: use sim, nao ou geral") }
        if classes.isEmpty {
            guard let hifen else { throw ErroLnln.dados("o padrão geral precisa ser com ou sem hífen") }
            try r.definirHifen(hifen)
        }
        for classe in classes { try r.definirHifen(hifen, classe: classe) }
    }

    private static func ler(_ caminho: String) throws -> String {
        let bytes = caminho == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf: URL(fileURLWithPath: caminho))
        guard let texto = String(validating: bytes, as: UTF8.self) else { throw ErroLnln.dados("\(caminho) não está em UTF-8") }
        return texto
    }

    /// As linhas do texto. Para o Swift, "\r\n" é um caractere só, e separar por "\n" não o encontraria.
    private static func linhas(_ texto: String) -> [Substring] { texto.split(whereSeparator: \.isNewline) }

    /// A chave do arquivo ou, se não estiver nele, um texto vazio, que será recusado se for preciso sortear.
    private static func chaveDoEnv(_ texto: String) -> String {
        for linha in linhas(texto) {
            let partes = linha.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let nome = partes[0].hasPrefix("export ") ? partes[0].dropFirst(7) : partes[0]
            if partes.count == 2, nome.trimmingCharacters(in: .whitespaces) == Lnln.variavelChave {
                return partes[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
        }
        return ""
    }

    private static func refazer(_ arquivo: String, _ origem: String, _ opcoes: Opcoes) throws {
        func limpar(_ campo: Substring) -> String {
            var c = campo.trimmingCharacters(in: .whitespaces)[...]
            if c.hasPrefix("\"") { c = c.dropFirst() }
            if c.hasSuffix("\"") { c = c.dropLast() }
            return c.trimmingCharacters(in: .whitespaces)
        }
        let codigos = try linhas(ler(origem)).filter { !$0.allSatisfy(\.isWhitespace) }.map { linha in
            let partes = linha.split(separator: ",", omittingEmptySubsequences: false)
            guard partes.count == 2 else {
                throw ErroLnln.dados("\(origem): esperado \"classe,código\" em cada linha; encontrado \(Json.aspas(String(linha)))")
            }
            return (classe: limpar(partes[0]), codigo: limpar(partes[1]))
        }
        if codigos.isEmpty { throw ErroLnln.dados("\(origem) está vazio: não há códigos para refazer o registro") }
        var atuais = [String: String]()
        for texto in opcoes["atual"] ?? [] {
            let partes = texto.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard partes.count == 2 else { throw Uso("--atual: use classe=tipo, por exemplo pedido=Q9") }
            atuais[partes[0]] = partes[1]
        }
        _ = try Registro.refazer(arquivo, codigos: codigos, atuais: atuais, compartilhar: opcoes["compartilhar"] != nil)
    }

    private static func resumir(_ r: Registro) throws -> String {
        let emUso = Set(try r.tipos.flatMap { [$0.tipo] + (try r.anteriores($0.classe)) }).subtracting(Lnln.tiposReservados)
        let unica = try r.tipos.map(\.classe).filter(r.usaTabelaUnica).joined(separator: ", ")
        return "Registro íntegro: \(emUso.count) de \(Lnln.sorteaveis) tipos sorteáveis em uso; classes que usam a tabela única: "
            + "\(unica.isEmpty ? "nenhuma" : unica)."
    }

    private static func descrever(_ r: Registro, _ classe: String) throws -> String {
        let (tipo, antes) = (try r.tipo(classe), try r.anteriores(classe))
        var notas = [String]()
        if Lnln.tiposReservados.contains(tipo) { notas.append("reservado") }
        if try r.usaTabelaUnica(classe) { notas.append("tabela única") }
        if !antes.isEmpty { notas.append("antes: \(antes.joined(separator: ", "))") }
        let extra = notas.isEmpty ? "" : " (\(notas.joined(separator: "; ")))"
        return "\(tipo) \(classe)\(extra) \(r.mostraHifen(classe) ? "com" : "sem") hífen"
    }
}
