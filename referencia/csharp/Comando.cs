// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
using System.Text.Json;
using System.Text.RegularExpressions;

namespace LnlnId;

/// <summary>
/// Linha de comando do registro (a opção --env lê a chave de um arquivo .env). Saída: 0 certo, 1 recusado, 2 comando escrito errado.
/// <code>
///   dotnet run -- chave                                      cria uma chave para o .env
///   dotnet run -- novo tipos.json                            começa o registro de um projeto novo
///   dotnet run -- registrar tipos.json pedido cliente --env .env
///   dotnet run -- registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
///   dotnet run -- hifen tipos.json nao                       exibição geral: sim ou nao
///   dotnet run -- hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
///   dotnet run -- refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
///   dotnet run -- conferir tipos.json                        sai com erro se houver conflito
///   dotnet run -- listar tipos.json
/// </code>
/// De outra pasta, use dotnet run --project CAMINHO/lnln.csproj -- ...
/// </summary>
public static class Comando
{
    private sealed class UsoIncorretoException(string mensagem) : Exception(mensagem);

    /// <summary>Opções aceitas (true = pede valor), mínimo e máximo de argumentos.</summary>
    private sealed record Acao(string Nome, int Minimo, int Maximo, params (string Nome, bool PedeValor)[] Opcoes);

    private static readonly Acao[] Acoes = [
        new("chave", 0, 0),
        new("novo", 1, 1),
        new("registrar", 2, int.MaxValue, ("env", true), ("reservado", true)),
        new("refazer", 2, 2, ("atual", true), ("compartilhar", false)),
        new("hifen", 2, int.MaxValue),
        new("conferir", 1, 1),
        new("listar", 1, 1),
    ];

    public static int Rodar(string[] argumentos, TextWriter saida, TextWriter erros)
    {
        try
        {
            foreach (var linha in Executar(argumentos, erros.WriteLine))
                saida.Write(linha + "\n");
            return 0;
        }
        catch (UsoIncorretoException erro)
        {
            erros.WriteLine($"Erro: {erro.Message}");
            return 2;
        }
        catch (Exception erro) when (erro is ArgumentException or InvalidOperationException or KeyNotFoundException or JsonException or IOException or UnauthorizedAccessException)
        {
            erros.WriteLine($"Erro: {erro.Message}");
            return 1;
        }
    }

    private static IReadOnlyList<string> Executar(string[] argumentos, Action<string> avisar)
    {
        var acao = Acoes.FirstOrDefault(a => a.Nome == argumentos.FirstOrDefault())
            ?? throw new UsoIncorretoException($"Uso: dotnet run -- {string.Join("|", Acoes.Select(a => a.Nome))} ... (veja o começo de Comando.cs)");
        var (args, opcoes) = Separar(argumentos[1..], acao);
        if (args.Count < acao.Minimo || args.Count > acao.Maximo)
            throw new UsoIncorretoException($"{acao.Nome}: quantidade de argumentos incorreta (veja o começo de Comando.cs)");
        if (acao.Nome == "chave")
            return [$"{Lnln.VariavelChave}={Lnln.NovaChave()}"];
        var arquivo = args[0];
        if (acao.Nome == "novo")
        {
            Registro.Criar(arquivo);
            return [$"Registro novo: {arquivo}. Versione este arquivo junto com o código."];
        }
        var registro = acao.Nome == "refazer"
            ? Registro.Refazer(arquivo, LerCodigos(args[1]), ParesAtuais(opcoes["atual"]), opcoes.Contains("compartilhar"))
            : new Registro(arquivo, opcoes["env"].FirstOrDefault() is { } env ? ChaveDoEnv(env) : null, avisar);
        if (acao.Nome == "registrar")
        {
            var reservado = opcoes["reservado"].FirstOrDefault();
            if (reservado is not null && args.Count > 2)
                throw new ArgumentException("Com --reservado, informe uma classe por vez.");
            foreach (var classe in args.Skip(1))
                registro.Registrar(classe, reservado);
        }
        if (acao.Nome == "hifen")
        {
            bool? hifen = args[1] switch { "sim" => true, "nao" => false, "geral" => null, _ => throw new UsoIncorretoException("hifen: use sim, nao ou geral") };
            foreach (var classe in args.Skip(2).DefaultIfEmpty(null!))
                registro.DefinirHifen(hifen, classe);
        }
        var classes = registro.Tipos.Select(t => t.Classe).ToList();
        if (acao.Nome == "conferir")
        {
            var sorteados = classes.SelectMany(c => registro.Anteriores(c).Append(registro.Tipo(c))).Distinct().Except(Lnln.TiposReservados).Count();
            var unica = string.Join(", ", classes.Where(registro.UsaTabelaUnica));
            return [$"Registro íntegro: {sorteados} de {Lnln.Sorteaveis} tipos sorteáveis em uso; classes que usam a tabela única: {(unica == "" ? "nenhuma" : unica)}."];
        }
        return [.. classes.Select(c => Descrever(registro, c))];
    }

