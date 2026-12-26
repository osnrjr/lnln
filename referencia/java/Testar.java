// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Testes do motor e do registro, os mesmos de ../python/test_lnln.py.  Rodar, com Java 22 ou mais novo:  java Testar.java

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.NoSuchElementException;
import java.util.function.Consumer;
import java.util.stream.IntStream;
import java.util.stream.Stream;
import lnln.Comando;
import lnln.Json;
import lnln.Lnln;
import lnln.Registro;

public class Testar {
    private static final Consumer<String> CALADO = texto -> { };
    private static Map<String, Object> vetores;
    private static String chave;
    private static String exemplo;

    @SuppressWarnings("unchecked")
    private static Map<String, Object> mapa(Object valor) {
        return (Map<String, Object>) valor;
    }

    @SuppressWarnings("unchecked")
    private static List<String> textos(Object valor) {
        return (List<String>) valor;
    }

    private static List<Map<String, Object>> casos(String nome) {
        return ((List<?>) vetores.get(nome)).stream().map(Testar::mapa).toList();
    }

    private static String texto(Map<String, Object> caso, String nome) {
        return (String) caso.get(nome);
    }

    private static List<String> erros(Object registro) {
        return Registro.conferir(registro).stream().map(Registro.Problema::erro).toList();
    }

    public static void main(String[] args) throws Exception {
        if (args.length > 0 && args[0].equals("--filho")) {
            filho(Path.of(args[1]), args[2], args[3]);
            return;
        }
        vetores = mapa(MiniTeste.vetores());
        chave = (String) vetores.get("chave_de_teste");
        exemplo = texto(casos("validos").get(0), "canonico");
        motor();
        registro();
        MiniTeste.resumo();
    }

