// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Teste com dois usuários (especificação, seção 10.6).  Rodar:  dotnet run --project loja.csproj
using LnlnId;
using Microsoft.Data.Sqlite;
using static MiniTeste;

const string Rede = "198.51.100.7";
var chave = Vetores().GetProperty("chave_de_teste").GetString()!;

// Cada teste recebe um banco novo, com um pedido de Bruno.
void ComPedido(string nome, Action<SqliteConnection, string, string> corpo) => Teste(nome, () =>
{
    using var bd = Loja.AbrirBanco("Data Source=:memory:", Path.Combine(Projeto(), "referencia", "exemplo", "esquema.sql"));
    var (uuid, codigo) = Loja.CriarPedido(bd, "bruno", "pedido de Bruno", chave);
    corpo(bd, uuid, codigo);
});

ComPedido("Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros", (bd, uuid, codigo) =>
{
    Igual(Loja.Buscar(bd, "ana", codigo, Rede), null);
    Igual(Loja.Ver(bd, "ana", uuid), null);
    Igual(Loja.Alterar(bd, "ana", uuid, "trocado"), false);
    Igual(Loja.Excluir(bd, "ana", uuid), false);
    Igual(Loja.Ver(bd, "bruno", uuid), "pedido de Bruno");
});

ComPedido("Bruno consegue tudo: a recusa a Ana veio da permissão", (bd, uuid, codigo) =>
{
    Igual(Loja.Buscar(bd, "bruno", codigo.ToLowerInvariant(), "203.0.113.9"), uuid);
    Igual(Loja.Alterar(bd, "bruno", uuid, "novo"), true);
    Igual(Loja.Ver(bd, "bruno", uuid), "novo");
    Igual(Loja.Excluir(bd, "bruno", uuid), true);
});

ComPedido("sem o dono na consulta, nem o UUID protege", (bd, uuid, _) => Igual(Loja.VerERRADO(bd, "ana", uuid), "pedido de Bruno")); // IDOR

ComPedido("mesma resposta para quem pergunta, registros diferentes para quem observa", (bd, _, codigo) =>
{
    var errado = codigo[..15] + (codigo[15] == '1' ? '2' : '1');
    foreach (var digitado in new[] { codigo, Lnln.Gerar("Q9", chave), errado, "abc" })
        Igual(Loja.Buscar(bd, "ana", digitado, Rede), null);
    using var consulta = bd.CreateCommand();
    consulta.CommandText = "SELECT * FROM evento ORDER BY rowid";
    using var linhas = consulta.ExecuteReader();
    var eventos = new List<string>();
    while (linhas.Read())
    {
        eventos.Add((string)linhas["evento"]);
        Igual(Enumerable.Range(0, linhas.FieldCount).Any(i => linhas.GetString(i).Contains(codigo)), false);
    }
    Igual(eventos, new[] { "SEM_PERMISSAO", "INEXISTENTE", "VERIFICADOR_INVALIDO", "TAMANHO_INVALIDO" });
});

ComPedido("limite por usuário: Ana é barrada, e Bruno, na mesma rede, não", (bd, uuid, codigo) =>
{
    for (var i = 0; i < Loja.Maximo; i++)
        Loja.Buscar(bd, "ana", Lnln.Gerar("Q9", chave), Rede);
    Recusa<MuitasTentativasException>(() => Loja.Buscar(bd, "ana", codigo, Rede));
    Igual(Loja.Buscar(bd, "bruno", codigo, Rede), uuid);
});

ComPedido("código repetido pede outro sorteio; código inválido, não", (bd, _, codigo) =>
{
    var outro = Lnln.Gerar("Q9", chave);
    var sorteios = new Queue<string>([codigo, outro]);
    Igual(Loja.CriarPedido(bd, "ana", "x", gerar: sorteios.Dequeue).Codigo, outro);
    var vezes = 0;
    var erro = Recusa<SqliteException>(() => Loja.CriarPedido(bd, "ana", "x", gerar: () => { vezes++; return "A1A1A1A1A1A1A1A1"; }));
    Casa("CHECK", erro.Message);
    Igual(vezes, 1);
});

return Resumo();
