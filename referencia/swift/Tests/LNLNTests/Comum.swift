// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import LNLN

let vetores = try! Json(
    lendo: Data(contentsOf: URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../../vetores-teste.json").standardized))
let chave = vetores.texto("chave_de_teste")

extension Json {
    var lista: [Json] { if case .lista(let l) = self { l } else { [] } }
    var texto: String? { if case .texto(let t) = self { t } else { nil } }

    func campo(_ nome: String) -> Json { self[nome] ?? .nulo }
    func casos(_ nome: String) -> [Json] {
        let l = campo(nome).lista
        precondition(!l.isEmpty, "sem casos em \(nome)")
        return l
    }
    func texto(_ nome: String) -> String { campo(nome).texto! }
    /// O campo pode ser um texto ou uma lista deles.
    func textos(_ nome: String) -> [String] { campo(nome).texto.map { [$0] } ?? campo(nome).lista.compactMap(\.texto) }
}

extension Array {
    /// Uma cópia com outro valor na posição i.
    func trocando(_ i: Int, por valor: Element) -> [Element] {
        var copia = self
        copia[i] = valor
        return copia
    }
}

func texto(_ bytes: [UInt8]) -> String { String(decoding: bytes, as: UTF8.self) }

/// Confere que é recusado com um erro do LNLN que tenha esses trechos na mensagem.
func recusa(_ trechos: String..., em local: SourceLocation = #_sourceLocation, _ acao: () throws -> Any) {
    do {
        let valor = try acao()
        Issue.record("aceitou: \(valor)", sourceLocation: local)
    } catch let erro as ErroLnln {
        for t in trechos { #expect("\(erro)".contains(t), "\(erro)", sourceLocation: local) }
    } catch {
        Issue.record("outro erro: \(error)", sourceLocation: local)
    }
}