    // ---------------------------------------------------------------- motor
    private static void motor() {
        MiniTeste.teste("constantes normativas iguais às dos vetores", () -> {
            MiniTeste.igual(Lnln.VERSAO, vetores.get("versao_especificacao"));
            MiniTeste.igual(Lnln.PESOS.stream().map(Integer::longValue).toList(), vetores.get("pesos"));
            MiniTeste.igual((long) Lnln.MODULO, vetores.get("modulo"));
            MiniTeste.igual(Lnln.TIPOS_RESERVADOS, vetores.get("tipos_reservados"));
            MiniTeste.igual(Lnln.POR_TIPO, (long) Math.pow(Lnln.PARES, 6));
        });

        MiniTeste.teste("vetores válidos", () -> {
            for (var v : casos("validos")) {
                String canonico = texto(v, "canonico");
                String formatado = texto(v, "formatado");
                MiniTeste.igual(Lnln.montar(texto(v, "dados_14")), canonico);
                MiniTeste.igual(Lnln.formatar(canonico), formatado);
                MiniTeste.igual(Lnln.extrairTipo(formatado), v.get("tipo"));
                MiniTeste.igual(Lnln.extrairDados(formatado), v.get("dados_14"));
                MiniTeste.igual(Lnln.validar(formatado), new Lnln.Resultado(true, null, canonico, null));
                MiniTeste.igual(Long.toString(Lnln.paraInteiro(formatado)), v.get("inteiro"));
                MiniTeste.igual(Lnln.deInteiro(Long.parseLong(texto(v, "inteiro"))), canonico);
            }
            MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.paraInteiro("X"));
            MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.deInteiro(Lnln.PARES * Lnln.POR_TIPO));
            MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.deInteiro(-1));
        });

        MiniTeste.teste("vetores inválidos com código de erro", () -> {
            for (var v : casos("invalidos")) {
                MiniTeste.igual(Lnln.validar(texto(v, "entrada")).erro(), v.get("erro"));
            }
            MiniTeste.igual(Lnln.validar(null).erro(), Lnln.TAMANHO_INVALIDO);
        });

        MiniTeste.teste("normalização e tipo esperado", () -> {
            for (var v : casos("normalizacao")) {
                MiniTeste.igual(Lnln.validar(texto(v, "entrada")).canonico(), v.get("canonico"));
            }
            for (var v : casos("tipo_esperado")) {
                var r = v.get("tipo_esperado") instanceof String t ? Lnln.validar(texto(v, "entrada"), t) : Lnln.validar(texto(v, "entrada"), textos(v.get("tipo_esperado")));
                MiniTeste.igual(Arrays.asList(r.valido(), r.aviso()), Arrays.asList(true, v.get("aviso")));
            }
            for (String tipo : List.of("", "q9", "Q9\n")) {
                MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.validar(exemplo, tipo));
            }
        });

        MiniTeste.teste("o idioma do sistema não muda a normalização", () -> {
            Locale antes = Locale.getDefault();
            try {
                Locale.setDefault(Locale.forLanguageTag("tr")); // em turco, "i" viraria "İ"
                MiniTeste.igual(Lnln.normalizar("i1-ıİ"), "I1");
            } finally {
                Locale.setDefault(antes);
            }
        });

        MiniTeste.teste("toda troca de um caractere e toda transposição são detectadas", () -> {
            for (var v : casos("validos")) {
                String s = texto(v, "canonico");
                for (int i = 0; i < 16; i++) {
                    for (char ch : (Lnln.LETRAS + Lnln.DIGITOS + "0").toCharArray()) {
                        if (ch != s.charAt(i)) {
                            MiniTeste.igual(Lnln.validar(s.substring(0, i) + ch + s.substring(i + 1)).valido(), false);
                        }
                    }
                    for (int j = i + 1; j < 16; j++) {
                        if (s.charAt(i) != s.charAt(j)) {
                            char[] t = s.toCharArray();
                            t[i] = s.charAt(j);
                            t[j] = s.charAt(i);
                            MiniTeste.igual(Lnln.validar(new String(t)).valido(), false);
                        }
                    }
                }
            }
        });

        MiniTeste.teste("tipos e identificadores derivados da chave", () -> {
            for (var v : casos("derivacao_tipo")) {
                MiniTeste.igual(Lnln.sortearTipo(texto(v, "classe"), textos(v.get("usados")), chave, CALADO), v.get("tipo"));
            }
            var outra = mapa(vetores.get("derivacao_tipo_outra_chave"));
            for (Object v : (List<?>) outra.get("tipos")) {
                MiniTeste.igual(Lnln.sortearTipo(texto(mapa(v), "classe"), List.of(), texto(outra, "chave"), CALADO), mapa(v).get("tipo"));
            }
            for (var v : casos("derivacao_id")) {
                MiniTeste.igual(Lnln.gerar(texto(v, "tipo"), chave, HexFormat.of().parseHex(texto(v, "sorteio_hex"))), v.get("canonico"));
            }
            List<String> todos = Lnln.tiposSorteaveis();
            MiniTeste.igual(new HashSet<>(todos).size(), 230);
            MiniTeste.igual(Lnln.TIPOS_RESERVADOS.stream().anyMatch(todos::contains), false);
            MiniTeste.casa("cheio", MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.sortearTipo("pedido", todos, chave, CALADO)).getMessage());
            MiniTeste.igual(Lnln.sortearTipo("pedido", todos.subList(1, 230), chave, CALADO), "A1");
        });

        MiniTeste.teste("registro: cada conflito é apontado", () -> {
            for (var v : casos("registros")) {
                MiniTeste.igual(erros(v.get("registro")), v.get("erros"));
            }
            MiniTeste.igual(erros(null), List.of("ESTRUTURA_INVALIDA"));
        });

        MiniTeste.teste("geração: válidos, sem repetir, tipo preservado", () -> {
            var codigos = new HashSet<String>();
            for (int i = 0; i < 300; i++) {
                codigos.add(Lnln.gerar("R1", chave));
            }
            MiniTeste.igual(codigos.size(), 300);
            for (String codigo : codigos) {
                MiniTeste.igual(Lnln.validar(codigo, "R1"), new Lnln.Resultado(true, null, codigo, null));
            }
            for (String tipo : Arrays.asList("R0", "1R", "r1", "R", "R11", "11", "", "R1\n", null)) {
                MiniTeste.recusa(IllegalArgumentException.class, () -> Lnln.gerar(tipo, chave));
            }
        });

        MiniTeste.teste("chave obrigatória, sem padrão, e nunca exibida", () -> {
            String quase = chave.substring(1) + "g";
            List<String> ruins = new ArrayList<>(List.of("", "abc", chave.substring(1), quase, chave + "\n"));
            if (System.getenv(Lnln.VARIAVEL_CHAVE) == null) {
                ruins.add(null); // sem chave e sem a variável de ambiente
            }
            for (String ruim : ruins) {
                var erro = MiniTeste.recusa(Lnln.ChaveInvalida.class, () -> Lnln.gerar("R1", ruim));
                MiniTeste.igual(erro.toString().contains(quase.substring(0, 8)), false);
            }
            MiniTeste.casa("^[0-9a-f]{64}$", Lnln.novaChave());
        });

        MiniTeste.teste("candidatos de correção incluem o original", () -> {
            String errado = exemplo.substring(0, 15) + (exemplo.endsWith("1") ? "2" : "1");
            MiniTeste.igual(Lnln.candidatosCorrecao(errado).contains(exemplo), true);
            MiniTeste.igual(Lnln.candidatosCorrecao(exemplo), List.of());
        });

        MiniTeste.teste("JSON: lê o que é válido e recusa o resto", () -> {
            String certo = "{\"a\": [1, -2.5, true, null, \"é\\\"\\\\\\n\"], \"b\": {}}";
            MiniTeste.igual(Json.escrever(Json.ler(certo)), certo);
            MiniTeste.igual(Json.ler(" \"\\u00e9\\/\" "), "é/");
            for (String ruim : List.of("", "{", "[1,]", "{\"a\" 1}", "01", "\"\\x\"", "\"\\u12\"", "\"a", "\"\n\"", "tru", "1 2", "[".repeat(5000))) {
                MiniTeste.recusa(IllegalArgumentException.class, () -> Json.ler(ruim));
            }
        });
    }

    // ---------------------------------------------------------------- registro
    private interface ComPasta {
        void rodar(Path arquivo, Path pasta) throws Throwable;
    }

    /** Teste numa pasta temporária. */
    private static void naPasta(String nome, ComPasta corpo) {
        MiniTeste.teste(nome, () -> {
            Path pasta = Files.createTempDirectory("lnln-");
            try {
                corpo.rodar(pasta.resolve("tipos.json"), pasta);
            } finally {
                for (String a : arquivos(pasta)) {
                    Files.delete(pasta.resolve(a));
                }
                Files.delete(pasta);
            }
        });
    }

    private static List<String> arquivos(Path pasta) throws IOException {
        try (Stream<Path> lista = Files.list(pasta)) {
            return lista.map(p -> p.getFileName().toString()).sorted().toList();
        }
    }

    private static Registro criar(Path arquivo) {
        return Registro.criar(arquivo, chave, CALADO);
    }

    private static Registro abrir(Path arquivo) {
        return new Registro(arquivo, chave, CALADO);
    }

    private static List<String[]> pares(String... valores) {
        return IntStream.range(0, valores.length / 2).mapToObj(i -> new String[] {valores[2 * i], valores[2 * i + 1]}).toList();
    }

    private static void registro() {
        naPasta("registrar é estável e não repete; esgotado, falha sem usar reservado", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            List<String> tipos = IntStream.range(0, 230).mapToObj(i -> r.registrar("classe_" + i)).toList();
            MiniTeste.igual(tipos.stream().sorted().toList(), Lnln.tiposSorteaveis());
            MiniTeste.casa("cheio.*escolha um reservado", MiniTeste.recusa(IllegalArgumentException.class, () -> r.registrar("mais_uma")).getMessage());
            Registro reaberto = new Registro(arquivo, Lnln.novaChave(), CALADO); // outra chave não muda o que já existe
            MiniTeste.igual(List.copyOf(reaberto.tipos().values()), tipos);
            MiniTeste.igual(reaberto.registrar("classe_7"), tipos.get(7));
            MiniTeste.igual(List.of(r.registrar("extra_1", "Z6"), r.registrar("extra_2", "Z6")), List.of("Z6", "Z6"));
        });

        naPasta("trocar ou perder a chave não afeta o que já foi distribuído", (arquivo, pasta) -> {
            Registro antes = criar(arquivo);
            Map<String, String> ids = new LinkedHashMap<>();
            for (int i = 0; i < 40; i++) {
                antes.registrar("classe_" + i);
                ids.put("classe_" + i, antes.gerar("classe_" + i));
            }
            Registro depois = new Registro(arquivo, Lnln.novaChave(), CALADO);
            for (int i = 0; i < 40; i++) {
                depois.registrar("nova_" + i);
            }
            MiniTeste.igual(new HashSet<>(depois.tipos().values()).size(), 80);
            ids.forEach((classe, id) -> {
                MiniTeste.igual(depois.tipo(classe), antes.tipo(classe));
                MiniTeste.igual(depois.validar(id, classe).aviso(), null);
            });
            MiniTeste.igual(new Registro(arquivo, "", CALADO).registrar("classe_0"), antes.tipo("classe_0"));
        });

        naPasta("tipo com dono: avisa e sorteia o próximo", (arquivo, pasta) -> {
            var tipos = casos("derivacao_tipo").stream().filter(v -> v.get("classe").equals("pedido")).map(v -> texto(v, "tipo")).toList();
            Files.writeString(arquivo, "{\"versao\": \"1.0.2\", \"tipos\": [{\"classe\": \"antiga\", \"tipo\": \"" + tipos.get(0) + "\"}]}");
            List<String> avisos = new ArrayList<>();
            MiniTeste.igual(new Registro(arquivo, chave, avisos::add).registrar("pedido"), tipos.get(1));
            MiniTeste.casa(tipos.get(0) + " já pertence a antiga", avisos.get(0));
        });

        naPasta("reservado: só por escolha, serve a várias classes, e o ID ainda depende da chave", (arquivo, pasta) -> {
            List<String> avisos = new ArrayList<>();
            Registro semChave = Registro.criar(arquivo, "", avisos::add); // escolher não sorteia, então não usa a chave
            MiniTeste.igual(semChave.registrar("sistema", "Z9"), "Z9");
            MiniTeste.casa("\"reservado\": true", Files.readString(arquivo));
            for (var par : pares("sistema", "Z8", "outra", "A1", "outra", "Z5")) {
                MiniTeste.recusa(IllegalArgumentException.class, () -> semChave.registrar(par[0], par[1]));
            }
            semChave.registrar("auditoria", "Z9");
            MiniTeste.casa("Z9 também é o tipo de sistema.*tabela única", avisos.get(0));
            MiniTeste.recusa(Lnln.ChaveInvalida.class, () -> semChave.gerar("sistema"));
            String id = abrir(arquivo).gerar("sistema");
            MiniTeste.igual(abrir(arquivo).classes(id), List.of("sistema", "auditoria"));
            MiniTeste.igual(abrir(arquivo).validar(id, "auditoria").aviso(), null);
        });

        naPasta("registros simultâneos, em processos e em threads, não se perdem", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            List<Process> processos = new ArrayList<>();
            for (int n = 0; n < 3; n++) {
                processos.add(novoFilho(arquivo, n));
            }
            for (Process p : processos) {
                MiniTeste.igual(p.inputReader().readLine(), "pronto"); // todos abriram o arquivo vazio
            }
            for (Process p : processos) {
                p.getOutputStream().write('\n');
                p.getOutputStream().close();
            }
            List<Thread> threads = IntStream.range(0, 2).mapToObj(n -> new Thread(() -> IntStream.range(0, 10).forEach(i -> r.registrar("t" + n + "_" + i)))).toList();
            threads.forEach(Thread::start);
            for (Thread t : threads) {
                t.join();
            }
            for (Process p : processos) {
                MiniTeste.igual(p.waitFor(), 0);
            }
            var tipos = abrir(arquivo).tipos();
            MiniTeste.igual(List.of(tipos.size(), new HashSet<>(tipos.values()).size()), List.of(50, 50));
            MiniTeste.igual(arquivos(pasta), List.of("tipos.json"));
        });

        naPasta("trava de outro processo: espera, e não atropela", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            Path trava = Files.createFile(pasta.resolve("tipos.json.trava"));
            Thread t = new Thread(() -> r.registrar("pedido"));
            t.start();
            t.join(300);
            MiniTeste.igual(List.of(t.isAlive(), abrir(arquivo).tipos().size()), List.of(true, 0));
            Files.delete(trava);
            t.join();
            MiniTeste.igual(abrir(arquivo).tipos().size(), 1);
        });

        naPasta("trava abandonada é apontada", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            Files.createFile(pasta.resolve("tipos.json.trava"));
            long espera = Registro.esperaTrava;
            Registro.esperaTrava = 0;
            try {
                MiniTeste.casa("apague .*trava", MiniTeste.recusa(IllegalStateException.class, () -> r.registrar("pedido")).getMessage());
            } finally {
                Registro.esperaTrava = espera;
            }
            MiniTeste.igual(abrir(arquivo).tipos(), Map.of());
        });

        naPasta("gerar, validar e emitir por classe", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            r.registrar("pedido");
            r.registrar("cliente");
            r.registrar("sistema", "Z9");
            String id = r.gerar("pedido");
            MiniTeste.igual(Arrays.asList(r.validar(id).aviso(), r.validar(id, "pedido").aviso()), Arrays.asList(null, null));
            MiniTeste.igual(r.classes(id), List.of("pedido"));
            MiniTeste.igual(r.validar(id, "cliente"), new Lnln.Resultado(true, null, id, Lnln.TIPO_DIFERENTE));
            MiniTeste.recusa(NoSuchElementException.class, () -> r.gerar("nao_registrada"));
            List<String> recebidos = new ArrayList<>();
            String emitido = r.emitir("sistema", (codigo, unica) -> {
                MiniTeste.igual(unica, true);
                recebidos.add(codigo);
                return recebidos.size() == 3;
            });
            MiniTeste.igual(List.of(new HashSet<>(recebidos).size(), recebidos.get(2)), List.of(3, emitido));
            MiniTeste.casa("já existiam", MiniTeste.recusa(IllegalStateException.class, () -> r.emitir("pedido", (c, u) -> false)).getMessage());
            int[] vezes = {0};
            MiniTeste.recusa(IOException.class, () -> r.emitir("pedido", (c, u) -> {
                vezes[0]++;
                throw new IOException("banco");
            }));
            MiniTeste.igual(vezes[0], 1); // outro erro do banco não é colisão
        });

        naPasta("registro ausente: para, orienta e não cria outro sozinho", (arquivo, pasta) -> {
            MiniTeste.casa("git.*refazer.*novo", MiniTeste.recusa(Registro.RegistroAusente.class, () -> abrir(arquivo)).getMessage());
            Registro r = criar(arquivo);
            r.registrar("pedido");
            Files.delete(arquivo); // sumiu com o sistema aberto
            MiniTeste.recusa(Registro.RegistroAusente.class, () -> r.registrar("cliente"));
            MiniTeste.igual(arquivos(pasta), List.of());
            criar(arquivo);
            MiniTeste.casa("já existe", MiniTeste.recusa(IllegalStateException.class, () -> criar(arquivo)).getMessage());
        });

        naPasta("refazer pelos códigos gravados, sem a chave", (arquivo, pasta) -> {
            Registro original = criar(arquivo);
            for (int i = 0; i < 20; i++) {
                original.registrar("classe_" + i);
            }
            original.registrar("sistema", "Z9");
            original.registrar("auditoria", "Z9");
            List<String[]> gravados = new ArrayList<>();
            for (String c : original.tipos().keySet()) {
                gravados.addAll(pares(c, original.gerar(c), c, Lnln.formatar(original.gerar(c))));
            }
            String texto = Files.readString(arquivo);
            Files.delete(arquivo);
            Registro.refazer(arquivo, gravados, Map.of(), false);
            MiniTeste.igual(Files.readString(arquivo), texto);
            MiniTeste.casa("já existe", MiniTeste.recusa(IllegalStateException.class, () -> Registro.refazer(arquivo, gravados, Map.of(), false)).getMessage());
        });

        naPasta("refazer só grava depois das decisões", (arquivo, pasta) -> {
            var gravados = pares("pedido", "Q9", "pedido", "B3", "cliente", "B3", "produto", "E5");
            MiniTeste.casa("pedido tem os tipos Q9, B3.*B3 está em pedido, cliente",
                    MiniTeste.recusa(IllegalArgumentException.class, () -> Registro.refazer(arquivo, gravados, Map.of(), false)).getMessage());
            for (var atuais : List.of(Map.of("pedido", "A1"), Map.of("nao_existe", "Q9", "pedido", "Q9"))) {
                MiniTeste.casa("não é um tipo de", MiniTeste.recusa(IllegalArgumentException.class, () -> Registro.refazer(arquivo, gravados, atuais, true)).getMessage());
            }
            for (String ruim : List.of("Q9N5-S3F4-V6F3-Z3K6", "K12WF22MT5RQ7L", "")) {
                MiniTeste.casa("Código inválido em pedido",
                        MiniTeste.recusa(IllegalArgumentException.class, () -> Registro.refazer(arquivo, pares("pedido", ruim), Map.of(), false)).getMessage());
            }
            MiniTeste.igual(arquivos(pasta), List.of());
            Registro.refazer(arquivo, gravados, Map.of("pedido", "Q9"), true);
            Registro r = abrir(arquivo);
            MiniTeste.igual(r.tipos(), Map.of("pedido", "Q9", "cliente", "B3", "produto", "E5"));
            MiniTeste.igual(r.anteriores("pedido"), List.of("B3"));
            MiniTeste.igual(Stream.of("pedido", "cliente", "produto").map(r::usaTabelaUnica).toList(), List.of(true, true, false));
            MiniTeste.igual(r.validar(Lnln.montar("B3" + "A1".repeat(6)), "pedido").aviso(), null); // tipo antigo segue reconhecido
            for (int i = 0; i < 227; i++) {
                r.registrar("classe_" + i); // Q9, B3 e E5 nunca voltam ao sorteio
            }
            for (String t : List.of("Q9", "B3", "E5")) {
                MiniTeste.igual(r.tipos().values().stream().filter(t::equals).count(), 1L);
            }
        });

        naPasta("hífen geral e por classe, sem mudar o que se grava", (arquivo, pasta) -> {
            Registro r = criar(arquivo);
            r.registrar("pedido");
            r.registrar("cliente");
            r.definirHifen(false);
            r.definirHifen("pedido", true);
            r.registrar("produto"); // registrar não apaga a configuração
            MiniTeste.igual(Stream.of("pedido", "cliente", "produto").map(abrir(arquivo)::mostraHifen).toList(), List.of(true, false, false));
            MiniTeste.igual(abrir(arquivo).mostraHifen(), false);
            String id = r.gerar("pedido");
            MiniTeste.igual(Lnln.CANONICA.matcher(id).matches(), true);
            MiniTeste.igual(r.exibir(id), Lnln.formatar(id));
            r.definirHifen("pedido", null);
            MiniTeste.igual(r.exibir(id), id);
            MiniTeste.recusa(NoSuchElementException.class, () -> r.definirHifen("nao_registrada", true));
            for (var v : casos("exibicao")) {
                Files.writeString(arquivo, Json.escrever(v.get("registro")));
                String entrada = texto(v, "entrada");
                String classe = texto(v, "classe");
                MiniTeste.igual(classe == null ? abrir(arquivo).exibir(entrada) : abrir(arquivo).exibir(entrada, classe), v.get("exibido"));
            }
        });

        naPasta("recusa abrir arquivo com conflito ou que não é JSON", (arquivo, pasta) -> {
            var ruim = casos("registros").stream().filter(v -> textos(v.get("erros")).contains("TIPO_DUPLICADO")).findFirst().orElseThrow();
            Files.writeString(arquivo, Json.escrever(ruim.get("registro")));
            MiniTeste.casa("TIPO_DUPLICADO", MiniTeste.recusa(Registro.RegistroInvalido.class, () -> abrir(arquivo)).getMessage());
            Files.writeString(arquivo, "{");
            MiniTeste.recusa(IllegalArgumentException.class, () -> abrir(arquivo));
        });

        naPasta("linha de comando", Testar::linhaDeComando);
    }

    private record Saida(int codigo, String texto) {
    }

    private static Saida rodar(Object... args) {
        var bytes = new ByteArrayOutputStream();
        var saida = new PrintStream(bytes, true, StandardCharsets.UTF_8);
        int codigo = Comando.rodar(Arrays.stream(args).map(String::valueOf).toArray(String[]::new), saida, saida);
        return new Saida(codigo, bytes.toString(StandardCharsets.UTF_8));
    }

    private static void linhaDeComando(Path arquivo, Path pasta) throws IOException {
        Path env = Files.writeString(pasta.resolve(".env"), "OUTRA=1\nLNLN_CHAVE=\"" + chave + "\"\n");
        Path csv = pasta.resolve("codigos.csv");
        MiniTeste.casa("Registro não encontrado", rodar("registrar", arquivo, "pedido", "--env", env).texto());
        MiniTeste.igual(List.of(rodar("novo", arquivo).codigo(), rodar("novo", arquivo).codigo()), List.of(0, 1));
        MiniTeste.igual(rodar("registrar", arquivo, "pedido", "cliente", "--env", env).codigo(), 0);
        MiniTeste.casa("2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma", rodar("conferir", arquivo).texto());
        MiniTeste.igual(rodar("registrar", arquivo, "um", "dois", "--reservado", "Z7").codigo(), 1);
        MiniTeste.casa("Z7 sistema \\(reservado; tabela única\\)", rodar("registrar", arquivo, "sistema", "--reservado=Z7").texto());
        MiniTeste.casa("cliente sem hífen", rodar("hifen", arquivo, "nao").texto());
        MiniTeste.casa("pedido com hífen\n.. cliente sem hífen", rodar("hifen", arquivo, "sim", "pedido").texto());
        MiniTeste.igual(rodar("hifen", arquivo, "sim", "nao_existe").codigo(), 1);
        MiniTeste.igual(rodar("hifen", arquivo, "geral").codigo(), 1);
        MiniTeste.casa("^LNLN_CHAVE=[0-9a-f]{64}\n$", rodar("chave").texto());
        for (Object[] errado : new Object[][] {{}, {"nada"}, {"novo"}, {"hifen", arquivo, "talvez"}, {"listar", arquivo, "--env", env}, {"registrar", arquivo, "x", "--env"}}) {
            MiniTeste.igual(rodar(errado).codigo(), 2);
        }
        Files.writeString(arquivo, Files.readString(arquivo).replace("cliente", "pedido"));
        MiniTeste.igual(rodar("conferir", arquivo).codigo(), 1);
        Files.delete(arquivo);
        Files.writeString(csv, "pedido,Q9\r\npedido, B3\n\"cliente\",B3\n");
        MiniTeste.igual(rodar("refazer", arquivo, csv).codigo(), 1);
        MiniTeste.igual(rodar("refazer", arquivo, csv, "--atual", "pedido").codigo(), 2);
        MiniTeste.casa("Q9 pedido \\(tabela única; antes: B3\\)", rodar("refazer", arquivo, csv, "--atual", "pedido=Q9", "--compartilhar").texto());
        Files.delete(arquivo);
        for (String ruim : List.of("", "pedido\n", "classe,codigo\n")) {
            Files.writeString(csv, ruim);
            MiniTeste.igual(rodar("refazer", arquivo, csv).codigo(), 1);
        }
        MiniTeste.igual(Files.exists(arquivo), false);
    }

    /** Outro processo Java com este mesmo programa: pelo .java, se foi assim que ele começou, ou pelas classes compiladas. */
    private static Process novoFilho(Path arquivo, int n) throws IOException {
        List<String> comando = new ArrayList<>(List.of(Path.of(System.getProperty("java.home"), "bin", "java").toString()));
        var origem = Testar.class.getResource("Testar.class");
        boolean compilado = origem != null && origem.getProtocol().equals("file");
        comando.addAll(compilado ? List.of("-cp", System.getProperty("java.class.path"), "Testar") : List.of(MiniTeste.projeto().resolve("referencia/java/Testar.java").toString()));
        comando.addAll(List.of("--filho", arquivo.toString(), chave, Integer.toString(n)));
        return new ProcessBuilder(comando).redirectError(ProcessBuilder.Redirect.INHERIT).start();
    }

    private static void filho(Path arquivo, String chave, String n) throws IOException {
        Registro r = new Registro(arquivo, chave, CALADO);
        System.out.println("pronto");
        System.in.read();
        for (int i = 0; i < 10; i++) {
            r.registrar("p" + n + "_" + i);
        }
    }
}
