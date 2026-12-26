// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
using System.Text.Encodings.Web;
using System.Text.Json;

namespace LnlnId;

/// <summary>Um problema apontado por <see cref="Registro.Conferir"/>.</summary>
public sealed record Problema(string Erro, string Detalhe)
{
    public override string ToString() => $"{Erro}: {Detalhe}";
}

public sealed class RegistroInvalidoException(IReadOnlyList<Problema> problemas) : InvalidOperationException(string.Join("; ", problemas))
{
    public IReadOnlyList<Problema> Problemas { get; } = problemas;
}

/// <summary>O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.</summary>
public sealed class RegistroAusenteException(string caminho) : InvalidOperationException(
    $"Registro não encontrado: {caminho}. Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos códigos já "
    + "gravados (refazer). Se o projeto está começando agora, crie um (novo).");

/// <summary>
/// Registro de tipos do LNLN 1.0.2: decide e guarda qual tipo (par LN) identifica cada classe/objeto.
///
/// O tipo é sorteado a partir da chave do projeto (LNLN_CHAVE, no .env) e do nome da classe. Depois de atribuído, vale o que está
/// no arquivo: trocar ou perder a chave não muda nenhum tipo existente.
///
/// Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias threads. A linha de comando está em Comando.cs.
/// Sem dependências. Especificação: ../../LNLN.md, seção 5.
/// </summary>
public sealed class Registro
{
    /// <summary>Tempo à espera de outro processo que esteja registrando.</summary>
    public static TimeSpan EsperaTrava { get; set; } = TimeSpan.FromSeconds(10);

    private static readonly JsonSerializerOptions EmTexto = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>Um item do arquivo, com os campos na ordem em que estão nele. Nunca é alterado: cada mudança cria outro.</summary>
    private sealed record Item(IReadOnlyList<KeyValuePair<string, object>> Campos)
    {
        public object? Campo(string nome) => Campos.FirstOrDefault(c => c.Key == nome).Value;
        public string Classe => (string)Campo("classe")!;
        public string Tipo => (string)Campo("tipo")!;
        public IReadOnlyList<string> Anteriores => (string[]?)Campo("anteriores") ?? [];
        public IEnumerable<string> Tipos => Anteriores.Prepend(Tipo);
        public bool TabelaUnica => Campo("reservado") is not null || Campo("compartilhado") is not null;
        public bool? Hifen => (bool?)Campo("hifen");

        public Item Com(string nome, object? valor)
        {
            var campos = Campos.Where(c => c.Key != nome);
            return new Item([.. valor is null ? campos : campos.Append(new(nome, valor))]);
        }

        public static Item Novo(string classe, string tipo) => new([new("classe", classe), new("tipo", tipo)]);

        /// <summary>De um elemento que já passou por ItemBemFormado.</summary>
        public static Item De(JsonElement e) => new([.. e.EnumerateObject().Select(p => p.Name).Distinct().Select(nome =>
        {
            var v = e.GetProperty(nome);
            object valor = v.ValueKind switch
            {
                JsonValueKind.String => v.GetString()!,
                JsonValueKind.Array => v.EnumerateArray().Select(t => t.GetString()!).ToArray(),
                _ => v.GetBoolean(),
            };
            return new KeyValuePair<string, object>(nome, valor);
        })]);

        /// <summary>JSON numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.</summary>
        public string Json() => "{" + string.Join(", ", Campos.Select(c => $"{Texto(c.Key)}: {Texto(c.Value)}")) + "}";

        private static string Texto(object valor) =>
            valor is string[] lista ? "[" + string.Join(", ", lista.Select(Texto)) + "]" : JsonSerializer.Serialize(valor, EmTexto);
    }

    /// <summary>O conteúdo do arquivo.</summary>
    private sealed record Estado(bool Hifen, IReadOnlyList<Item> Itens)
    {
        public Item? Procurar(string classe) => Itens.FirstOrDefault(i => i.Classe == classe);
        public Item Item(string classe) => Procurar(classe) ?? throw new KeyNotFoundException($"classe não registrada: '{classe}'");
        public IReadOnlyList<string> Classes(string? valor)
        {
            var tipo = Lnln.ExtrairTipo(valor);
            return [.. Itens.Where(i => i.Tipos.Contains(tipo)).Select(i => i.Classe)];
        }
    }

