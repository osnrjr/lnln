// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Testes do motor, os mesmos de ../../../python/test_lnln.py.  Rodar:  swift test

import Testing

@testable import LNLN

@Suite struct Motor {
    @Test func constantesNormativas() {
        #expect(vetores.texto("versao_especificacao") == Lnln.versao)
        #expect(vetores.campo("pesos") == .lista(Lnln.pesos.map { .numero("\($0)") }))
        #expect(vetores.campo("modulo") == .numero("\(Lnln.modulo)"))
        #expect(vetores.textos("tipos_reservados") == Lnln.tiposReservados)
    }

    @Test func vetoresValidos() throws {
        for v in vetores.casos("validos") {
            let (canonico, formatado) = (v.texto("canonico"), v.texto("formatado"))
            #expect(try Lnln.montar(v.texto("dados_14")) == canonico)
            #expect(Lnln.formatar(canonico) == formatado)
            #expect(Lnln.extrairTipo(formatado) == v.texto("tipo"))
            #expect(try Lnln.extrairDados(formatado) == v.texto("dados_14"))
            #expect(Lnln.validar(formatado) == Lnln.Resultado(canonico: canonico))
            #expect(try String(Lnln.paraInteiro(formatado)) == v.texto("inteiro"))
            #expect(try Lnln.deInteiro(#require(Int64(v.texto("inteiro")))) == canonico)
        }
        recusa { try Lnln.paraInteiro("X") }
        for n in [-1, Int64(Lnln.pares) * Lnln.porTipo, .max] { recusa { try Lnln.deInteiro(n) } }
        #expect(try Lnln.valorCaractere("Z") == 26)
        for c in ["0", "a", "", "\u{212A}"] { recusa { try Lnln.valorCaractere(c) } }
    }

    @Test func vetoresInvalidos() {
        for v in vetores.casos("invalidos") {
            #expect(Lnln.validar(v["entrada"]?.texto).erro?.rawValue == v.texto("erro"))
        }
        #expect(Lnln.validar(nil).erro == .tamanhoInvalido)
    }

