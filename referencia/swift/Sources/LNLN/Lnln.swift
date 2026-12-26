// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Crypto
import Foundation

/// LNLN 1.0.2: identificador interno legível por pessoas.
///
///     Lnln.validar("Q9N5-S3F4-V6F3-Z3K5").valido      // true
///     try Lnln.gerar(tipo: "Q9", chave: chave)        // no servidor; grave com UNIQUE
///
/// Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../../../exemplo/loja.swift).
///
/// Num aplicativo, só valide e formate: a chave do projeto nunca pode ir junto com o programa.
///
/// Trabalha com bytes UTF-8, e não com `Character`: para o Swift, "K" é igual ao sinal de kelvin (U+212A), e "A" seguido de um acento
/// separado é um caractere só. Especificação: ../../../../LNLN.md.
public enum Lnln {
    public static let versao = "1.0.2"
    public static let letras = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    public static let digitos = "123456789"
    public static let pesos = [46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202]
    public static let modulo = 233
    /// 26 letras × 9 números.
    public static let pares = 234
    /// 234⁶: combinações dos 12 caracteres sorteados.
    public static let porTipo: Int64 = 164_170_508_913_216
    /// A1 a Z5.
    public static let sorteaveis = 230
    /// Nunca saem do sorteio: só por escolha do programador.
    public static let tiposReservados = ["Z6", "Z7", "Z8", "Z9"]
    public static let variavelChave = "LNLN_CHAVE"

    /// Erros de validação, na ordem em que são conferidos.
    public enum Falha: String, Sendable {
        case tamanhoInvalido = "TAMANHO_INVALIDO"
        case formatoInvalido = "FORMATO_INVALIDO"
        case verificadorInvalido = "VERIFICADOR_INVALIDO"
    }

    public enum Aviso: String, Sendable {
        case tipoDiferente = "TIPO_DIFERENTE"
    }

    /// Resposta de `validar`. `canonico` é vazio se o código for inválido.
    public struct Resultado: Equatable, Sendable {
        public let erro: Falha?
        public let canonico: String
        public let aviso: Aviso?
        public var valido: Bool { erro == nil }

        public init(erro: Falha? = nil, canonico: String = "", aviso: Aviso? = nil) {
            (self.erro, self.canonico, self.aviso) = (erro, canonico, aviso)
        }
    }

    // MARK: - texto

    /// Somente A–Z/0–9, em maiúsculas. Nada de fora do ASCII pode virar letra.
    public static func normalizar(_ valor: String?) -> String { texto(limpar(valor)) }

    /// Forma de exibição, LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave a forma sem hífens.
    public static func formatar(_ valor: String?, hifen: Bool = true) -> String {
        let c = limpar(valor)
        guard hifen, c.count == 16 else { return texto(c) }
        return stride(from: 0, to: 16, by: 4).map { texto(c[$0..<$0 + 4]) }.joined(separator: "-")
    }

