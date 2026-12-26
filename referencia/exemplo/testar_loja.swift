// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Teste com dois usuários (especificação, seção 10.6).  Rodar:  swift test

import Foundation
import LNLN
import Testing

@testable import Loja

let rede = "198.51.100.7"
let pasta = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

/// Cada teste recebe um banco novo, com um pedido de Bruno.
@Suite struct DoisUsuarios {
    let bd: Banco
    let chave: String
    let uuid: String
    let codigo: String

    init() throws {
        let vetores = try Json(lendo: Data(contentsOf: pasta.appendingPathComponent("../../vetores-teste.json").standardized))
        guard case .texto(let chave) = vetores["chave_de_teste"] else { fatalError("vetores sem chave") }
        self.chave = chave
        bd = try Banco(esquema: String(contentsOf: pasta.appendingPathComponent("esquema.sql"), encoding: .utf8))
        (uuid, codigo) = try criarPedido(bd, usuario: "bruno", descricao: "pedido de Bruno") {
            try Lnln.gerar(tipo: tipoPedido, chave: chave)
        }
    }

    func sortear() throws -> String { try Lnln.gerar(tipo: tipoPedido, chave: chave) }

    @Test("Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros")
    func anaNaoVe() throws {
        #expect(try buscar(bd, usuario: "ana", digitado: codigo, origem: rede) == nil)
        #expect(try ver(bd, usuario: "ana", uuid: uuid) == nil)
        #expect(try !alterar(bd, usuario: "ana", uuid: uuid, descricao: "trocado"))
        #expect(try !excluir(bd, usuario: "ana", uuid: uuid))
        #expect(try ver(bd, usuario: "bruno", uuid: uuid) == "pedido de Bruno")
    }

    @Test("Bruno consegue tudo: a recusa a Ana veio da permissão")
    func brunoConsegue() throws {
        #expect(try buscar(bd, usuario: "bruno", digitado: codigo.lowercased(), origem: "203.0.113.9") == uuid)
        #expect(try alterar(bd, usuario: "bruno", uuid: uuid, descricao: "novo"))
        #expect(try ver(bd, usuario: "bruno", uuid: uuid) == "novo")
        #expect(try excluir(bd, usuario: "bruno", uuid: uuid))
    }

    @Test("sem o dono na consulta, nem o UUID protege")
    func consultaErrada() throws {
        #expect(Array(uuid)[14] == "4")  // UUID v4
        #expect(try verERRADO(bd, usuario: "ana", uuid: uuid) == "pedido de Bruno")  // IDOR
    }

    @Test("mesma resposta para quem pergunta, registros diferentes para quem observa")
    func mesmaResposta() throws {
        let errado = String(codigo.dropLast()) + (codigo.hasSuffix("1") ? "2" : "1")
        for digitado in [codigo, try sortear(), errado, "abc"] {
            #expect(try buscar(bd, usuario: "ana", digitado: digitado, origem: rede) == nil)
        }
        let linhas = try bd.consultar("SELECT * FROM evento ORDER BY rowid")
        #expect(linhas.map { $0[4] } == ["SEM_PERMISSAO", "INEXISTENTE", "VERIFICADOR_INVALIDO", "TAMANHO_INVALIDO"])
        #expect(!linhas.joined().joined(separator: " ").contains(codigo))
    }

    @Test("limite por usuário: Ana é barrada, e Bruno, na mesma rede, não")
    func limitePorUsuario() throws {
        for _ in 0..<maximo { _ = try buscar(bd, usuario: "ana", digitado: sortear(), origem: rede) }
        #expect(throws: MuitasTentativas.self) { try buscar(bd, usuario: "ana", digitado: codigo, origem: rede) }
        #expect(try buscar(bd, usuario: "bruno", digitado: codigo, origem: rede) == uuid)
    }

    @Test("código repetido pede outro sorteio; código inválido, não")
    func codigoRepetido() throws {
        let outro = try sortear()
        var sorteios = [codigo, outro]
        #expect(try criarPedido(bd, usuario: "ana", descricao: "x") { sorteios.removeFirst() }.codigo == outro)
        var vezes = 0
        #expect {
            try criarPedido(bd, usuario: "ana", descricao: "x") {
                vezes += 1
                return "A1A1A1A1A1A1A1A1"
            }
        } throws: { ($0 as? ErroDoBanco)?.mensagem.contains("CHECK") == true }
        #expect(vezes == 1)
    }
}
