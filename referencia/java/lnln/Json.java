// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
package lnln;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * JSON mínimo para o registro de tipos, porque o Java não traz um. Objeto vira Map (na ordem do texto), lista vira List,
 * número vira Long ou Double. Recusa com IllegalArgumentException o que não for JSON.
 */
public final class Json {
    private static final Pattern NUMERO = Pattern.compile("-?(?:0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?");
    private static final int PROFUNDIDADE = 64;

    private final String texto;
    private int pos;

    private Json(String texto) {
        this.texto = texto;
    }

    public static Object ler(String texto) {
        Json j = new Json(texto);
        Object valor = j.valor(0);
        j.espacos();
        if (j.pos != texto.length()) {
            throw j.erro();
        }
        return valor;
    }

    private IllegalArgumentException erro() {
        return new IllegalArgumentException("JSON inválido na posição " + pos + ".");
    }

    private void espacos() {
        while (pos < texto.length() && " \t\r\n".indexOf(texto.charAt(pos)) >= 0) {
            pos++;
        }
    }

    /** Consome o caractere se for o próximo, depois dos espaços. */
    private boolean aceita(char c) {
        espacos();
        boolean sim = pos < texto.length() && texto.charAt(pos) == c;
        pos += sim ? 1 : 0;
        return sim;
    }

    private void exige(char c) {
        if (!aceita(c)) {
            throw erro();
        }
    }

    private Object valor(int nivel) {
        if (nivel > PROFUNDIDADE) {
            throw erro();
        }
        if (aceita('{')) {
            Map<String, Object> mapa = new LinkedHashMap<>();
            if (!aceita('}')) {
                do {
                    exige('"');
                    String nome = cadeia();
                    exige(':');
                    mapa.put(nome, valor(nivel + 1));
                } while (aceita(','));
                exige('}');
            }
            return mapa;
        }
        if (aceita('[')) {
            List<Object> lista = new ArrayList<>();
            if (!aceita(']')) {
                do {
                    lista.add(valor(nivel + 1));
                } while (aceita(','));
                exige(']');
            }
            return lista;
        }
        if (aceita('"')) {
            return cadeia();
        }
        for (Object[] p : new Object[][] {{"true", true}, {"false", false}, {"null", null}}) {
            if (texto.startsWith((String) p[0], pos)) {
                pos += ((String) p[0]).length();
                return p[1];
            }
        }
        Matcher m = NUMERO.matcher(texto).region(pos, texto.length());
        if (!m.lookingAt()) {
            throw erro();
        }
        pos = m.end();
        if (m.group(1) == null && m.group(2) == null) {
            try {
                return Long.valueOf(m.group());
            } catch (NumberFormatException grande) {
                // passa de 64 bits: segue como Double
            }
        }
        return Double.valueOf(m.group());
    }

    private String cadeia() {
        StringBuilder s = new StringBuilder();
        while (pos < texto.length()) {
            char c = texto.charAt(pos++);
            if (c == '"') {
                return s.toString();
            }
            if (c < ' ') {
                throw erro();
            }
            if (c != '\\') {
                s.append(c);
                continue;
            }
            char escape = pos < texto.length() ? texto.charAt(pos++) : 0;
            int simples = "\"\\/bfnrt".indexOf(escape);
            if (simples >= 0) {
                s.append("\"\\/\b\f\n\r\t".charAt(simples));
            } else if (escape == 'u' && texto.substring(pos, Math.min(pos + 4, texto.length())).matches("[0-9a-fA-F]{4}")) {
                s.append((char) Integer.parseInt(texto, pos, pos + 4, 16));
                pos += 4;
            } else {
                throw erro();
            }
        }
        throw erro();
    }

    /** JSON numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam. */
    public static String escrever(Object valor) {
        if (valor instanceof Map<?, ?> mapa) {
            return "{" + String.join(", ", mapa.entrySet().stream().map(e -> escrever(e.getKey()) + ": " + escrever(e.getValue())).toList()) + "}";
        }
        if (valor instanceof List<?> lista) {
            return "[" + String.join(", ", lista.stream().map(Json::escrever).toList()) + "]";
        }
        if (!(valor instanceof String texto)) {
            return String.valueOf(valor);
        }
        StringBuilder s = new StringBuilder("\"");
        for (char c : texto.toCharArray()) {
            int simples = "\"\\\b\f\n\r\t".indexOf(c);
            s.append(simples >= 0 ? "\\" + "\"\\bfnrt".charAt(simples) : c < ' ' ? String.format("\\u%04x", (int) c) : String.valueOf(c));
        }
        return s.append('"').toString();
    }
}
