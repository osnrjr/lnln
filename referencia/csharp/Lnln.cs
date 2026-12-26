// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace LnlnId;

/// <summary>A chave não foi definida ou não tem 64 dígitos hexadecimais.</summary>
public sealed class ChaveInvalidaException(string mensagem) : ArgumentException(mensagem);

/// <summary>Erro e Aviso são null quando não há; Canonico é vazio se o código for inválido.</summary>
public sealed record Resultado(bool Valido, string? Erro, string Canonico, string? Aviso);

/// <summary>
/// LNLN 1.0.2: identificador interno legível por pessoas. Formato, chave, geração e validação.
/// <code>
///   var r = Lnln.Validar("Q9N5-S3F4-V6F3-Z3K5");   // r.Valido, r.Erro, r.Canonico, r.Aviso
///   var codigo = Lnln.Gerar("Q9");                 // com LNLN_CHAVE no ambiente; grave com UNIQUE
/// </code>
/// Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../exemplo/Loja.cs).
/// Requer .NET 8 ou mais novo, sem dependências. Especificação: ../../LNLN.md.
/// </summary>
public static class Lnln
{
    public const string Versao = "1.0.2";
    public const string Letras = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    public const string Digitos = "123456789";
    public const string Mascara = "LNLN-LNLN-LNLN-LNLN";
    public const int Pares = 234;                         // 26 letras × 9 números
    public const long PorTipo = 164_170_508_913_216;      // 234^6: combinações dos 12 caracteres sorteados
    public const int Modulo = 233;
    public const int Sorteaveis = 230;                    // A1 a Z5
    public const string VariavelChave = "LNLN_CHAVE";
    public static readonly IReadOnlyList<int> Pesos = Array.AsReadOnly([46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202]);
    /// <summary>Nunca saem do sorteio: só por escolha do programador.</summary>
    public static readonly IReadOnlyList<string> TiposReservados = Array.AsReadOnly(["Z6", "Z7", "Z8", "Z9"]);

    public const string TamanhoInvalido = "TAMANHO_INVALIDO";
    public const string FormatoInvalido = "FORMATO_INVALIDO";
    public const string VerificadorInvalido = "VERIFICADOR_INVALIDO";
    public const string TipoDiferente = "TIPO_DIFERENTE";

    // \z, e não $: em .NET, $ também aceita uma quebra de linha no fim.
    public static readonly Regex Canonica = new(@"^(?:[A-Z][1-9]){8}\z", RegexOptions.CultureInvariant);
    internal static readonly Regex Classe = new(@"^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*\z", RegexOptions.CultureInvariant);
    internal static readonly Regex Tipo = new(@"^[A-Z][1-9]\z", RegexOptions.CultureInvariant);
    private static readonly Regex Chave = new(@"^[0-9a-fA-F]{64}\z", RegexOptions.CultureInvariant);

    /// <summary>
    /// Somente A–Z/0–9, em maiúsculas (remove hífens, espaços e qualquer outro caractere). A remoção vem antes da conversão,
    /// para que caracteres de fora do ASCII nunca virem letras; e Invariant, porque em turco "i" não vira "I".
    /// </summary>
    public static string Normalizar(string? valor) =>
        string.Concat((valor ?? "").Where(char.IsAsciiLetterOrDigit)).ToUpperInvariant();

    /// <summary>Forma de exibição ou, com <paramref name="hifen"/> falso, os 16 caracteres seguidos. Só para mostrar.</summary>
    public static string Formatar(string? valor, bool hifen = true)
    {
        var c = Normalizar(valor);
        return hifen && c.Length == 16 ? $"{c[..4]}-{c[4..8]}-{c[8..12]}-{c[12..]}" : c;
    }

    /// <summary>A=1 … Z=26; os números 1–9 valem o próprio número.</summary>
    public static int ValorCaractere(char c) => c switch
    {
        >= 'A' and <= 'Z' => c - 64,
        >= '1' and <= '9' => c - 48,
        _ => throw new ArgumentException("Caractere fora do alfabeto LNLN."),
    };

