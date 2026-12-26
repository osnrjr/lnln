// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Objects;
import java.util.regex.Pattern;

/** O mínimo para testar sem instalar nada: teste(), igual(), casa(), recusa(), e o resumo no fim. */
public final class MiniTeste {
    /** Um trecho de código que pode falhar com qualquer erro. */
    public interface Corpo {
        void rodar() throws Throwable;
    }

    private static int passou;
    private static int falhou;

    private MiniTeste() {
    }

    public static void teste(String nome, Corpo corpo) {
        try {
            corpo.rodar();
            passou++;
            System.out.println("ok      " + nome);
        } catch (Throwable erro) {
            falhou++;
            System.out.println("FALHOU  " + nome + "\n        " + erro);
            for (StackTraceElement e : erro.getStackTrace()) {
                if (e.getClassName().startsWith("Testar")) {
                    System.out.println("        " + e);
                    break;
                }
            }
        }
    }

    public static void igual(Object obtido, Object esperado) {
        if (!Objects.equals(obtido, esperado)) {
            throw new AssertionError("obtido " + obtido + ", esperado " + esperado);
        }
    }

    public static void casa(String regex, String texto) {
        if (!Pattern.compile(regex, Pattern.DOTALL).matcher(texto).find()) {
            throw new AssertionError("'" + texto + "' não casa com " + regex);
        }
    }

    /** Confere que a ação é recusada com esse erro. Devolve o erro. */
    public static <T extends Throwable> T recusa(Class<T> classe, Corpo acao) throws Throwable {
        try {
            acao.rodar();
        } catch (Throwable erro) {
            if (!classe.isInstance(erro)) {
                throw erro;
            }
            return classe.cast(erro);
        }
        throw new AssertionError("não recusou (" + classe.getSimpleName() + ")");
    }

    /** Pasta do projeto: a que contém vetores-teste.json, a partir da pasta atual. */
    public static Path projeto() {
        for (Path p = Path.of("").toAbsolutePath(); p != null; p = p.getParent()) {
            if (Files.exists(p.resolve("vetores-teste.json"))) {
                return p;
            }
        }
        throw new IllegalStateException("Rode dentro da pasta do projeto: vetores-teste.json não foi encontrado.");
    }

    public static Object vetores() throws IOException {
        return lnln.Json.ler(Files.readString(projeto().resolve("vetores-teste.json")));
    }

    public static void resumo() {
        System.out.println("\n" + passou + " passaram, " + falhou + " falharam");
        System.exit(falhou > 0 || passou == 0 ? 1 : 0);
    }
}
