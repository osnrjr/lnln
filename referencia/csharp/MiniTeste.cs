// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
using System.Text.Json;
using System.Text.RegularExpressions;

/// <summary>O mínimo para testar sem instalar nada: Teste(), Igual(), Casa(), Recusa(), e o resumo no fim.</summary>
internal static class MiniTeste
{
    private static int passou;
    private static int falhou;

    public static void Teste(string nome, Action corpo)
    {
        try
        {
            corpo();
            passou++;
            Console.WriteLine($"ok      {nome}");
        }
        catch (Exception erro)
        {
            falhou++;
            Console.WriteLine($"FALHOU  {nome}\n        {erro}");
        }
    }

    /// <summary>Compara pelo conteúdo, inclusive listas e registros.</summary>
    public static void Igual(object? obtido, object? esperado)
    {
        var (a, b) = (JsonSerializer.Serialize(obtido), JsonSerializer.Serialize(esperado));
        if (a != b)
            throw new InvalidDataException($"obtido {a}, esperado {b}");
    }

    public static void Casa(string regex, string texto)
    {
        if (!Regex.IsMatch(texto, regex, RegexOptions.Singleline))
            throw new InvalidDataException($"'{texto}' não casa com {regex}");
    }

    /// <summary>Confere que a ação é recusada com esse erro. Devolve o erro.</summary>
    public static T Recusa<T>(Action acao) where T : Exception
    {
        try
        {
            acao();
        }
        catch (T erro)
        {
            return erro;
        }
        throw new InvalidDataException($"não recusou ({typeof(T).Name})");
    }

    /// <summary>Pasta do projeto: a que contém vetores-teste.json, a partir da pasta atual.</summary>
    public static string Projeto()
    {
        for (var p = new DirectoryInfo(Directory.GetCurrentDirectory()); p is not null; p = p.Parent)
            if (File.Exists(Path.Combine(p.FullName, "vetores-teste.json")))
                return p.FullName;
        throw new FileNotFoundException("Rode dentro da pasta do projeto: vetores-teste.json não foi encontrado.");
    }

    public static JsonElement Vetores() => JsonSerializer.Deserialize<JsonElement>(File.ReadAllText(Path.Combine(Projeto(), "vetores-teste.json")));

    public static int Resumo()
    {
        Console.WriteLine($"\n{passou} passaram, {falhou} falharam");
        return falhou > 0 || passou == 0 ? 1 : 0;
    }
}
