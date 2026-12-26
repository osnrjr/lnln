// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
//
// O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta. `usuario` vem sempre da sessão, no
// servidor, e nunca do que a pessoa enviou. Num aplicativo, esta parte também fica no servidor: o que está no aparelho pode ser alterado
// por quem o usa.

import Foundation
import LNLN
import SwiftToolchainCSQLite

let tipoPedido = "Q9"  // num projeto, vem do tipos.json
let maximo = 10  // falhas por minuto e por usuário; ajuste ao uso real
let janela = 60.0

/// Num sistema web: resposta 429.
struct MuitasTentativas: Error {}
struct ColisoesSeguidas: Error {}

/// Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes.
///
/// `gerar` sorteia o código: num projeto, `{ try Lnln.gerar(tipo: tipoPedido, chave: chave) }`.
func criarPedido(_ bd: Banco, usuario: String, descricao: String, gerar: () throws -> String) throws -> (uuid: String, codigo: String) {
    for _ in 0..<5 {
        let (uuid, codigo) = (UUID().uuidString.lowercased(), try gerar())  // UUID() é v4
        do {
            try bd.executar("INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)", uuid, codigo, usuario, descricao)
            return (uuid, codigo)
        } catch let erro as ErroDoBanco where erro.repetido {
            continue  // sorteia outro; qualquer outro erro segue adiante
        }
    }
    throw ColisoesSeguidas()  // verifique o gerador e o banco
}

// MARK: - rotas: UUID e dono

func ver(_ bd: Banco, usuario: String, uuid: String) throws -> String? {
    try bd.consultar("SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario).first?[0]
}

func alterar(_ bd: Banco, usuario: String, uuid: String, descricao: String) throws -> Bool {
    try bd.executar("UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?", descricao, uuid, usuario) == 1
}

func excluir(_ bd: Banco, usuario: String, uuid: String) throws -> Bool {
    try bd.executar("DELETE FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario) == 1
}

/// NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.
func verERRADO(_ bd: Banco, usuario: String, uuid: String) throws -> String? {
    try bd.consultar("SELECT descricao FROM pedido WHERE uuid = ?", uuid).first?[0]
}

// MARK: - busca: LNLN e dono

/// UUID do pedido, para abrir a página, ou nil. Código inválido, inexistente ou de outra pessoa dão a MESMA resposta; só o registro
/// interno os distingue.
func buscar(_ bd: Banco, usuario: String, digitado: String?, origem: String) throws -> String? {
    let agora = Date().timeIntervalSince1970
    let falhas = try bd.consultar("SELECT quando FROM evento WHERE usuario = ? AND quando > ?", usuario, agora - janela).count
    if falhas >= maximo { throw MuitasTentativas() }
    let r = Lnln.validar(digitado)
    var evento = r.erro?.rawValue
    if r.valido {
        if let achado = try bd.consultar("SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?", r.canonico, usuario).first {
            return achado[0]
        }
        let existe = try !bd.consultar("SELECT 1 FROM pedido WHERE id_interno = ?", r.canonico).isEmpty
        evento = existe ? "SEM_PERMISSAO" : "INEXISTENTE"
    }
    // sem o código
    try bd.executar("INSERT INTO evento VALUES (?, ?, ?, ?, ?)", agora, usuario, origem, "busca de pedido", evento ?? "")
    return nil
}

// MARK: - acesso ao SQLite, só o necessário para o exemplo

struct ErroDoBanco: Error {
    let codigo: Int32
    let mensagem: String
    var repetido: Bool { codigo == 2067 }  // SQLITE_CONSTRAINT_UNIQUE
}

/// Banco em memória. Os valores vão sempre à parte (?), nunca dentro do texto SQL.
final class Banco {
    private var bd: OpaquePointer?

    init(esquema: String) throws {
        guard sqlite3_open(":memory:", &bd) == SQLITE_OK, sqlite3_exec(bd, esquema, nil, nil, nil) == SQLITE_OK else { throw erro }
    }

    deinit { sqlite3_close(bd) }

    private var erro: ErroDoBanco { ErroDoBanco(codigo: sqlite3_extended_errcode(bd), mensagem: String(cString: sqlite3_errmsg(bd))) }

    /// Quantas linhas mudaram.
    @discardableResult
    func executar(_ sql: String, _ valores: any Sendable...) throws -> Int {
        _ = try rodar(sql, valores)
        return Int(sqlite3_changes(bd))
    }

    /// As linhas, com as colunas em texto.
    func consultar(_ sql: String, _ valores: any Sendable...) throws -> [[String]] { try rodar(sql, valores) }

    private func rodar(_ sql: String, _ valores: [any Sendable]) throws -> [[String]] {
        var comando: OpaquePointer?
        guard sqlite3_prepare_v2(bd, sql, -1, &comando, nil) == SQLITE_OK else { throw erro }
        defer { sqlite3_finalize(comando) }
        let copiar = unsafeBitCast(-1, to: sqlite3_destructor_type.self)  // SQLITE_TRANSIENT
        for (i, valor) in valores.enumerated() {
            let resposta =
                if let numero = valor as? Double {
                    sqlite3_bind_double(comando, Int32(i + 1), numero)
                } else {
                    sqlite3_bind_text(comando, Int32(i + 1), "\(valor)", -1, copiar)
                }
            guard resposta == SQLITE_OK else { throw erro }
        }
        var linhas = [[String]]()
        while true {
            switch sqlite3_step(comando) {
            case SQLITE_ROW:
                linhas.append(
                    (0..<sqlite3_column_count(comando)).map { sqlite3_column_text(comando, $0).map { String(cString: $0) } ?? "" })
            case SQLITE_DONE: return linhas
            default: throw erro
            }
        }
    }
}
