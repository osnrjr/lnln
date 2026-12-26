// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Testes do motor e do registro, os mesmos de ../python/test_lnln.py.  Rodar:  dotnet run -- testar
using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using LnlnId;
using static MiniTeste;

internal static class Testar
{
    private static readonly JsonElement V = Vetores();
    private static readonly string Chave = V.Texto("chave_de_teste")!;
    private static readonly string Exemplo = V.GetProperty("validos")[0].Texto("canonico")!;
    private static readonly Action<string> Calado = _ => { };

    private static IEnumerable<JsonElement> Casos(string nome) => V.GetProperty(nome).EnumerateArray();
    private static string? Texto(this JsonElement caso, string nome) => caso.GetProperty(nome).GetString();
    private static string[] Textos(this JsonElement caso, string nome) => [.. caso.GetProperty(nome).EnumerateArray().Select(t => t.GetString()!)];

    public static int Rodar()
    {
        Environment.SetEnvironmentVariable(Lnln.VariavelChave, null);
        Motor();
        DoRegistro();
        return Resumo();
    }

    // ---------------------------------------------------------------- motor
    private static void Motor()
    {
        Teste("constantes normativas iguais às dos vetores", () =>
        {
            Igual(Lnln.Versao, V.Texto("versao_especificacao"));
            Igual(Lnln.Pesos, V.GetProperty("pesos"));
            Igual(Lnln.Modulo, V.GetProperty("modulo"));
            Igual(Lnln.TiposReservados, V.GetProperty("tipos_reservados"));
            Igual(Lnln.PorTipo, (long)Math.Pow(Lnln.Pares, 6));
        });

        Teste("vetores válidos", () =>
        {
            foreach (var v in Casos("validos"))
            {
                var (canonico, formatado) = (v.Texto("canonico")!, v.Texto("formatado"));
                Igual(Lnln.Montar(v.Texto("dados_14")!), canonico);
                Igual(Lnln.Formatar(canonico), formatado);
                Igual(Lnln.ExtrairTipo(formatado), v.Texto("tipo"));
                Igual(Lnln.ExtrairDados(formatado), v.Texto("dados_14"));
                Igual(Lnln.Validar(formatado), new Resultado(true, null, canonico, null));
                Igual($"{Lnln.ParaInteiro(formatado)}", v.Texto("inteiro"));
                Igual(Lnln.DeInteiro(long.Parse(v.Texto("inteiro")!)), canonico);
            }
            Recusa<ArgumentException>(() => Lnln.ParaInteiro("X"));
            Recusa<ArgumentException>(() => Lnln.DeInteiro(Lnln.Pares * Lnln.PorTipo));
            Recusa<ArgumentException>(() => Lnln.DeInteiro(-1));
        });

        Teste("vetores inválidos com código de erro", () =>
        {
            foreach (var v in Casos("invalidos"))
                Igual(Lnln.Validar(v.Texto("entrada")).Erro, v.Texto("erro"));
            Igual(Lnln.Validar(null).Erro, Lnln.TamanhoInvalido);
        });

        Teste("normalização e tipo esperado", () =>
        {
            foreach (var v in Casos("normalizacao"))
                Igual(Lnln.Validar(v.Texto("entrada")).Canonico, v.Texto("canonico"));
            foreach (var v in Casos("tipo_esperado"))
            {
                var r = v.GetProperty("tipo_esperado").ValueKind == JsonValueKind.String ? Lnln.Validar(v.Texto("entrada"), v.Texto("tipo_esperado")!)
                    : Lnln.Validar(v.Texto("entrada"), v.Textos("tipo_esperado"));
                Igual((r.Valido, r.Aviso).ToString(), (true, v.Texto("aviso")).ToString());
            }
            foreach (var tipo in new[] { "", "q9", "Q9\n" })
                Recusa<ArgumentException>(() => Lnln.Validar(Exemplo, tipo));
        });

        Teste("o idioma do sistema não muda a normalização", () =>
        {
            var antes = CultureInfo.CurrentCulture;
            try
            {
                CultureInfo.CurrentCulture = new CultureInfo("tr-TR");
                Igual("i".ToUpper(), "İ"); // confirma que a armadilha existe aqui
                Igual(Lnln.Normalizar("i1-ıİ"), "I1");
            }
            finally
            {
                CultureInfo.CurrentCulture = antes;
            }
        });

        Teste("toda troca de um caractere e toda transposição são detectadas", () =>
        {
            foreach (var s in Casos("validos").Select(v => v.Texto("canonico")!))
            {
                for (var i = 0; i < 16; i++)
                {
                    foreach (var ch in Lnln.Letras + Lnln.Digitos + "0")
                        if (ch != s[i])
                            Igual(Lnln.Validar(s[..i] + ch + s[(i + 1)..]).Valido, false);
                    for (var j = i + 1; j < 16; j++)
                    {
                        if (s[i] == s[j])
                            continue;
                        var t = s.ToCharArray();
                        (t[i], t[j]) = (t[j], t[i]);
                        Igual(Lnln.Validar(new string(t)).Valido, false);
                    }
                }
            }
        });

        Teste("tipos e identificadores derivados da chave", () =>
        {
            foreach (var v in Casos("derivacao_tipo"))
                Igual(Lnln.SortearTipo(v.Texto("classe")!, v.Textos("usados"), Chave), v.Texto("tipo"));
            var outra = V.GetProperty("derivacao_tipo_outra_chave");
            foreach (var v in outra.GetProperty("tipos").EnumerateArray())
                Igual(Lnln.SortearTipo(v.Texto("classe")!, [], outra.Texto("chave")), v.Texto("tipo"));
            foreach (var v in Casos("derivacao_id"))
                Igual(Lnln.Gerar(v.Texto("tipo")!, Chave, Convert.FromHexString(v.Texto("sorteio_hex")!)), v.Texto("canonico"));
            var todos = Lnln.TiposSorteaveis();
            Igual(todos.Distinct().Except(Lnln.TiposReservados).Count(), 230);
            Casa("cheio", Recusa<ArgumentException>(() => Lnln.SortearTipo("pedido", todos, Chave)).Message);
            Igual(Lnln.SortearTipo("pedido", todos.Skip(1), Chave), "A1");
        });

        Teste("registro: cada conflito é apontado", () =>
        {
            foreach (var v in Casos("registros"))
                Igual(Registro.Conferir(v.GetProperty("registro")).Select(p => p.Erro), v.GetProperty("erros"));
            Igual(Registro.Conferir(JsonSerializer.SerializeToElement<object?>(null))[0].Erro, "ESTRUTURA_INVALIDA");
        });

        Teste("geração: válidos, sem repetir, tipo preservado", () =>
        {
            var codigos = Enumerable.Range(0, 300).Select(_ => Lnln.Gerar("R1", Chave)).ToHashSet();
            Igual(codigos.Count, 300);
            foreach (var codigo in codigos)
                Igual(Lnln.Validar(codigo, "R1"), new Resultado(true, null, codigo, null));
            foreach (var tipo in new[] { "R0", "1R", "r1", "R", "R11", "11", "", "R1\n", null })
                Recusa<ArgumentException>(() => Lnln.Gerar(tipo!, Chave));
        });

        Teste("chave obrigatória, sem padrão, e nunca exibida", () =>
        {
            var quase = Chave[1..] + "g";
            foreach (var ruim in new[] { null, "", "abc", Chave[1..], quase, Chave + "\n" })
                Igual(Recusa<ChaveInvalidaException>(() => Lnln.Gerar("R1", ruim)).ToString().Contains(quase[..8]), false);
            Environment.SetEnvironmentVariable(Lnln.VariavelChave, Chave);
            Igual(Lnln.Validar(Lnln.Gerar("R1")).Valido, true);
            Environment.SetEnvironmentVariable(Lnln.VariavelChave, null);
            Casa(@"^[0-9a-f]{64}\z", Lnln.NovaChave());
        });

        Teste("candidatos de correção incluem o original", () =>
        {
            var errado = Exemplo[..15] + (Exemplo[15] == '1' ? '2' : '1');
            Igual(Lnln.CandidatosCorrecao(errado).Contains(Exemplo), true);
            Igual(Lnln.CandidatosCorrecao(Exemplo).Count, 0);
        });
    }