    private readonly string caminho;
    private readonly string? chave;
    private readonly Action<string> avisar;
    private volatile Estado estado;

    /// <param name="chave">null = LNLN_CHAVE</param>
    /// <param name="avisar">recebe os avisos de tipo já ocupado; sem ele, vão para a saída de erros</param>
    public Registro(string caminho, string? chave = null, Action<string>? avisar = null)
    {
        this.caminho = caminho;
        this.chave = chave;
        this.avisar = avisar ?? Console.Error.WriteLine;
        estado = Ler();
    }

    /// <summary>Registro vazio de um projeto que está começando. Recusa se o arquivo já existir.</summary>
    public static Registro Criar(string caminho, string? chave = null, Action<string>? avisar = null)
    {
        Estrear(caminho, []);
        return new Registro(caminho, chave, avisar);
    }

    /// <summary>
    /// Refaz um registro perdido a partir dos códigos já gravados. Basta um código, ou só os 2 primeiros caracteres, de cada tipo
    /// que aparece em cada tabela. Não usa a chave.
    ///
    /// Duas situações dependem do programador; sem a decisão, nada é gravado:
    /// - classe com mais de um tipo: <paramref name="atuais"/> (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
    /// - tipo sorteável em mais de uma classe: com <paramref name="compartilhar"/>, elas passam a usar a tabela única.
    /// </summary>
    public static Registro Refazer(string caminho, IEnumerable<(string Classe, string Codigo)> codigos,
        IReadOnlyDictionary<string, string>? atuais = null, bool compartilhar = false, string? chave = null, Action<string>? avisar = null)
    {
        atuais ??= new Dictionary<string, string>();
        var pares = new List<(string Classe, string Tipo)>();
        foreach (var (classe, valor) in codigos)
        {
            var codigo = Lnln.Normalizar(valor);
            var r = Lnln.Validar(codigo);
            if (codigo.Length != 2 && !r.Valido)
                throw new ArgumentException($"Código inválido em {classe}: '{valor}' ({r.Erro}).");
            pares.Add((classe, codigo[..2]));
        }
        // Distinct e GroupBy mantêm a ordem em que cada valor apareceu.
        var porClasse = pares.Distinct().GroupBy(p => p.Classe, p => p.Tipo).ToList();
        var repetidos = pares.Distinct().GroupBy(p => p.Tipo, p => p.Classe).Where(g => g.Count() > 1 && !Lnln.TiposReservados.Contains(g.Key)).ToList();
        List<string> duvidas = [
            .. porClasse.Where(g => g.Count() > 1 && !atuais.ContainsKey(g.Key)).Select(g => $"{g.Key} tem os tipos {string.Join(", ", g)}: escolha o atual"),
            .. atuais.Where(a => !pares.Contains((a.Key, a.Value))).Select(a => $"{a.Value} não é um tipo de {a.Key}"),
            .. repetidos.Where(_ => !compartilhar).Select(g => $"{g.Key} está em {string.Join(", ", g)}: confirme o compartilhamento"),
        ];
        if (duvidas.Count > 0)
            throw new ArgumentException($"Falta decidir. {string.Join("; ", duvidas)}.");
        Estrear(caminho, [.. porClasse.Select(g =>
        {
            var tipo = atuais.GetValueOrDefault(g.Key, g.First());
            var antes = g.Where(t => t != tipo).ToArray();
            return Item.Novo(g.Key, tipo)
                .Com("reservado", Lnln.TiposReservados.Contains(tipo) ? true : null)
                .Com("compartilhado", repetidos.Any(r => r.Contains(g.Key)) ? true : null)
                .Com("anteriores", antes.Length > 0 ? antes : null);
        })]);
        return new Registro(caminho, chave, avisar);
    }

    private static void Estrear(string caminho, IReadOnlyList<Item> itens) => ComTrava(caminho, () =>
    {
        if (Path.Exists(caminho))
            throw new InvalidOperationException($"{caminho} já existe. Nada foi alterado.");
        Gravar(caminho, new Estado(true, itens));
        return 0;
    });

