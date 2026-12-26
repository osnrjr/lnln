// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
package lnln;

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.NoSuchElementException;
import java.util.Set;
import java.util.function.Consumer;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Linha de comando do registro (veja o começo de Registro.java). Saída: 0 certo, 1 recusado, 2 comando escrito errado. */
public final class Comando {
    private static final int VARIOS = Integer.MAX_VALUE;

    /** Opções aceitas (true = pede valor), mínimo e máximo de argumentos. */
    private record Acao(Map<String, Boolean> opcoes, int minimo, int maximo) {
    }

    private static final Map<String, Acao> ACOES = new LinkedHashMap<>();

    static {
        ACOES.put("chave", new Acao(Map.of(), 0, 0));
        ACOES.put("novo", new Acao(Map.of(), 1, 1));
        ACOES.put("registrar", new Acao(Map.of("env", true, "reservado", true), 2, VARIOS));
        ACOES.put("refazer", new Acao(Map.of("atual", true, "compartilhar", false), 2, 2));
        ACOES.put("hifen", new Acao(Map.of(), 2, VARIOS));
        ACOES.put("conferir", new Acao(Map.of(), 1, 1));
        ACOES.put("listar", new Acao(Map.of(), 1, 1));
    }

    private static final Pattern LINHA_CHAVE = Pattern.compile("(?:export )?\\s*" + Lnln.VARIAVEL_CHAVE + "\\s*=(.*)");

    private static final class UsoIncorreto extends RuntimeException {
        UsoIncorreto(String mensagem) {
            super(mensagem);
        }
    }

    private Comando() {
    }

    /** Sempre UTF-8, seja qual for o idioma do sistema. */
    static PrintStream utf8(FileDescriptor destino) {
        return new PrintStream(new FileOutputStream(destino), true, StandardCharsets.UTF_8);
    }

    public static int rodar(String[] args, PrintStream saida, PrintStream erros) {
        try {
            executar(new ArrayList<>(List.of(args)), erros::println).forEach(linha -> saida.print(linha + "\n"));
            return 0;
        } catch (UsoIncorreto erro) {
            erros.println("Erro: " + erro.getMessage());
            return 2;
        } catch (IllegalArgumentException | IllegalStateException | NoSuchElementException | UncheckedIOException erro) {
            erros.println("Erro: " + erro.getMessage());
            return 1;
        }
    }

    private static List<String> executar(List<String> argv, Consumer<String> avisar) {
        String nome = argv.isEmpty() ? "" : argv.remove(0);
        Acao acao = ACOES.get(nome);
        if (acao == null) {
            throw new UsoIncorreto("Uso: java Registro.java " + String.join("|", ACOES.keySet()) + " ... (veja o começo do arquivo)");
        }
        Map<String, List<String>> opcoes = new HashMap<>();
        List<String> args = separar(argv, acao.opcoes(), opcoes);
        if (args.size() < acao.minimo() || args.size() > acao.maximo()) {
            throw new UsoIncorreto(nome + ": quantidade de argumentos incorreta (veja o começo de Registro.java)");
        }
        if (nome.equals("chave")) {
            return List.of(Lnln.VARIAVEL_CHAVE + "=" + Lnln.novaChave());
        }
        Path arquivo;
        try {
            arquivo = Path.of(args.remove(0));
        } catch (InvalidPathException erro) {
            throw new UsoIncorreto("caminho inválido");
        }
        if (nome.equals("novo")) {
            Registro.criar(arquivo, null, avisar);
            return List.of("Registro novo: " + arquivo + ". Versione este arquivo junto com o código.");
        }
        if (nome.equals("refazer")) {
            Registro.refazer(arquivo, lerCodigos(args.get(0)), paresAtuais(opcoes.getOrDefault("atual", List.of())), opcoes.containsKey("compartilhar"));
        }
        Registro registro = new Registro(arquivo, opcoes.containsKey("env") ? chaveDoEnv(opcoes.get("env").get(0)) : null, avisar);
        switch (nome) {
            case "registrar" -> {
                String reservado = opcoes.containsKey("reservado") ? opcoes.get("reservado").get(0) : null;
                if (reservado != null && args.size() > 1) {
                    throw new IllegalArgumentException("Com --reservado, informe uma classe por vez.");
                }
                args.forEach(classe -> registro.registrar(classe, reservado));
            }
            case "hifen" -> definirHifen(registro, args.remove(0), args);
            case "conferir" -> {
                return List.of(resumir(registro));
            }
            default -> { }
        }
        return registro.tipos().keySet().stream().map(classe -> descrever(registro, classe)).toList();
    }