    @Test func normalizacaoETipoEsperado() throws {
        for v in vetores.casos("normalizacao") { #expect(Lnln.validar(v.texto("entrada")).canonico == v.texto("canonico")) }
        // letras de fora do ASCII nunca viram I, S nem K; um acento separado sai e deixa a letra
        #expect(Lnln.normalizar("i1-\u{131}\u{130}\u{17F}\u{212A}\u{DF}") == "I1")
        #expect(Lnln.normalizar("a\u{301}1\r\nb2") == "A1B2")
        for v in vetores.casos("tipo_esperado") {
            let r = try Lnln.validar(v.texto("entrada"), tiposEsperados: v.textos("tipo_esperado"))
            #expect(r.valido && r.aviso?.rawValue == v["aviso"]?.texto)
        }
        for tipo in ["", "q9", "Q9\n", "\u{212A}9"] {
            recusa { try Lnln.validar(vetores.casos("validos")[0].texto("canonico"), tiposEsperados: [tipo]) }
        }
    }

    @Test func todaTrocaETodaTransposicaoSaoDetectadas() {
        for v in vetores.casos("validos") {
            let s = Array(v.texto("canonico").utf8)
            for i in 0..<16 {
                for b in (Lnln.letras + Lnln.digitos + "0").utf8 where b != s[i] {
                    #expect(!Lnln.validar(texto(s.trocando(i, por: b))).valido, "\(texto(s)): troca na posição \(i + 1)")
                }
                for j in i..<16 {
                    let trocado = s.trocando(i, por: s[j]).trocando(j, por: s[i])
                    #expect(Lnln.validar(texto(trocado)).valido == (trocado == s), "\(texto(s)): transposição \(i + 1)-\(j + 1)")
                }
            }
        }
    }

    @Test func derivacaoDaChave() throws {
        for v in vetores.casos("derivacao_tipo") {
            #expect(try Lnln.sortearTipo(classe: v.texto("classe"), usados: v.textos("usados"), chave: chave) == v.texto("tipo"))
        }
        let outra = vetores.campo("derivacao_tipo_outra_chave")
        for v in outra.casos("tipos") {
            #expect(try Lnln.sortearTipo(classe: v.texto("classe"), usados: [], chave: outra.texto("chave")) == v.texto("tipo"))
        }
        for v in vetores.casos("derivacao_id") {
            let sorteio = Lnln.deHex(v.texto("sorteio_hex"))
            #expect(try Lnln.gerar(tipo: v.texto("tipo"), chave: chave, sorteio: sorteio) == v.texto("canonico"))
        }
        let todos = Lnln.tiposSorteaveis()
        #expect(Set(todos).subtracting(Lnln.tiposReservados).count == 230)
        recusa("cheio") { try Lnln.sortearTipo(classe: "pedido", usados: todos, chave: chave) }
        #expect(try Lnln.sortearTipo(classe: "pedido", usados: todos.dropFirst(), chave: chave) == "A1")
    }

    @Test func geracao() throws {
        let codigos = try Set((0..<300).map { _ in try Lnln.gerar(tipo: "R1", chave: chave) })
        #expect(codigos.count == 300)
        for codigo in codigos { #expect(try Lnln.validar(codigo, tiposEsperados: ["R1"]) == Lnln.Resultado(canonico: codigo)) }
        for tipo in ["R0", "1R", "r1", "R", "R11", "11", "", "R1\n"] { recusa { try Lnln.gerar(tipo: tipo, chave: chave) } }
        for sorteio in [[], [UInt8](repeating: 0, count: 15)] { recusa { try Lnln.gerar(tipo: "R1", chave: chave, sorteio: sorteio) } }
    }

    @Test func chaveObrigatoriaENuncaExibida() {
        let quase = String(chave.dropFirst()) + "g"
        let ruins: [String?] = [nil, "", "abc", String(chave.dropFirst()), quase, chave + "\n"]
        for ruim in ruins {
            #expect { try Lnln.gerar(tipo: "R1", chave: ruim) } throws: { erro in
                erro as? ErroLnln == .chaveInvalida && !"\(erro) \(erro.localizedDescription)".contains(quase.prefix(8))
            }
        }
        #expect(Lnln.novaChave().utf8.count == 64 && Lnln.deHex(Lnln.novaChave()) != nil)
        #expect(Lnln.novaChave() != Lnln.novaChave())
    }

    @Test func candidatosDeCorrecao() {
        let certo = vetores.casos("validos")[0].texto("canonico")
        #expect(Lnln.candidatosCorrecao(certo.dropLast() + (certo.hasSuffix("1") ? "2" : "1")).contains(certo))
        #expect(Lnln.candidatosCorrecao(certo).isEmpty)
    }

    @Test func leitorDeJson() throws {
        for certo in [#"{"b": [1, -2.5e3, true, false, null], "a": {"x": "\"\\\n\u0001é"}}"#, "[]", "{}", #""""#] {
            #expect(try Json(lendo: certo.utf8).escrito == certo)
        }
        #expect(try Json(lendo: #" "\u00e9\/\ud83d\ude00" "#.utf8) == .texto("é/😀"))
        #expect(try Json(lendo: #"{"a": 1, "b": 2, "a": 3}"#.utf8).escrito == #"{"a": 3, "b": 2}"#)
        #expect(try Json(lendo: "[true, 1]".utf8) == .lista([.logico(true), .numero("1")]))
        let ruins = [
            "", "{", "[1,]", "{\"a\" 1}", "{a: 1}", "01", "1.", "+1", "tru", "[] x", "\"\n\"", "\"\\x\"", "\"\\u12g4\"", "\"\\ud800\"",
            "\"\\ud800\\u0041\"", "\"\\udc00\"", "\"a", String(repeating: "[", count: 100_000),
        ]
        for ruim in ruins { recusa("JSON inválido") { try Json(lendo: ruim.utf8) } }
        recusa("JSON inválido") { try Json(lendo: [0x22, 0xFF, 0x22]) }
    }
}
