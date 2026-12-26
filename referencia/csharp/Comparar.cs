// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.
using System.Text.Json;
using LnlnId;

internal static class Comparar
{
    public static int Rodar()
    {
        using var entrada = JsonDocument.Parse(Console.OpenStandardInput());
        var respostas = entrada.RootElement.EnumerateObject().ToDictionary(o => o.Name, o => o.Value.EnumerateArray().Select(caso =>
        {
            try
            {
                return Responder(o.Name, caso);
            }
            catch (ArgumentException) // recusa da entrada; qualquer outro erro é defeito
            {
                return "ERRO";
            }
        }).ToList());
        Console.Out.Write(JsonSerializer.Serialize(respostas));
        return 0;
    }

    private static object Responder(string operacao, JsonElement a)
    {
        var texto = a.GetArrayLength() > 0 && a[0].ValueKind == JsonValueKind.String ? a[0].GetString() : null;
        switch (operacao)
        {
            case "normalizar": return Lnln.Normalizar(texto);
            case "formatar": return a.GetArrayLength() > 1 ? Lnln.Formatar(texto, a[1].GetBoolean()) : Lnln.Formatar(texto);
            case "validar": return Campos(Lnln.Validar(texto));
            case "validar_com_tipo": return Campos(Lnln.Validar(texto, a[1].ValueKind == JsonValueKind.String ? [a[1].GetString()!] : Textos(a[1])));
            case "extrair_tipo": return Lnln.ExtrairTipo(texto);
            case "extrair_dados": return Lnln.ExtrairDados(texto);
            case "para_inteiro": return $"{Lnln.ParaInteiro(texto)}";
            case "de_inteiro": return Lnln.DeInteiro(long.Parse(texto!));
            case "candidatos_correcao": return Lnln.CandidatosCorrecao(texto);
            case "gerar": return Lnln.Gerar(texto!, a[1].GetString(), Convert.FromHexString(a[2].GetString()!));
            case "sortear_tipo":
                List<string> avisos = [];
                return new object[] { Lnln.SortearTipo(texto!, Textos(a[1]), a[2].GetString(), avisos.Add), avisos };
            case "conferir_registro": return Registro.Conferir(a[0]).Select(p => p.Erro).ToList();
            case "tipos_sorteaveis": return Lnln.TiposSorteaveis();
            default: throw new InvalidOperationException($"operação desconhecida: {operacao}");
        }
    }

    private static List<string> Textos(JsonElement lista) => [.. lista.EnumerateArray().Select(t => t.GetString()!)];

    private static object?[] Campos(Resultado r) => [r.Valido, r.Erro, r.Canonico, r.Aviso];
}