    private static List<String> separar(List<String> argv, Map<String, Boolean> aceitas, Map<String, List<String>> opcoes) {
        List<String> args = new ArrayList<>();
        while (!argv.isEmpty()) {
            String a = argv.remove(0);
            if (!a.startsWith("--")) {
                args.add(a);
                continue;
            }
            String[] partes = a.substring(2).split("=", 2);
            String valor = partes.length > 1 ? partes[1] : null;
            Boolean pedeValor = aceitas.get(partes[0]);
            if (pedeValor == null || (!pedeValor && valor != null)) {
                throw new UsoIncorreto("opção desconhecida: " + a);
            }
            if (pedeValor && valor == null) {
                if (argv.isEmpty()) {
                    throw new UsoIncorreto("--" + partes[0] + " pede um valor");
                }
                valor = argv.remove(0);
            }
            opcoes.computeIfAbsent(partes[0], n -> new ArrayList<>()).add(valor);
        }
        return args;
    }

    private static void definirHifen(Registro registro, String escolha, List<String> classes) {
        if (!Set.of("sim", "nao", "geral").contains(escolha)) {
            throw new UsoIncorreto("hifen: use sim, nao ou geral");
        }
        Boolean hifen = escolha.equals("geral") ? null : (Boolean) escolha.equals("sim");
        if (classes.isEmpty()) {
            if (hifen == null) {
                throw new IllegalArgumentException("O padrão geral precisa ser com ou sem hífen.");
            }
            registro.definirHifen(hifen);
        }
        classes.forEach(classe -> registro.definirHifen(classe, hifen));
    }

    private static List<String> linhas(String caminho) {
        try {
            String texto = caminho.equals("-") ? new String(System.in.readAllBytes(), StandardCharsets.UTF_8) : Files.readString(Path.of(caminho));
            return texto.lines().toList();
        } catch (IOException erro) {
            throw new UncheckedIOException("Não foi possível ler " + caminho + ".", erro);
        }
    }

    /** A chave do arquivo ou, se não estiver nele, um texto vazio, que será recusado se for preciso sortear. */
    private static String chaveDoEnv(String caminho) {
        for (String linha : linhas(caminho)) {
            Matcher m = LINHA_CHAVE.matcher(linha);
            if (m.matches()) {
                return m.group(1).strip().replaceAll("^['\"]+|['\"]+$", "");
            }
        }
        return "";
    }

    private static List<String[]> lerCodigos(String origem) {
        List<String[]> pares = new ArrayList<>();
        for (String linha : linhas(origem)) {
            if (linha.isEmpty()) {
                continue;
            }
            String[] par = linha.split(",", -1); // nem classe nem código contêm vírgula
            if (par.length != 2) {
                throw new IllegalArgumentException(origem + ", linha " + (pares.size() + 1) + ": esperado \"classe,código\".");
            }
            for (int i = 0; i < 2; i++) {
                par[i] = par[i].strip().replaceAll("^\"(.*)\"$", "$1").strip();
            }
            pares.add(par);
        }
        if (pares.isEmpty()) {
            throw new IllegalArgumentException(origem + " está vazio: não há códigos para refazer o registro.");
        }
        return pares;
    }

    private static Map<String, String> paresAtuais(List<String> textos) {
        Map<String, String> pares = new LinkedHashMap<>();
        for (String texto : textos) {
            String[] par = texto.split("=", 2);
            if (par.length < 2) {
                throw new UsoIncorreto("--atual: use classe=tipo, por exemplo pedido=Q9");
            }
            pares.put(par[0], par[1]);
        }
        return pares;
    }

    private static String resumir(Registro registro) {
        Set<String> tipos = new HashSet<>();
        registro.tipos().forEach((classe, tipo) -> {
            tipos.add(tipo);
            tipos.addAll(registro.anteriores(classe));
        });
        Lnln.TIPOS_RESERVADOS.forEach(tipos::remove);
        String unica = String.join(", ", registro.tipos().keySet().stream().filter(registro::usaTabelaUnica).toList());
        return "Registro íntegro: " + tipos.size() + " de " + Lnln.SORTEAVEIS + " tipos sorteáveis em uso; classes que usam a tabela única: "
                + (unica.isEmpty() ? "nenhuma" : unica) + ".";
    }

    private static String descrever(Registro registro, String classe) {
        String tipo = registro.tipo(classe);
        List<String> notas = new ArrayList<>();
        if (Lnln.TIPOS_RESERVADOS.contains(tipo)) {
            notas.add("reservado");
        }
        if (registro.usaTabelaUnica(classe)) {
            notas.add("tabela única");
        }
        if (!registro.anteriores(classe).isEmpty()) {
            notas.add("antes: " + String.join(", ", registro.anteriores(classe)));
        }
        return tipo + " " + classe + (notas.isEmpty() ? "" : " (" + String.join("; ", notas) + ")") + (registro.mostraHifen(classe) ? " com hífen" : " sem hífen");
    }
}