    private Estado Ler()
    {
        if (!File.Exists(caminho))
            throw new RegistroAusenteException(caminho);
        using var documento = JsonDocument.Parse(File.ReadAllText(caminho));
        var dados = documento.RootElement;
        RecusarConflito(dados);
        var hifen = !dados.TryGetProperty("hifen", out var h) || h.GetBoolean();
        return new Estado(hifen, [.. dados.GetProperty("tipos").EnumerateArray().Select(Item.De)]);
    }

    /// <summary>Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira.</summary>
    private static T ComTrava<T>(string caminho, Func<T> acao)
    {
        var trava = caminho + ".trava";
        var limite = DateTime.UtcNow + EsperaTrava;
        while (true)
        {
            try
            {
                new FileStream(trava, FileMode.CreateNew).Dispose();
                break;
            }
            catch (Exception erro) when (erro is IOException and not DirectoryNotFoundException or UnauthorizedAccessException)
            {
                if (DateTime.UtcNow > limite || (erro is UnauthorizedAccessException && !File.Exists(trava)))
                {
                    if (!File.Exists(trava))
                        throw;
                    throw new InvalidOperationException($"Outro processo está registrando tipos. Se não houver nenhum, apague {trava}.");
                }
                Thread.Sleep(50);
            }
        }
        try
        {
            return acao();
        }
        finally
        {
            File.Delete(trava);
        }
    }

    private static void RecusarConflito(JsonElement dados)
    {
        var problemas = Conferir(dados);
        if (problemas.Count > 0)
            throw new RegistroInvalidoException(problemas);
    }

    private static void Gravar(string caminho, Estado e)
    {
        var lista = e.Itens.Count == 0 ? "[]" : "[\n" + string.Join(",\n", e.Itens.Select(i => "    " + i.Json())) + "\n  ]";
        var texto = $"{{\n  \"versao\": \"{Lnln.Versao}\",\n  \"hifen\": {(e.Hifen ? "true" : "false")},\n  \"tipos\": {lista}\n}}\n";
        using (var documento = JsonDocument.Parse(texto))
            RecusarConflito(documento.RootElement); // nada com conflito chega ao arquivo
        File.WriteAllText(caminho + ".novo", texto);
        File.Move(caminho + ".novo", caminho, overwrite: true);
    }

    // ------------------------------------------------------------ conferência
    private static bool Bool(JsonElement e) => e.ValueKind is JsonValueKind.True or JsonValueKind.False;

    private static bool ItemBemFormado(JsonElement item)
    {
        if (item.ValueKind != JsonValueKind.Object)
            return false;
        foreach (var nome in item.EnumerateObject().Select(p => p.Name))
        {
            var v = item.GetProperty(nome);
            var certo = nome switch
            {
                "classe" or "tipo" => v.ValueKind == JsonValueKind.String,
                "hifen" => Bool(v),
                "reservado" or "compartilhado" => v.ValueKind == JsonValueKind.True,
                "anteriores" => v.ValueKind == JsonValueKind.Array && v.GetArrayLength() > 0 && v.EnumerateArray().All(t => t.ValueKind == JsonValueKind.String),
                _ => false,
            };
            if (!certo)
                return false;
        }
        if (!item.TryGetProperty("classe", out _) || !item.TryGetProperty("tipo", out var tipo))
            return false;
        // os anteriores não se repetem nem incluem o tipo atual
        return !item.TryGetProperty("anteriores", out var antes)
            || antes.EnumerateArray().Select(t => t.GetString()).Append(tipo.GetString()).Distinct().Count() == antes.GetArrayLength() + 1;
    }