    // ---------------------------------------------------------------- registro
    /// <summary>Teste numa pasta temporária.</summary>
    private static void NaPasta(string nome, Action<string, string> corpo) => Teste(nome, () =>
    {
        var pasta = Directory.CreateTempSubdirectory("lnln-").FullName;
        try
        {
            corpo(Path.Combine(pasta, "tipos.json"), pasta);
        }
        finally
        {
            Directory.Delete(pasta, recursive: true);
        }
    });

    private static IEnumerable<string?> Arquivos(string pasta) => Directory.EnumerateFileSystemEntries(pasta).Select(Path.GetFileName).Order();
    private static Registro Criar(string arquivo) => Registro.Criar(arquivo, Chave, Calado);
    private static Registro Abrir(string arquivo) => new(arquivo, Chave, Calado);
    private static IEnumerable<string> SoTipos(Registro r) => r.Tipos.Select(t => t.Tipo);

    private static void DoRegistro()
    {
        NaPasta("registrar é estável e não repete; esgotado, falha sem usar reservado", (arquivo, _) =>
        {
            var r = Criar(arquivo);
            var tipos = Enumerable.Range(0, 230).Select(i => r.Registrar($"classe_{i}")).ToList();
            Igual(tipos.Order(StringComparer.Ordinal), Lnln.TiposSorteaveis());
            Casa("cheio.*escolha um reservado", Recusa<ArgumentException>(() => r.Registrar("mais_uma")).Message);
            var reaberto = new Registro(arquivo, Lnln.NovaChave(), Calado); // outra chave não muda o que já existe
            Igual(SoTipos(reaberto), tipos);
            Igual(reaberto.Registrar("classe_7"), tipos[7]);
            Igual(new[] { r.Registrar("extra_1", "Z6"), r.Registrar("extra_2", "Z6") }, new[] { "Z6", "Z6" });
        });

        NaPasta("trocar ou perder a chave não afeta o que já foi distribuído", (arquivo, _) =>
        {
            var antes = Criar(arquivo);
            var ids = Enumerable.Range(0, 40).Select(i => $"classe_{i}").ToDictionary(c => c, c => { antes.Registrar(c); return antes.Gerar(c); });
            var depois = new Registro(arquivo, Lnln.NovaChave(), Calado);
            for (var i = 0; i < 40; i++)
                depois.Registrar($"nova_{i}");
            Igual(SoTipos(depois).Distinct().Count(), 80);
            foreach (var (classe, id) in ids)
                Igual(new[] { depois.Tipo(classe), depois.Validar(id, classe).Aviso }, new[] { antes.Tipo(classe), null });
            Igual(new Registro(arquivo, "").Registrar("classe_0"), antes.Tipo("classe_0"));
        });

        NaPasta("tipo com dono: avisa e sorteia o próximo", (arquivo, _) =>
        {
            var tipos = Casos("derivacao_tipo").Where(v => v.Texto("classe") == "pedido").Select(v => v.Texto("tipo")!).ToList();
            File.WriteAllText(arquivo, $$"""{"versao": "1.0.2", "tipos": [{"classe": "antiga", "tipo": "{{tipos[0]}}"}]}""");
            List<string> avisos = [];
            Igual(new Registro(arquivo, Chave, avisos.Add).Registrar("pedido"), tipos[1]);
            Casa($"{tipos[0]} já pertence a antiga", avisos[0]);
        });

        NaPasta("reservado: só por escolha, serve a várias classes, e o ID ainda depende da chave", (arquivo, _) =>
        {
            List<string> avisos = [];
            var semChave = Registro.Criar(arquivo, "", avisos.Add); // escolher não sorteia, então não usa a chave
            Igual(semChave.Registrar("sistema", "Z9"), "Z9");
            Casa("\"reservado\": true", File.ReadAllText(arquivo));
            foreach (var (classe, tipo) in new[] { ("sistema", "Z8"), ("outra", "A1"), ("outra", "Z5") })
                Recusa<ArgumentException>(() => semChave.Registrar(classe, tipo));
            semChave.Registrar("auditoria", "Z9");
            Casa("Z9 também é o tipo de sistema.*tabela única", avisos[0]);
            Recusa<ChaveInvalidaException>(() => semChave.Gerar("sistema"));
            var id = Abrir(arquivo).Gerar("sistema");
            Igual(Abrir(arquivo).Classes(id), new[] { "sistema", "auditoria" });
            Igual(Abrir(arquivo).Validar(id, "auditoria").Aviso, null);
        });

        NaPasta("nome de classe malicioso não altera o arquivo", (arquivo, _) =>
        {
            var r = Criar(arquivo);
            var texto = File.ReadAllText(arquivo);
            foreach (var classe in new[] { "a\", \"tipo\": \"Z8", "a\nb", "Pedido", "" })
                Recusa<RegistroInvalidoException>(() => r.Registrar(classe, "Z9"));
            Igual(File.ReadAllText(arquivo), texto);
        });

        NaPasta("registros simultâneos, em processos e em threads, não se perdem", (arquivo, pasta) =>
        {
            var r = Criar(arquivo);
            var processos = Enumerable.Range(0, 3).Select(n => NovoFilho(arquivo, n)).ToList();
            foreach (var p in processos)
                Igual(p.StandardOutput.ReadLine(), "pronto"); // todos abriram o arquivo vazio
            foreach (var p in processos)
                p.StandardInput.WriteLine();
            Parallel.For(0, 20, i => r.Registrar($"t_{i}"));
            foreach (var p in processos)
            {
                p.WaitForExit();
                Igual(p.ExitCode, 0);
            }
            Igual(new[] { Abrir(arquivo).Tipos.Count, SoTipos(Abrir(arquivo)).Distinct().Count() }, new[] { 50, 50 });
            Igual(Arquivos(pasta), new[] { "tipos.json" });
        });

        NaPasta("trava abandonada é apontada", (arquivo, _) =>
        {
            var r = Criar(arquivo);
            File.WriteAllText(arquivo + ".trava", "");
            var espera = Registro.EsperaTrava;
            Registro.EsperaTrava = TimeSpan.Zero;
            try
            {
                Casa("apague .*trava", Recusa<InvalidOperationException>(() => r.Registrar("pedido")).Message);
            }
            finally
            {
                Registro.EsperaTrava = espera;
            }
            Igual(Abrir(arquivo).Tipos.Count, 0);
        });

        NaPasta("gerar, validar e emitir por classe", (arquivo, _) =>
        {
            var r = Criar(arquivo);
            r.Registrar("pedido");
            r.Registrar("cliente");
            r.Registrar("sistema", "Z9");
            var id = r.Gerar("pedido");
            Igual(new[] { r.Validar(id).Aviso, r.Validar(id, "pedido").Aviso }, new string?[] { null, null });
            Igual(r.Classes(id), new[] { "pedido" });
            Igual(r.Validar(id, "cliente"), new Resultado(true, null, id, Lnln.TipoDiferente));
            Recusa<KeyNotFoundException>(() => r.Gerar("nao_registrada"));
            List<string> recebidos = [];
            var emitido = r.Emitir("sistema", (codigo, unica) =>
            {
                Igual(unica, true);
                recebidos.Add(codigo);
                return recebidos.Count == 3;
            });
            Igual(recebidos.Distinct().Count(), 3);
            Igual(recebidos[2], emitido);
            Casa("já existiam", Recusa<InvalidOperationException>(() => r.Emitir("pedido", (_, _) => false)).Message);
            var vezes = 0;
            Recusa<IOException>(() => r.Emitir("pedido", (_, _) => { vezes++; throw new IOException("banco"); }));
            Igual(vezes, 1); // outro erro do banco não é colisão
            Igual(r.EmitirAsync("pedido", async (_, unica) => { await Task.Yield(); return !unica && ++vezes == 3; }).Result.Length, 16);
        });

        NaPasta("registro ausente: para, orienta e não cria outro sozinho", (arquivo, pasta) =>
        {
            Casa("git.*refazer.*novo", Recusa<RegistroAusenteException>(() => Abrir(arquivo)).Message);
            var r = Criar(arquivo);
            r.Registrar("pedido");
            File.Delete(arquivo); // sumiu com o sistema aberto
            Recusa<RegistroAusenteException>(() => r.Registrar("cliente"));
            Igual(Arquivos(pasta).Count(), 0);
            Criar(arquivo);
            Casa("já existe", Recusa<InvalidOperationException>(() => Criar(arquivo)).Message);
            Recusa<DirectoryNotFoundException>(() => Criar(Path.Combine(pasta, "nao", "tipos.json")));
        });

        NaPasta("refazer pelos códigos gravados, sem a chave", (arquivo, _) =>
        {
            var original = Criar(arquivo);
            for (var i = 0; i < 20; i++)
                original.Registrar($"classe_{i}");
            original.Registrar("sistema", "Z9");
            original.Registrar("auditoria", "Z9");
            var gravados = original.Tipos.SelectMany(t => new[] { (t.Classe, original.Gerar(t.Classe)), (t.Classe, Lnln.Formatar(original.Gerar(t.Classe))) }).ToList();
            var texto = File.ReadAllText(arquivo);
            File.Delete(arquivo);
            Registro.Refazer(arquivo, gravados);
            Igual(File.ReadAllText(arquivo), texto);
            Casa("já existe", Recusa<InvalidOperationException>(() => Registro.Refazer(arquivo, gravados)).Message);
        });

        NaPasta("refazer só grava depois das decisões", (arquivo, pasta) =>
        {
            var gravados = new[] { ("pedido", "Q9"), ("pedido", "B3"), ("cliente", "B3"), ("produto", "E5") };
            Casa("pedido tem os tipos Q9, B3.*B3 está em pedido, cliente", Recusa<ArgumentException>(() => Registro.Refazer(arquivo, gravados)).Message);
            foreach (var atuais in new Dictionary<string, string>[] { new() { ["pedido"] = "A1" }, new() { ["nao_existe"] = "Q9", ["pedido"] = "Q9" } })
                Casa("não é um tipo de", Recusa<ArgumentException>(() => Registro.Refazer(arquivo, gravados, atuais, true)).Message);
            foreach (var ruim in new[] { "Q9N5-S3F4-V6F3-Z3K6", "K12WF22MT5RQ7L", "" })
                Casa("Código inválido em pedido", Recusa<ArgumentException>(() => Registro.Refazer(arquivo, [("pedido", ruim)])).Message);
            Igual(Arquivos(pasta).Count(), 0);
            var r = Registro.Refazer(arquivo, gravados, new Dictionary<string, string> { ["pedido"] = "Q9" }, true, Chave, Calado);
            Igual(r.Tipos.Select(t => $"{t.Classe} {t.Tipo}"), new[] { "pedido Q9", "cliente B3", "produto E5" });
            Igual(r.Anteriores("pedido"), new[] { "B3" });
            Igual(new[] { "pedido", "cliente", "produto" }.Select(r.UsaTabelaUnica), new[] { true, true, false });
            Igual(r.Validar(Lnln.Montar("B3A1A1A1A1A1A1"), "pedido").Aviso, null); // tipo antigo segue reconhecido
            for (var i = 0; i < 227; i++)
                r.Registrar($"classe_{i}"); // Q9, B3 e E5 nunca voltam ao sorteio
            Igual(new[] { "Q9", "B3", "E5" }.Select(t => SoTipos(r).Count(x => x == t)), new[] { 1, 1, 1 });
        });

        NaPasta("hífen geral e por classe, sem mudar o que se grava", (arquivo, _) =>
        {
            var r = Criar(arquivo);
            r.Registrar("pedido");
            r.Registrar("cliente");
            r.DefinirHifen(false);
            r.DefinirHifen(true, "pedido");
            r.Registrar("produto"); // registrar não apaga a configuração
            Igual(new[] { "pedido", "cliente", "produto", null }.Select(Abrir(arquivo).MostraHifen), new[] { true, false, false, false });
            var id = r.Gerar("pedido");
            Igual(Lnln.Canonica.IsMatch(id), true);
            Igual(r.Exibir(id), Lnln.Formatar(id));
            r.DefinirHifen(null, "pedido");
            Igual(r.Exibir(id), id);
            Recusa<KeyNotFoundException>(() => r.DefinirHifen(true, "nao_registrada"));
            Recusa<ArgumentException>(() => r.DefinirHifen(null));
            foreach (var v in Casos("exibicao"))
            {
                File.WriteAllText(arquivo, v.GetProperty("registro").GetRawText());
                Igual(Abrir(arquivo).Exibir(v.Texto("entrada")!, v.Texto("classe")), v.Texto("exibido"));
            }
        });

        NaPasta("recusa abrir arquivo com conflito ou que não é JSON", (arquivo, _) =>
        {
            File.WriteAllText(arquivo, Casos("registros").First(v => v.Textos("erros").Contains("TIPO_DUPLICADO")).GetProperty("registro").GetRawText());
            Casa("TIPO_DUPLICADO", Recusa<RegistroInvalidoException>(() => Abrir(arquivo)).Message);
            File.WriteAllText(arquivo, "{");
            Recusa<JsonException>(() => Abrir(arquivo));
        });

        NaPasta("linha de comando", LinhaDeComando);
    }

