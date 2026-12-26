// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Responde às entradas de ../../../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.

import Foundation
import LNLN

func texto(_ valor: Json) -> String? { if case .texto(let t) = valor { t } else { nil } }

func textos(_ valor: Json) -> [String] {
    if case .lista(let lista) = valor { lista.compactMap(texto) } else { texto(valor).map { [$0] } ?? [] }
}

func campos(_ r: Lnln.Resultado) -> Json {
    .lista([
        .logico(r.valido), r.erro.map { .texto($0.rawValue) } ?? .nulo, .texto(r.canonico), r.aviso.map { .texto($0.rawValue) } ?? .nulo,
    ])
}

func inteiro(_ valor: Json) throws -> Int64 {
    guard let n = texto(valor).flatMap({ Int64($0) }) else { throw ErroLnln.dados("Fora de 64 bits") }
    return n
}

func bytes(_ hex: String) -> [UInt8] {
    let h = Array(hex)
    return stride(from: 0, to: h.count - 1, by: 2).map { UInt8(String(h[$0...$0 + 1]), radix: 16) ?? 0 }
}

func responder(_ operacao: String, _ a: [Json]) throws -> Json {
    let codigo = a.first.flatMap(texto)
    switch operacao {
    case "normalizar": return .texto(Lnln.normalizar(codigo))
    case "formatar": return .texto(Lnln.formatar(codigo, hifen: a.count < 2 || a[1] == .logico(true)))
    case "validar": return campos(Lnln.validar(codigo))
    case "validar_com_tipo": return campos(try Lnln.validar(codigo, tiposEsperados: textos(a[1])))
    case "extrair_tipo": return .texto(Lnln.extrairTipo(codigo))
    case "extrair_dados": return .texto(try Lnln.extrairDados(codigo))
    case "para_inteiro": return .texto(String(try Lnln.paraInteiro(codigo)))
    case "de_inteiro": return .texto(try Lnln.deInteiro(inteiro(a[0])))
    case "candidatos_correcao": return .lista(Lnln.candidatosCorrecao(codigo).map(Json.texto))
    case "gerar": return .texto(try Lnln.gerar(tipo: codigo ?? "", chave: texto(a[1]), sorteio: bytes(texto(a[2]) ?? "")))
    case "sortear_tipo":
        var avisos = [Json]()
        let tipo = try Lnln.sortearTipo(classe: codigo ?? "", usados: textos(a[1]), chave: texto(a[2])) { avisos.append(.texto($0)) }
        return .lista([.texto(tipo), .lista(avisos)])
    case "conferir_registro": return .lista(Registro.conferir(a[0]).map { .texto($0.erro) })
    case "tipos_sorteaveis": return .lista(Lnln.tiposSorteaveis().map(Json.texto))
    default: fatalError("Operação desconhecida: \(operacao)")
    }
}

guard case .objeto(let entrada) = try Json(lendo: FileHandle.standardInput.readDataToEndOfFile()) else { fatalError("Esperado um objeto") }
let saida = entrada.map { operacao in
    guard case .lista(let casos) = operacao.valor else { fatalError("Esperada uma lista") }
    let respostas = casos.map { caso -> Json in
        guard case .lista(let argumentos) = caso else { fatalError("Esperada uma lista") }
        do { return try responder(operacao.nome, argumentos) } catch { return .texto("ERRO") }
    }
    return Json.Campo(operacao.nome, .lista(respostas))
}
print(Json.objeto(saida).escrito)