    private static func limpar(_ valor: String?) -> [UInt8] {
        (valor ?? "").utf8.compactMap { b in
            switch b {
            case UInt8(ascii: "a")...UInt8(ascii: "z"): b - 32
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): b
            default: nil
            }
        }
    }

    private static func texto(_ bytes: some Collection<UInt8>) -> String { String(decoding: bytes, as: UTF8.self) }

    /// Letra de 1 a 26 ou número de 1 a 9; nil se não for do alfabeto.
    private static func valor(_ b: UInt8) -> Int? {
        switch b {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): Int(b) - 64
        case UInt8(ascii: "1")...UInt8(ascii: "9"): Int(b) - 48
        default: nil
        }
    }

    private static func ehLetra(_ b: UInt8) -> Bool { b >= 65 && valor(b) != nil }

    /// Uma sequência de pares letra-número.
    private static func ehPares(_ bytes: [UInt8]) -> Bool {
        bytes.enumerated().allSatisfy { i, b in valor(b) != nil && ehLetra(b) == (i % 2 == 0) }
    }

    /// Uma letra A–Z e um número 1–9.
    public static func tipoBemFormado(_ tipo: String) -> Bool { tipo.utf8.count == 2 && ehPares(Array(tipo.utf8)) }

    static func exigirTipo(_ tipo: String) throws {
        guard tipoBemFormado(tipo) else { throw ErroLnln.dados("Tipo inválido: use uma letra A–Z e um número 1–9 (ex.: R1)") }
    }

    /// Minúsculas sem acento, números e "_"; as partes, separadas por ponto, começam com letra.
    public static func classeBemFormada(_ classe: String) -> Bool {
        classe.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false).allSatisfy { parte in
            guard let primeiro = parte.first, (97...122).contains(primeiro) else { return false }
            return parte.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: "_") }
        }
    }

    // MARK: - verificador

    /// A=1 … Z=26; os números 1–9 valem o próprio número.
    public static func valorCaractere(_ c: String) throws -> Int {
        guard c.utf8.count == 1, let v = valor(c.utf8.first!) else { throw ErroLnln.dados("Caractere fora do alfabeto LNLN") }
        return v
    }

    /// Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).
    public static func calcularVerificador(_ dados14: String) throws -> String {
        let dados = Array(dados14.utf8)
        guard dados.count == 14 else { throw ErroLnln.dados("São necessários 14 caracteres de dados; recebidos \(dados14.count)") }
        guard dados.allSatisfy({ valor($0) != nil }) else { throw ErroLnln.dados("Caractere fora do alfabeto LNLN") }
        return texto(verificador(dados))
    }

    private static func verificador(_ dados: [UInt8]) -> [UInt8] {
        let soma = zip(pesos, dados).reduce(0) { soma, termo in soma + termo.0 * (valor(termo.1) ?? 0) }
        return par(soma % modulo)
    }

    /// Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).
    private static func par(_ indice: Int) -> [UInt8] { [UInt8(65 + indice / 9), UInt8(49 + indice % 9)] }

    /// Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.
    private static func emPares(_ n: Int64, _ quantos: Int) -> [UInt8] {
        var (resto, saida) = (n, [UInt8]())
        for _ in 0..<quantos {
            saida = par(Int(resto % Int64(pares))) + saida
            resto /= Int64(pares)
        }
        return saida
    }

    /// Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.
    public static func montar(_ dados14: String) throws -> String {
        let par = try calcularVerificador(dados14)
        let dados = Array(dados14.utf8)
        return texto(dados[..<2]) + par + texto(dados[2...])
    }

    private static func montar(_ dados: [UInt8]) -> [UInt8] { dados[..<2] + verificador(dados) + dados[2...] }

    private static func semVerificador(_ canonico: [UInt8]) -> [UInt8] { Array(canonico[..<2] + canonico[4...]) }

    /// Os 14 caracteres de dados (o identificador sem as posições 3 e 4).
    public static func extrairDados(_ valor: String?) throws -> String {
        let c = limpar(valor)
        guard c.count == 16 else { throw ErroLnln.dados("O identificador canônico tem 16 caracteres") }
        return texto(semVerificador(c))
    }

    /// O tipo da entidade (posições 1 e 2).
    public static func extrairTipo(_ valor: String?) -> String { texto(limpar(valor).prefix(2)) }

    // MARK: - validação

    /// Confere na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.
    public static func validar(_ valor: String?) -> Resultado {
        let c = limpar(valor)
        guard c.count == 16 else { return Resultado(erro: .tamanhoInvalido) }
        guard ehPares(c) else { return Resultado(erro: .formatoInvalido) }
        guard montar(semVerificador(c)) == c else { return Resultado(erro: .verificadorInvalido) }
        return Resultado(canonico: texto(c))
    }

    /// Como `validar`, com o aviso `tipoDiferente` se o código não for de nenhum dos tipos esperados.
    ///
    /// O tipo não invalida: quem decide é a busca na tabela da classe. Lança só se um tipo esperado estiver mal escrito.
    public static func validar(_ valor: String?, tiposEsperados: [String]) throws -> Resultado {
        let r = validar(valor)
        guard r.valido else { return r }
        try tiposEsperados.forEach(exigirTipo)
        return Resultado(canonico: r.canonico, aviso: tiposEsperados.contains(extrairTipo(r.canonico)) ? nil : .tipoDiferente)
    }

    // MARK: - chave e geração

    /// Bytes do gerador seguro do sistema operacional.
    private static func sortearBytes(_ quantos: Int) -> [UInt8] {
        var gerador = SystemRandomNumberGenerator()
        return (0..<quantos).map { _ in UInt8.random(in: .min ... .max, using: &gerador) }
    }

    private static func emHex(_ bytes: [UInt8]) -> String {
        let hex = Array("0123456789abcdef".utf8)
        return texto(bytes.flatMap { [hex[Int($0 >> 4)], hex[Int($0 & 15)]] })
    }

    /// Bytes de um texto hexadecimal, ou nil.
    static func deHex(_ valor: String) -> [UInt8]? {
        let algarismos = valor.utf8.compactMap { b -> UInt8? in
            switch b {
            case 48...57: b - 48
            case 65...70: b - 55
            case 97...102: b - 87
            default: nil
            }
        }
        guard algarismos.count == valor.utf8.count, algarismos.count % 2 == 0 else { return nil }
        return stride(from: 0, to: algarismos.count, by: 2).map { algarismos[$0] << 4 | algarismos[$0 + 1] }
    }

    /// Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.
    public static func novaChave() -> String { emHex(sortearBytes(32)) }

    /// HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo `divisor`.
    private static func derivar(_ chave: String?, _ uso: String, _ contexto: String, _ complemento: String, _ divisor: Int64) throws
        -> Int64
    {
        guard let chave, let bytes = deHex(chave), bytes.count == 32 else { throw ErroLnln.chaveInvalida }
        let mensagem = Data("LNLN-\(versao)|\(uso)|\(contexto)|\(complemento)".utf8)
        let resumo = HMAC<SHA256>.authenticationCode(for: mensagem, using: SymmetricKey(data: bytes))
        return resumo.reduce(0) { ($0 * 256 + Int64($1)) % divisor }  // o resto tem até 48 bits: × 256 cabe em 64
    }

    /// Cria um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema.
    ///
    /// `sorteio` serve só para testes: com ele, o resultado é sempre o mesmo. A unicidade NÃO é garantida aqui: use UNIQUE no banco e
    /// tente de novo em caso de colisão (`Registro.emitir`).
    public static func gerar(tipo: String, chave: String?, sorteio: [UInt8]? = nil) throws -> String {
        try exigirTipo(tipo)
        let sorteio = sorteio ?? sortearBytes(16)
        guard sorteio.count == 16 else { throw ErroLnln.dados("O sorteio tem 16 bytes") }
        return texto(montar(Array(tipo.utf8) + emPares(try derivar(chave, "id", tipo, emHex(sorteio), porTipo), 6)))
    }

    /// Tipo de uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra classe, chama
    /// `aoColidir` com ele e repete com a tentativa seguinte. Nunca devolve um reservado.
    public static func sortearTipo(
        classe: String, usados: some Sequence<String>, chave: String?, aoColidir: (String) -> Void = { _ in }
    ) throws -> String {
        guard classeBemFormada(classe) else {
            throw ErroLnln.dados("Nome de classe inválido: \(Json.aspas(classe)). Use minúsculas sem acento (ex.: pedido, vendas.pedido)")
        }
        let ocupados = Set(usados)
        guard !ocupados.isSuperset(of: tiposSorteaveis()) else {
            throw ErroLnln.dados(
                "Registro cheio: os \(sorteaveis) tipos sorteáveis já têm dono. Para continuar, escolha um reservado (Z6 a Z9), "
                    + "que aceita várias classes")
        }
        var tentativa = 0
        while true {
            let tipo = texto(par(Int(try derivar(chave, "tipo", classe, String(tentativa), Int64(sorteaveis)))))
            if !ocupados.contains(tipo) { return tipo }
            aoColidir(tipo)
            tentativa += 1
        }
    }

    /// Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.
    public static func tiposSorteaveis() -> [String] { (0..<sorteaveis).map { texto(par($0)) } }

    // MARK: - forma compacta e correção

    /// Forma compacta para uma coluna BIGINT: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits.
    public static func paraInteiro(_ valor: String?) throws -> Int64 {
        let r = validar(valor)
        if let erro = r.erro { throw ErroLnln.dados("Identificador inválido: \(erro.rawValue)") }
        let dados = semVerificador(Array(r.canonico.utf8))
        var n: Int64 = 0
        for i in stride(from: 0, to: 14, by: 2) {
            let (letra, numero) = (Int64(dados[i]) - 65, Int64(dados[i + 1]) - 49)
            n = n * Int64(pares) + letra * 9 + numero
        }
        return n
    }

    /// Identificador canônico a partir da forma compacta.
    public static func deInteiro(_ n: Int64) throws -> String {
        guard (0..<Int64(pares) * porTipo).contains(n) else { throw ErroLnln.dados("Inteiro fora do intervalo do LNLN") }
        return texto(montar(emPares(n, 7)))
    }

    /// Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e nunca corrija
    /// automaticamente.
    public static func candidatosCorrecao(_ valor: String?) -> [String] {
        let c = limpar(valor)
        guard validar(valor).erro == .verificadorInvalido else { return [] }
        return c.indices.flatMap { i in
            (i % 2 == 0 ? letras : digitos).utf8.compactMap { b in
                var tentativa = c
                tentativa[i] = b
                return montar(semVerificador(tentativa)) == tentativa ? texto(tentativa) : nil
            }
        }
    }
}