    private static (int Codigo, string Texto) Executar(params string[] args)
    {
        var saida = new StringWriter();
        return (Comando.Rodar(args, saida, saida), saida.ToString());
    }

    private static void LinhaDeComando(string arquivo, string pasta)
    {
        var (env, csv) = (Path.Combine(pasta, ".env"), Path.Combine(pasta, "codigos.csv"));
        File.WriteAllText(env, $"OUTRA=1\nLNLN_CHAVE=\"{Chave}\"\n");
        Casa("Registro não encontrado", Executar("registrar", arquivo, "pedido", "--env", env).Texto);
        Igual(new[] { Executar("novo", arquivo).Codigo, Executar("novo", arquivo).Codigo }, new[] { 0, 1 });
        Igual(Executar("registrar", arquivo, "pedido", "cliente", "--env", env).Codigo, 0);
        Casa("2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma", Executar("conferir", arquivo).Texto);
        Igual(Executar("registrar", arquivo, "um", "dois", "--reservado", "Z7").Codigo, 1);
        Casa(@"Z7 sistema \(reservado; tabela única\)", Executar("registrar", arquivo, "sistema", "--reservado=Z7").Texto);
        Casa("cliente sem hífen", Executar("hifen", arquivo, "nao").Texto);
        Casa("pedido com hífen\n.. cliente sem hífen", Executar("hifen", arquivo, "sim", "pedido").Texto);
        Igual(Executar("hifen", arquivo, "sim", "nao_existe").Codigo, 1);
        Igual(Executar("hifen", arquivo, "geral").Codigo, 1);
        Casa(@"^LNLN_CHAVE=[0-9a-f]{64}\n\z", Executar("chave").Texto);
        foreach (var errado in new string[][] { [], ["nada"], ["novo"], ["hifen", arquivo, "talvez"], ["listar", arquivo, "--env", env], ["registrar", arquivo, "x", "--env"] })
            Igual(Executar(errado).Codigo, 2);
        File.WriteAllText(arquivo, File.ReadAllText(arquivo).Replace("cliente", "pedido"));
        Igual(Executar("conferir", arquivo).Codigo, 1);
        File.Delete(arquivo);
        File.WriteAllText(csv, "pedido,Q9\r\npedido, B3\n\"cliente\",B3\n");
        Igual(Executar("refazer", arquivo, csv).Codigo, 1);
        Igual(Executar("refazer", arquivo, csv, "--atual", "pedido").Codigo, 2);
        Casa(@"Q9 pedido \(tabela única; antes: B3\)", Executar("refazer", arquivo, csv, "--atual", "pedido=Q9", "--compartilhar").Texto);
        File.Delete(arquivo);
        foreach (var ruim in new[] { "", "pedido\n", "classe,codigo\n" })
        {
            File.WriteAllText(csv, ruim);
            Igual(Executar("refazer", arquivo, csv).Codigo, 1);
        }
        Igual(File.Exists(arquivo), false);
    }

    /// <summary>Outro processo com este mesmo programa.</summary>
    private static Process NovoFilho(string arquivo, int n)
    {
        var programa = Environment.ProcessPath!;
        string[] dll = Path.GetFileNameWithoutExtension(programa) == "dotnet" ? [typeof(Testar).Assembly.Location] : [];
        return Process.Start(new ProcessStartInfo(programa, [.. dll, "--filho", arquivo, Chave, $"{n}"]) { RedirectStandardInput = true, RedirectStandardOutput = true })!;
    }

    public static int Filho(string arquivo, string chave, string n)
    {
        var r = new Registro(arquivo, chave, Calado);
        Console.WriteLine("pronto");
        Console.ReadLine();
        for (var i = 0; i < 10; i++)
            r.Registrar($"p{n}_{i}");
        return 0;
    }
}