    /// <summary>Todos os problemas do registro, na ordem em que aparecem. Lista vazia = registro íntegro.</summary>
    public static IReadOnlyList<Problema> Conferir(JsonElement registro)
    {
        if (registro.ValueKind != JsonValueKind.Object
            || !registro.TryGetProperty("versao", out var versao) || versao.ValueKind != JsonValueKind.String || versao.GetString() != Lnln.Versao
            || !registro.TryGetProperty("tipos", out var tipos) || tipos.ValueKind != JsonValueKind.Array
            || (registro.TryGetProperty("hifen", out var hifen) && !Bool(hifen))
            || registro.EnumerateObject().Any(p => p.Name is not ("versao" or "hifen" or "tipos")))
            return [new("ESTRUTURA_INVALIDA", $$"""esperado {"versao": "{{Lnln.Versao}}", "tipos": [...]} e, se quiser, "hifen": true ou false""")];
        var problemas = new List<Problema>();
        var porClasse = new Dictionary<string, string>();
        var donos = new Dictionary<string, (string Classe, bool Compartilha)>();
        foreach (var (i, elemento) in tipos.EnumerateArray().Select((e, i) => (i, e)))
        {
            if (!ItemBemFormado(elemento))
            {
                problemas.Add(new("ESTRUTURA_INVALIDA", $"item {i + 1}"));
                continue;
            }
            var item = Item.De(elemento);
            var (classe, tipo, compartilha) = (item.Classe, item.Tipo, item.Campo("compartilhado") is not null);
            if (!Lnln.Classe.IsMatch(classe))
                problemas.Add(new("CLASSE_INVALIDA", classe));
            if (!porClasse.TryAdd(classe, tipo))
                problemas.Add(new("CLASSE_DUPLICADA", $"{classe} aparece com {porClasse[classe]} e {tipo}"));
            var reservado = Lnln.TiposReservados.Contains(tipo);
            if (reservado != item.Campo("reservado") is not null && Lnln.Tipo.IsMatch(tipo))
                problemas.Add(new("TIPO_RESERVADO", $"{classe} usa {tipo} " + (reservado ? "sem a marca \"reservado\": true" : "marcado como reservado, mas ele é um tipo comum")));
            foreach (var t in item.Tipos)
            {
                if (!Lnln.Tipo.IsMatch(t))
                    problemas.Add(new("TIPO_INVALIDO", $"{classe} usa '{t}'"));
                donos.TryAdd(t, (classe, compartilha));
                var dono = donos[t];
                if (dono.Classe != classe && !Lnln.TiposReservados.Contains(t) && !(compartilha && dono.Compartilha))
                    problemas.Add(new("TIPO_DUPLICADO", $"{t} pertence a {dono.Classe} e a {classe}"));
            }
        }
        return problemas;
    }

    // ------------------------------------------------------------ tipos
    /// <summary>Classe e tipo atual, na ordem do registro.</summary>
    public IReadOnlyList<(string Classe, string Tipo)> Tipos => [.. estado.Itens.Select(i => (i.Classe, i.Tipo))];

    /// <summary>Tipo atual de uma classe registrada; KeyNotFoundException se ela não estiver no registro.</summary>
    public string Tipo(string classe) => estado.Item(classe).Tipo;

    /// <summary>Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.</summary>
    public IReadOnlyList<string> Anteriores(string classe) => estado.Item(classe).Anteriores;

    /// <summary>Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.</summary>
    public IReadOnlyList<string> Classes(string? valor) => estado.Classes(valor);

    /// <summary>Verdadeiro se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).</summary>
    public bool UsaTabelaUnica(string classe) => estado.Item(classe).TabelaUnica;

    /// <summary>
    /// Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
    ///
    /// Sem <paramref name="reservado"/>, o tipo é sorteado; se o sorteado já tiver dono, avisa e sorteia o próximo. Com ele ("Z6" a
    /// "Z9"), usa esse tipo, que pode já servir a outras classes.
    /// </summary>
    public string Registrar(string classe, string? reservado = null)
    {
        if (reservado is not null && !Lnln.TiposReservados.Contains(reservado))
            throw new ArgumentException($"{reservado} não é um tipo reservado. Só {string.Join(", ", Lnln.TiposReservados)} podem ser escolhidos.");
        return ComTrava(caminho, () =>
        {
            var atual = estado = Ler(); // outro processo pode ter gravado desde a abertura
            if (atual.Procurar(classe) is { } existente)
                return reservado is null || reservado == existente.Tipo ? existente.Tipo
                    : throw new ArgumentException($"{classe} já tem o tipo {existente.Tipo}, que não pode mudar.");
            Item novo;
            if (reservado is not null)
            {
                var outras = atual.Classes(reservado);
                if (outras.Count > 0)
                    avisar($"Aviso: {reservado} também é o tipo de {string.Join(", ", outras)}. A tabela única impede códigos iguais entre elas.");
                novo = Item.Novo(classe, reservado).Com("reservado", true);
            }
            else
            {
                novo = Item.Novo(classe, Lnln.SortearTipo(classe, atual.Itens.SelectMany(i => i.Tipos), chave, t =>
                    avisar($"Aviso: {t} já pertence a {atual.Classes(t)[^1]}. Sorteando o próximo tipo para {classe}.")));
            }
            Mudar(atual with { Itens = [.. atual.Itens, novo] });
            return novo.Tipo;
        });
    }