/// Todo erro do LNLN. Nenhuma mensagem mostra a chave.
public enum ErroLnln: Error, Equatable, CustomStringConvertible, LocalizedError {
    /// Argumento ou arquivo recusado; o texto diz o motivo.
    case dados(String)
    /// Chave ausente ou sem 64 dígitos hexadecimais.
    case chaveInvalida
    /// O registro tem conflito; a lista traz todos.
    case registroInvalido([Problema])
    /// O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.
    case registroAusente(String)
    case registroExistente(String)
    /// Outro processo está registrando, ou a trava foi abandonada.
    case registroOcupado(trava: String)
    case classeNaoRegistrada(String)
    /// `Registro.refazer` depende de decisões do programador.
    case faltaDecidir([String])
    /// 5 códigos seguidos já existiam.
    case colisoesSeguidas(classe: String)

    public var description: String {
        switch self {
        case .dados(let motivo): motivo
        case .chaveInvalida: "Defina \(Lnln.variavelChave) com 64 dígitos hexadecimais. Crie uma com: swift run registro chave"
        case .registroInvalido(let problemas): problemas.map { "\($0.erro): \($0.detalhe)" }.joined(separator: "; ")
        case .registroAusente(let caminho):
            "Registro não encontrado: \(caminho). Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos códigos "
                + "já gravados (refazer). Se o projeto está começando agora, crie um (novo)."
        case .registroExistente(let caminho): "O registro já existe: \(caminho). Nada foi alterado."
        case .registroOcupado(let trava): "Outro processo está registrando tipos. Se não houver nenhum, apague \(trava)"
        case .classeNaoRegistrada(let classe): "Classe não registrada: \(Json.aspas(classe))"
        case .faltaDecidir(let duvidas): "Falta decidir. \(duvidas.joined(separator: "; "))"
        case .colisoesSeguidas(let classe): "5 códigos seguidos de \(classe) já existiam. Verifique o gerador e o banco."
        }
    }

    public var errorDescription: String? { description }
}
