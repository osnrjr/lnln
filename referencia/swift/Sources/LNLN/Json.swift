// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

/// JSON mínimo para o registro de tipos. O leitor do Foundation perde a ordem dos campos e, no Linux, confunde `true` com 1.
public enum Json: Equatable, Sendable {
    public struct Campo: Equatable, Sendable {
        public var nome: String
        public var valor: Json

        public init(_ nome: String, _ valor: Json) { (self.nome, self.valor) = (nome, valor) }
    }

    /// Na ordem do texto. De um nome repetido, vale o último valor.
    case objeto([Campo])
    case lista([Json])
    case texto(String)
    /// Como está no texto, para não perder exatidão.
    case numero(String)
    case logico(Bool)
    case nulo

    /// Valor de um campo; nil se não for objeto ou não houver o campo.
    public subscript(nome: String) -> Json? {
        guard case .objeto(let campos) = self else { return nil }
        return campos.first { $0.nome == nome }?.valor
    }

    /// O texto entre aspas, com os escapes do JSON.
    public static func aspas(_ valor: String) -> String { Json.texto(valor).escrito }

    /// JSON numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.
    public var escrito: String {
        switch self {
        case .objeto(let campos): "{" + campos.map { "\(Json.aspas($0.nome)): \($0.valor.escrito)" }.joined(separator: ", ") + "}"
        case .lista(let itens): "[" + itens.map(\.escrito).joined(separator: ", ") + "]"
        case .texto(let valor): "\"" + valor.unicodeScalars.map(Json.escapar).joined() + "\""
        case .numero(let valor): valor
        case .logico(let valor): String(valor)
        case .nulo: "null"
        }
    }

    private static func escapar(_ c: Unicode.Scalar) -> String {
        switch c {
        case "\"": "\\\""
        case "\\": "\\\\"
        case "\u{08}": "\\b"
        case "\u{0C}": "\\f"
        case "\n": "\\n"
        case "\r": "\\r"
        case "\t": "\\t"
        case ..<" ": "\\u00" + (c.value < 16 ? "0" : "") + String(c.value, radix: 16)
        default: String(c)
        }
    }

    /// Lança `ErroLnln.dados` se não for JSON.
    public init(lendo bytes: some Sequence<UInt8>) throws {
        var leitor = Leitor(bytes: Array(bytes))
        self = try leitor.valor(nivel: 0)
        leitor.espacos()
        if leitor.pos != leitor.bytes.count { throw leitor.erro }
    }
}

private struct Leitor {
    let bytes: [UInt8]
    var pos = 0

    var erro: ErroLnln { .dados("JSON inválido na posição \(pos)") }
    var atual: UInt8? { pos < bytes.count ? bytes[pos] : nil }

    mutating func espacos() {
        while let b = atual, [0x20, 0x09, 0x0A, 0x0D].contains(b) { pos += 1 }
    }

    /// Consome o caractere se for o próximo, depois dos espaços.
    mutating func aceita(_ c: Unicode.Scalar) -> Bool {
        espacos()
        guard atual == UInt8(ascii: c) else { return false }
        pos += 1
        return true
    }

    mutating func exige(_ c: Unicode.Scalar) throws {
        if !aceita(c) { throw erro }
    }

    mutating func valor(nivel: Int) throws -> Json {
        if nivel > 64 { throw erro }
        if aceita("{") { return .objeto(try campos(nivel: nivel)) }
        if aceita("[") {
            var itens = [Json]()
            if aceita("]") { return .lista(itens) }
            repeat { itens.append(try valor(nivel: nivel + 1)) } while aceita(",")
            try exige("]")
            return .lista(itens)
        }
        if aceita("\"") { return .texto(try cadeia()) }
        for (palavra, valor) in [("true", Json.logico(true)), ("false", .logico(false)), ("null", .nulo)]
        where bytes[pos...].starts(with: palavra.utf8) {
            pos += palavra.utf8.count
            return valor
        }
        return .numero(try numero())
    }

    private mutating func campos(nivel: Int) throws -> [Json.Campo] {
        var campos = [Json.Campo]()
        if aceita("}") { return campos }
        repeat {
            try exige("\"")
            let nome = try cadeia()
            try exige(":")
            let campo = Json.Campo(nome, try valor(nivel: nivel + 1))
            if let i = campos.firstIndex(where: { $0.nome == nome }) { campos[i] = campo } else { campos.append(campo) }
        } while aceita(",")
        try exige("}")
        return campos
    }

    private mutating func algarismos() throws {
        let inicio = pos
        while let b = atual, (48...57).contains(b) { pos += 1 }
        if pos == inicio { throw erro }
    }

    private mutating func numero() throws -> String {
        let inicio = pos
        if atual == UInt8(ascii: "-") { pos += 1 }
        if atual == UInt8(ascii: "0") { pos += 1 } else { try algarismos() }
        if atual == UInt8(ascii: ".") {
            pos += 1
            try algarismos()
        }
        if atual == UInt8(ascii: "e") || atual == UInt8(ascii: "E") {
            pos += 1
            if atual == UInt8(ascii: "+") || atual == UInt8(ascii: "-") { pos += 1 }
            try algarismos()
        }
        return String(decoding: bytes[inicio..<pos], as: UTF8.self)
    }

    private mutating func cadeia() throws -> String {
        var saida = [UInt8]()
        while let b = atual {
            pos += 1
            switch b {
            case UInt8(ascii: "\""):
                guard let texto = String(validating: saida, as: UTF8.self) else { throw erro }
                return texto
            case UInt8(ascii: "\\"): saida += String(try escape()).utf8
            case ..<0x20: throw erro
            default: saida.append(b)
            }
        }
        throw erro
    }

    private mutating func escape() throws -> Unicode.Scalar {
        guard let b = atual else { throw erro }
        pos += 1
        switch Unicode.Scalar(b) {
        case "\"", "\\", "/": return Unicode.Scalar(b)
        case "b": return "\u{08}"
        case "f": return "\u{0C}"
        case "n": return "\n"
        case "r": return "\r"
        case "t": return "\t"
        case "u": break
        default: throw erro
        }
        let alto = try unidade()
        if let c = Unicode.Scalar(alto) { return c }
        // par substituto: a segunda metade é obrigatória
        guard alto < 0xDC00, bytes[pos...].starts(with: "\\u".utf8) else { throw erro }
        pos += 2
        let baixo = try unidade()
        guard (0xDC00...0xDFFF).contains(baixo), let c = Unicode.Scalar(0x10000 + (alto - 0xD800) << 10 + (baixo - 0xDC00)) else {
            throw erro
        }
        return c
    }

    private mutating func unidade() throws -> UInt32 {
        guard pos + 4 <= bytes.count, let par = Lnln.deHex(String(decoding: bytes[pos..<pos + 4], as: UTF8.self)) else { throw erro }
        pos += 4
        return UInt32(par[0]) << 8 | UInt32(par[1])
    }
}