    private static (List<string> Args, ILookup<string, string> Opcoes) Separar(string[] argumentos, Acao acao)
    {
        var args = new List<string>();
        var opcoes = new List<(string Nome, string Valor)>();
        for (var i = 0; i < argumentos.Length; i++)
        {
            var a = argumentos[i];
            if (!a.StartsWith("--", StringComparison.Ordinal))
            {
                args.Add(a);
                continue;
            }
            var partes = a[2..].Split('=', 2);
            var opcao = acao.Opcoes.FirstOrDefault(o => o.Nome == partes[0]);
            if (opcao.Nome is null || (!opcao.PedeValor && partes.Length > 1))
                throw new UsoIncorretoException($"opção desconhecida: {a}");
            if (opcao.PedeValor && partes.Length == 1 && ++i == argumentos.Length)
                throw new UsoIncorretoException($"--{opcao.Nome} pede um valor");
            opcoes.Add((opcao.Nome, partes.Length > 1 ? partes[1] : opcao.PedeValor ? argumentos[i] : ""));
        }
        return (args, opcoes.ToLookup(o => o.Nome, o => o.Valor));
    }

    private static string[] Linhas(string caminho) =>
        caminho == "-" ? Console.In.ReadToEnd().Split('\n').Select(l => l.TrimEnd('\r')).ToArray() : File.ReadAllLines(caminho);

    /// <summary>A chave do arquivo ou, se não estiver nele, um texto vazio, que será recusado se for preciso sortear.</summary>
    private static string ChaveDoEnv(string caminho) =>
        Linhas(caminho).Select(l => Regex.Match(l, $@"^(?:export )?\s*{Lnln.VariavelChave}\s*=(.*)$")).FirstOrDefault(m => m.Success)?.Groups[1].Value.Trim().Trim('\'', '"') ?? "";

    private static List<(string, string)> LerCodigos(string origem)
    {
        // nem classe nem código contêm vírgula
        var pares = Linhas(origem).Where(l => l != "").Select((linha, i) => linha.Split(',') is [var classe, var codigo]
            ? (classe.Trim().Trim('"').Trim(), codigo.Trim().Trim('"').Trim())
            : throw new ArgumentException($"{origem}, linha {i + 1}: esperado \"classe,código\".")).ToList();
        return pares.Count > 0 ? pares : throw new ArgumentException($"{origem} está vazio: não há códigos para refazer o registro.");
    }

    private static Dictionary<string, string> ParesAtuais(IEnumerable<string> textos)
    {
        var pares = new Dictionary<string, string>();
        foreach (var texto in textos)
        {
            if (texto.Split('=', 2) is not [var classe, var tipo])
                throw new UsoIncorretoException("--atual: use classe=tipo, por exemplo pedido=Q9");
            pares[classe] = tipo;
        }
        return pares;
    }

    private static string Descrever(Registro registro, string classe)
    {
        var (tipo, antes) = (registro.Tipo(classe), registro.Anteriores(classe));
        List<string> notas = [];
        if (Lnln.TiposReservados.Contains(tipo))
            notas.Add("reservado");
        if (registro.UsaTabelaUnica(classe))
            notas.Add("tabela única");
        if (antes.Count > 0)
            notas.Add($"antes: {string.Join(", ", antes)}");
        return $"{tipo} {classe}{(notas.Count > 0 ? $" ({string.Join("; ", notas)})" : "")}{(registro.MostraHifen(classe) ? " com hífen" : " sem hífen")}";
    }
}