    /// <summary>Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).</summary>
    public static string CalcularVerificador(string dados14)
    {
        if (dados14.Length != 14)
            throw new ArgumentException($"São necessários 14 caracteres de dados; recebidos {dados14.Length}.");
        return Par(dados14.Select((c, i) => Pesos[i] * ValorCaractere(c)).Sum() % Modulo);
    }

    /// <summary>Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).</summary>
    private static string Par(int indice) => $"{Letras[indice / 9]}{Digitos[indice % 9]}";

    /// <summary>Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.</summary>
    private static string EmPares(long n, int quantos)
    {
        var saida = "";
        for (var i = 0; i < quantos; i++, n /= Pares)
            saida = Par((int)(n % Pares)) + saida;
        return saida;
    }

    /// <summary>Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.</summary>
    public static string Montar(string dados14)
    {
        var verificador = CalcularVerificador(dados14);
        return dados14[..2] + verificador + dados14[2..];
    }

    /// <summary>Os 14 caracteres de dados (o identificador sem as posições 3 e 4).</summary>
    public static string ExtrairDados(string? valor)
    {
        var c = Normalizar(valor);
        return c.Length == 16 ? c[..2] + c[4..] : throw new ArgumentException("O identificador canônico tem 16 caracteres.");
    }

    /// <summary>Tipo da entidade (posições 1 e 2).</summary>
    public static string ExtrairTipo(string? valor)
    {
        var c = Normalizar(valor);
        return c[..Math.Min(2, c.Length)];
    }

    private static string ConferirTipo(string? tipo) =>
        tipo is not null && Tipo.IsMatch(tipo) ? tipo : throw new ArgumentException("Tipo inválido. Use uma letra A–Z e um número 1–9 (ex.: R1).");

    /// <summary>Valida na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.</summary>
    public static Resultado Validar(string? valor)
    {
        var c = Normalizar(valor);
        var erro = c.Length != 16 ? TamanhoInvalido
            : !Canonica.IsMatch(c) ? FormatoInvalido
            : c[2..4] != CalcularVerificador(c[..2] + c[4..]) ? VerificadorInvalido : null;
        return new Resultado(erro is null, erro, erro is null ? c : "", null);
    }

    /// <summary>
    /// Valida e compara o tipo. O tipo não invalida: se o código for de outro, continua válido e traz o aviso TIPO_DIFERENTE.
    /// Quem decide é a busca na tabela da classe.
    /// </summary>
    public static Resultado Validar(string? valor, IEnumerable<string> tiposEsperados)
    {
        var r = Validar(valor);
        if (!r.Valido)
            return r;
        var mesmo = tiposEsperados.Select(ConferirTipo).ToList().Contains(r.Canonico[..2]);
        return r with { Aviso = mesmo ? null : TipoDiferente };
    }

    /// <summary>O mesmo, para um só tipo esperado.</summary>
    public static Resultado Validar(string? valor, string tipoEsperado) => Validar(valor, [tipoEsperado]);

    // ------------------------------------------------------------ chave e geração
    /// <summary>Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.</summary>
    public static string NovaChave() => EmHex(RandomNumberGenerator.GetBytes(32));

    private static string EmHex(byte[] bytes) => Convert.ToHexString(bytes).ToLowerInvariant();

    /// <summary>Os 32 bytes da chave informada ou, sem ela (null), de LNLN_CHAVE no ambiente. Não há valor padrão.</summary>
    private static byte[] LerChave(string? chave)
    {
        var texto = chave ?? Environment.GetEnvironmentVariable(VariavelChave);
        return texto is not null && Chave.IsMatch(texto) ? Convert.FromHexString(texto)
            : throw new ChaveInvalidaException($"Defina {VariavelChave} com 64 dígitos hexadecimais (dotnet run -- chave).");
    }