    /// <summary>Grava o arquivo e só depois troca o estado em memória.</summary>
    private void Mudar(Estado novo)
    {
        Gravar(caminho, novo);
        estado = novo;
    }

    // ------------------------------------------------------------ códigos
    public string Gerar(string classe) => Lnln.Gerar(Tipo(classe), chave);

    /// <summary>
    /// Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes. <paramref name="gravar"/> recebe o código e se ele
    /// também vai para a tabela única. Deve, numa só transação, inserir na tabela da classe e, se for o caso, em lnln_emitido;
    /// devolve false (com a transação desfeita) quando a restrição de unicidade recusar. Outros erros do banco devem ser lançados.
    /// </summary>
    public string Emitir(string classe, Func<string, bool, bool> gravar) =>
        EmitirAsync(classe, (codigo, unica) => Task.FromResult(gravar(codigo, unica))).GetAwaiter().GetResult(); // nunca espera: já vem pronto

    /// <summary>O mesmo que Emitir, para gravação assíncrona.</summary>
    public async Task<string> EmitirAsync(string classe, Func<string, bool, Task<bool>> gravar)
    {
        for (var i = 0; i < 5; i++)
        {
            var codigo = Gerar(classe);
            if (await gravar(codigo, UsaTabelaUnica(classe)).ConfigureAwait(false))
                return codigo;
        }
        throw new InvalidOperationException($"5 códigos seguidos de {classe} já existiam. Verifique o gerador e o banco.");
    }

    /// <summary>Valida a estrutura. Se o tipo não for da classe (ou, sem classe, de nenhuma), só avisa.</summary>
    public Resultado Validar(string? valor, string? classe = null) =>
        Lnln.Validar(valor, classe is null ? estado.Itens.SelectMany(i => i.Tipos) : estado.Item(classe).Tipos);

    // ------------------------------------------------------------ exibição
    /// <summary>
    /// Exibição com ou sem hífen: sem <paramref name="classe"/>, muda o padrão geral; com ela, só o dela (null volta a seguir o
    /// geral). Pode mudar a qualquer momento, porque não altera nenhum código gravado.
    /// </summary>
    public void DefinirHifen(bool? hifen, string? classe = null)
    {
        if (classe is null && hifen is null)
            throw new ArgumentException("O padrão geral precisa ser com ou sem hífen.");
        ComTrava(caminho, () =>
        {
            var atual = Ler();
            var item = classe is null ? null : atual.Item(classe);
            Mudar(item is null ? atual with { Hifen = hifen!.Value }
                : atual with { Itens = [.. atual.Itens.Select(i => i == item ? i.Com("hifen", hifen) : i)] });
            return 0;
        });
    }

    /// <summary>O que vale para a classe: a configuração dela ou, se não houver, a geral.</summary>
    public bool MostraHifen(string? classe = null) => (classe is null ? null : estado.Procurar(classe)?.Hifen) ?? estado.Hifen;

    /// <summary>
    /// Código como deve aparecer na tela. Sem <paramref name="classe"/>, ela é deduzida do tipo; num tipo com várias classes não há
    /// como deduzir, e vale a configuração geral.
    /// </summary>
    public string Exibir(string valor, string? classe = null)
    {
        var possiveis = Classes(valor);
        return Lnln.Formatar(valor, MostraHifen(classe ?? (possiveis.Count == 1 ? possiveis[0] : null)));
    }
}
