// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
using LnlnId;
using Microsoft.Data.Sqlite;

/// <summary>Num sistema web: resposta 429.</summary>
public sealed class MuitasTentativasException : Exception;

/// <summary>
/// Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
///
/// O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ..." de cada consulta.
/// <c>usuario</c> vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
/// </summary>
public static class Loja
{
    public const string TipoPedido = "Q9"; // num projeto, vem do tipos.json
    public const int Maximo = 10;          // falhas por minuto e por usuário; ajuste ao uso real
    private const int Janela = 60;
    private const int Repetido = 2067;     // SQLITE_CONSTRAINT_UNIQUE

    public static SqliteConnection AbrirBanco(string conexao, string esquema)
    {
        var bd = new SqliteConnection(conexao);
        bd.Open();
        Executar(bd, File.ReadAllText(esquema));
        return bd;
    }

    /// <summary>Os valores ($1, $2...) vão sempre separados do SQL: é o que impede injeção.</summary>
    private static SqliteCommand Preparar(SqliteConnection bd, string sql, object[] valores)
    {
        var comando = bd.CreateCommand();
        comando.CommandText = sql;
        for (var i = 0; i < valores.Length; i++)
            comando.Parameters.AddWithValue($"${i + 1}", valores[i]);
        return comando;
    }

    private static int Executar(SqliteConnection bd, string sql, params object[] valores)
    {
        using var comando = Preparar(bd, sql, valores);
        return comando.ExecuteNonQuery();
    }

    /// <summary>A primeira coluna da primeira linha, ou null se não houver linha.</summary>
    private static object? Primeiro(SqliteConnection bd, string sql, params object[] valores)
    {
        using var comando = Preparar(bd, sql, valores);
        return comando.ExecuteScalar();
    }

    /// <summary>Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes.</summary>
    /// <param name="gerar">Só para o teste de colisão; em uso normal, deixe sem valor.</param>
    public static (string Uuid, string Codigo) CriarPedido(SqliteConnection bd, string usuario, string descricao, string? chave = null, Func<string>? gerar = null)
    {
        gerar ??= () => Lnln.Gerar(TipoPedido, chave);
        for (var i = 0; i < 5; i++)
        {
            var (uuid, codigo) = (Guid.NewGuid().ToString(), gerar());
            try
            {
                Executar(bd, "INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES ($1, $2, $3, $4)", uuid, codigo, usuario, descricao);
                return (uuid, codigo);
            }
            catch (SqliteException erro) when (erro.SqliteExtendedErrorCode == Repetido)
            {
                // sorteia outro
            }
        }
        throw new InvalidOperationException("5 códigos seguidos já existiam. Verifique o gerador e o banco.");
    }

    // ---------------------------------------------------------------- rotas: UUID e dono
    public static string? Ver(SqliteConnection bd, string usuario, string uuid) =>
        (string?)Primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = $1 AND dono = $2", uuid, usuario);

    public static bool Alterar(SqliteConnection bd, string usuario, string uuid, string descricao) =>
        Executar(bd, "UPDATE pedido SET descricao = $1 WHERE uuid = $2 AND dono = $3", descricao, uuid, usuario) == 1;

    public static bool Excluir(SqliteConnection bd, string usuario, string uuid) =>
        Executar(bd, "DELETE FROM pedido WHERE uuid = $1 AND dono = $2", uuid, usuario) == 1;

    /// <summary>NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.</summary>
    public static string? VerERRADO(SqliteConnection bd, string usuario, string uuid) =>
        (string?)Primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = $1", uuid);

    // ---------------------------------------------------------------- busca: LNLN e dono
    /// <summary>
    /// UUID do pedido, para abrir a página, ou null. Código inválido, inexistente ou de outra pessoa dão a MESMA resposta; só o
    /// registro interno os distingue.
    /// </summary>
    public static string? Buscar(SqliteConnection bd, string usuario, string? digitado, string origem)
    {
        var agora = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
        var falhas = (long)Primeiro(bd, "SELECT COUNT(*) FROM evento WHERE usuario = $1 AND quando > $2", usuario, agora - Janela)!;
        if (falhas >= Maximo)
            throw new MuitasTentativasException();
        var r = Lnln.Validar(digitado);
        var evento = r.Erro;
        if (r.Valido)
        {
            if (Primeiro(bd, "SELECT uuid FROM pedido WHERE id_interno = $1 AND dono = $2", r.Canonico, usuario) is string uuid)
                return uuid;
            var existe = Primeiro(bd, "SELECT 1 FROM pedido WHERE id_interno = $1", r.Canonico) is not null;
            evento = existe ? "SEM_PERMISSAO" : "INEXISTENTE";
        }
        Executar(bd, "INSERT INTO evento VALUES ($1, $2, $3, $4, $5)", agora, usuario, origem, "busca de pedido", evento!); // sem o código
        return null;
    }
}