    /// <summary>
    /// HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo
    /// <paramref name="modulo"/>. O resto é calculado byte a byte: nenhum valor intermediário passa de 63 bits.
    /// </summary>
    private static long Derivar(string? chave, string uso, string contexto, string complemento, long modulo)
    {
        var resumo = HMACSHA256.HashData(LerChave(chave), Encoding.UTF8.GetBytes($"LNLN-{Versao}|{uso}|{contexto}|{complemento}"));
        return resumo.Aggregate(0L, (resto, b) => (resto * 256 + b) % modulo);
    }

    /// <summary>
    /// Gera um identificador válido para o tipo, a partir da chave do projeto (null = LNLN_CHAVE) e de 16 bytes sorteados pelo
    /// sistema. A unicidade NÃO é garantida aqui: use UNIQUE no banco e tente de novo em caso de colisão (Registro.Emitir).
    /// </summary>
    /// <param name="sorteio">Só para testes; em uso normal, deixe sem valor.</param>
    public static string Gerar(string tipo, string? chave = null, byte[]? sorteio = null)
    {
        ConferirTipo(tipo);
        sorteio ??= RandomNumberGenerator.GetBytes(16);
        if (sorteio.Length != 16)
            throw new ArgumentException("O sorteio tem 16 bytes.");
        return Montar(tipo + EmPares(Derivar(chave, "id", tipo, EmHex(sorteio), PorTipo), 6));
    }

    /// <summary>
    /// Tipo para uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra classe,
    /// chama <paramref name="aoColidir"/> e repete com a tentativa seguinte. Nunca devolve um tipo reservado.
    /// </summary>
    public static string SortearTipo(string classe, IEnumerable<string> usados, string? chave = null, Action<string>? aoColidir = null)
    {
        if (!Classe.IsMatch(classe))
            throw new ArgumentException($"Nome de classe inválido: '{classe}'. Use minúsculas sem acento (ex.: pedido, vendas.pedido).");
        var ocupados = usados.ToHashSet();
        if (TiposSorteaveis().All(ocupados.Contains))
            throw new ArgumentException($"Registro cheio: os {Sorteaveis} tipos sorteáveis já têm dono. Para continuar, escolha um reservado (Z6 a Z9), que aceita várias classes.");
        for (var tentativa = 0; ; tentativa++)
        {
            var tipo = Par((int)Derivar(chave, "tipo", classe, $"{tentativa}", Sorteaveis));
            if (!ocupados.Contains(tipo))
                return tipo;
            aoColidir?.Invoke(tipo);
        }
    }

    /// <summary>Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.</summary>
    public static IReadOnlyList<string> TiposSorteaveis() => [.. Enumerable.Range(0, Sorteaveis).Select(Par)];

    // ------------------------------------------------------------ forma compacta e correção
    /// <summary>Forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits (BIGINT).</summary>
    public static long ParaInteiro(string? valor)
    {
        var r = Validar(valor);
        if (!r.Valido)
            throw new ArgumentException($"Identificador inválido: {r.Erro}.");
        return ExtrairDados(r.Canonico).Chunk(2).Aggregate(0L, (n, par) => n * Pares + (par[0] - 'A') * 9 + par[1] - '1');
    }

    /// <summary>Identificador canônico a partir da forma compacta.</summary>
    public static string DeInteiro(long n) =>
        n is >= 0 and < Pares * PorTipo ? Montar(EmPares(n, 7)) : throw new ArgumentException("Inteiro fora do intervalo do LNLN.");

    /// <summary>
    /// Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e nunca
    /// corrija automaticamente.
    /// </summary>
    public static IReadOnlyList<string> CandidatosCorrecao(string? valor)
    {
        var c = Normalizar(valor);
        if (!Canonica.IsMatch(c) || Validar(c).Valido)
            return [];
        return [.. from i in Enumerable.Range(0, 16)
                   from ch in i % 2 == 0 ? Letras : Digitos
                   where ch != c[i]
                   let candidato = c[..i] + ch + c[(i + 1)..]
                   where Validar(candidato).Valido
                   select candidato];
    }
}
