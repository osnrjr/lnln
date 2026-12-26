// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
package lnln;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.Consumer;
import java.util.regex.Pattern;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * LNLN 1.0.2: identificador interno legível por pessoas. Formato, chave, geração e validação.
 *
 * <pre>
 *   var r = Lnln.validar("Q9N5-S3F4-V6F3-Z3K5");   // r.valido(), r.erro(), r.canonico(), r.aviso()
 *   var codigo = Lnln.gerar("Q9");                 // com LNLN_CHAVE no ambiente; grave com UNIQUE
 * </pre>
 *
 * Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../../exemplo/Loja.java).
 * Requer Java 17 ou mais novo, sem dependências. Especificação: ../../../LNLN.md.
 */
public final class Lnln {
    public static final String VERSAO = "1.0.2";
    public static final String LETRAS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    public static final String DIGITOS = "123456789";
    public static final String MASCARA = "LNLN-LNLN-LNLN-LNLN";
    public static final int PARES = 234;                      // 26 letras × 9 números
    public static final long POR_TIPO = 164_170_508_913_216L; // 234^6: combinações dos 12 caracteres sorteados
    public static final List<Integer> PESOS = List.of(46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202);
    public static final int MODULO = 233;
    /** Nunca saem do sorteio: só por escolha do programador. */
    public static final List<String> TIPOS_RESERVADOS = List.of("Z6", "Z7", "Z8", "Z9");
    public static final int SORTEAVEIS = 230;                 // A1 a Z5
    public static final String VARIAVEL_CHAVE = "LNLN_CHAVE";

    public static final String TAMANHO_INVALIDO = "TAMANHO_INVALIDO";
    public static final String FORMATO_INVALIDO = "FORMATO_INVALIDO";
    public static final String VERIFICADOR_INVALIDO = "VERIFICADOR_INVALIDO";
    public static final String TIPO_DIFERENTE = "TIPO_DIFERENTE";

    /** Use com matches(), que confere o texto inteiro. */
    public static final Pattern CANONICA = Pattern.compile("(?:[A-Z][1-9]){8}");
    static final Pattern CLASSE = Pattern.compile("[a-z][a-z0-9_]*(?:\\.[a-z][a-z0-9_]*)*");
    static final Pattern TIPO = Pattern.compile("[A-Z][1-9]");
    private static final Pattern CHAVE = Pattern.compile("[0-9a-fA-F]{64}");
    private static final Pattern FORA = Pattern.compile("[^A-Za-z0-9]");
    private static final SecureRandom ACASO = new SecureRandom();

    private Lnln() {
    }

    /** A chave não foi definida ou não tem 64 dígitos hexadecimais. */
    public static final class ChaveInvalida extends IllegalArgumentException {
        ChaveInvalida(String mensagem) {
            super(mensagem);
        }
    }

    /** {@code erro} e {@code aviso} são null quando não há; {@code canonico} é vazio se o código for inválido. */
    public record Resultado(boolean valido, String erro, String canonico, String aviso) {
    }

    /**
     * Somente A–Z/0–9, em maiúsculas (remove hífens, espaços e qualquer outro caractere). A remoção vem antes da
     * conversão, para que caracteres de fora do ASCII nunca virem letras; e Locale.ROOT, porque em turco "i" não vira "I".
     */
    public static String normalizar(String valor) {
        return valor == null ? "" : FORA.matcher(valor).replaceAll("").toUpperCase(Locale.ROOT);
    }

    /** Forma de exibição: LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave sem hífen. */
    public static String formatar(String valor) {
        return formatar(valor, true);
    }

    /** Forma de exibição ou, com {@code hifen} falso, os 16 caracteres seguidos. */
    public static String formatar(String valor, boolean hifen) {
        String c = normalizar(valor);
        return hifen && c.length() == 16
                ? String.join("-", c.substring(0, 4), c.substring(4, 8), c.substring(8, 12), c.substring(12)) : c;
    }

    /** A=1 … Z=26; os números 1–9 valem o próprio número. */
    public static int valorCaractere(char c) {
        if (c >= 'A' && c <= 'Z') {
            return c - 64;
        }
        if (c >= '1' && c <= '9') {
            return c - 48;
        }
        throw new IllegalArgumentException("Caractere fora do alfabeto LNLN.");
    }

    /** Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem). */
    public static String calcularVerificador(String dados14) {
        if (dados14.length() != 14) {
            throw new IllegalArgumentException("São necessários 14 caracteres de dados; recebidos " + dados14.length() + ".");
        }
        int soma = 0;
        for (int i = 0; i < 14; i++) {
            soma += PESOS.get(i) * valorCaractere(dados14.charAt(i));
        }
        return par(soma % MODULO);
    }

    /** Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9). */
    private static String par(int indice) {
        return "" + LETRAS.charAt(indice / 9) + DIGITOS.charAt(indice % 9);
    }

    /** Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo. */
    private static String pares(long n, int quantos) {
        StringBuilder saida = new StringBuilder();
        for (int i = 0; i < quantos; i++) {
            saida.insert(0, par((int) (n % PARES)));
            n /= PARES;
        }
        return saida.toString();
    }

    /** Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico. */
    public static String montar(String dados14) {
        return dados14.substring(0, 2) + calcularVerificador(dados14) + dados14.substring(2);
    }

    /** Os 14 caracteres de dados (o identificador sem as posições 3 e 4). */
    public static String extrairDados(String valor) {
        String c = normalizar(valor);
        if (c.length() != 16) {
            throw new IllegalArgumentException("O identificador canônico tem 16 caracteres.");
        }
        return c.substring(0, 2) + c.substring(4);
    }

    /** Tipo da entidade (posições 1 e 2). */
    public static String extrairTipo(String valor) {
        String c = normalizar(valor);
        return c.substring(0, Math.min(2, c.length()));
    }

    private static String conferirTipo(String tipo) {
        if (tipo == null || !TIPO.matcher(tipo).matches()) {
            throw new IllegalArgumentException("Tipo inválido. Use uma letra A–Z e um número 1–9 (ex.: R1).");
        }
        return tipo;
    }

    /** Valida na ordem normativa e informa o primeiro erro: tamanho, formato e verificador. */
    public static Resultado validar(String valor) {
        String c = normalizar(valor);
        String erro = c.length() != 16 ? TAMANHO_INVALIDO
                : !CANONICA.matcher(c).matches() ? FORMATO_INVALIDO
                : !c.substring(2, 4).equals(calcularVerificador(c.substring(0, 2) + c.substring(4))) ? VERIFICADOR_INVALIDO : null;
        return new Resultado(erro == null, erro, erro == null ? c : "", null);
    }

    /** Valida e avisa se o tipo for outro. Veja {@link #validar(String, Collection)}. */
    public static Resultado validar(String valor, String tipoEsperado) {
        return validar(valor, List.of(tipoEsperado));
    }

    /**
     * Valida e compara o tipo. O tipo não invalida: se o código for de outro, continua válido e traz o aviso
     * TIPO_DIFERENTE. Quem decide é a busca na tabela da classe.
     */
    public static Resultado validar(String valor, Collection<String> tiposEsperados) {
        Resultado r = validar(valor);
        if (!r.valido()) {
            return r;
        }
        tiposEsperados.forEach(Lnln::conferirTipo);
        boolean mesmo = tiposEsperados.contains(r.canonico().substring(0, 2));
        return new Resultado(true, null, r.canonico(), mesmo ? null : TIPO_DIFERENTE);
    }

    // ------------------------------------------------------------ chave e geração
    /** Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais. */
    public static String novaChave() {
        return HexFormat.of().formatHex(sortearBytes(32));
    }

    private static byte[] sortearBytes(int quantos) {
        byte[] bytes = new byte[quantos];
        ACASO.nextBytes(bytes);
        return bytes;
    }

    /** Os 32 bytes da chave informada ou, sem ela (null), de LNLN_CHAVE no ambiente. Não há valor padrão. */
    private static byte[] lerChave(String chave) {
        String texto = chave == null ? System.getenv(VARIAVEL_CHAVE) : chave;
        if (texto == null || !CHAVE.matcher(texto).matches()) {
            throw new ChaveInvalida("Defina " + VARIAVEL_CHAVE + " com 64 dígitos hexadecimais (java lnln/Registro.java chave).");
        }
        return HexFormat.of().parseHex(texto);
    }

    /**
     * HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo
     * {@code modulo}. O resto é calculado byte a byte: nenhum valor intermediário passa de 63 bits.
     */
    private static long derivar(String chave, String uso, String contexto, String complemento, long modulo) {
        byte[] resumo;
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(lerChave(chave), "HmacSHA256"));
            resumo = mac.doFinal(String.join("|", "LNLN-" + VERSAO, uso, contexto, complemento).getBytes(StandardCharsets.UTF_8));
        } catch (GeneralSecurityException erro) {
            throw new IllegalStateException("Este Java não oferece HMAC-SHA256.", erro);
        }
        long resto = 0;
        for (byte b : resumo) {
            resto = (resto * 256 + (b & 0xff)) % modulo; // em Java, byte tem sinal
        }
        return resto;
    }

    /** Gera um identificador com a chave de LNLN_CHAVE. Veja {@link #gerar(String, String)}. */
    public static String gerar(String tipo) {
        return gerar(tipo, null);
    }

    /**
     * Gera um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema. A
     * unicidade NÃO é garantida aqui: use UNIQUE no banco e tente de novo em caso de colisão ({@link Registro#emitir}).
     */
    public static String gerar(String tipo, String chave) {
        return gerar(tipo, chave, sortearBytes(16));
    }

    /** Só para testes: com o sorteio informado, o resultado é sempre o mesmo. */
    public static String gerar(String tipo, String chave, byte[] sorteio) {
        conferirTipo(tipo);
        if (sorteio.length != 16) {
            throw new IllegalArgumentException("O sorteio tem 16 bytes.");
        }
        return montar(tipo + pares(derivar(chave, "id", tipo, HexFormat.of().formatHex(sorteio), POR_TIPO), 6));
    }

    /**
     * Tipo para uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra
     * classe, chama {@code aoColidir} e repete com a tentativa seguinte. Nunca devolve um tipo reservado.
     */
    public static String sortearTipo(String classe, Collection<String> usados, String chave, Consumer<String> aoColidir) {
        if (!CLASSE.matcher(classe).matches()) {
            throw new IllegalArgumentException("Nome de classe inválido: '" + classe + "'. Use minúsculas sem acento (ex.: pedido, vendas.pedido).");
        }
        Set<String> ocupados = new HashSet<>(usados);
        if (ocupados.containsAll(tiposSorteaveis())) {
            throw new IllegalArgumentException("Registro cheio: os " + SORTEAVEIS + " tipos sorteáveis já têm dono. "
                    + "Para continuar, escolha um reservado (Z6 a Z9), que aceita várias classes.");
        }
        for (int tentativa = 0; ; tentativa++) {
            String tipo = par((int) derivar(chave, "tipo", classe, Integer.toString(tentativa), SORTEAVEIS));
            if (!ocupados.contains(tipo)) {
                return tipo;
            }
            aoColidir.accept(tipo);
        }
    }

    /** Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados. */
    public static List<String> tiposSorteaveis() {
        List<String> tipos = new ArrayList<>();
        for (int i = 0; i < SORTEAVEIS; i++) {
            tipos.add(par(i));
        }
        return tipos;
    }

    // ------------------------------------------------------------ forma compacta e correção
    /** Forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits (BIGINT). */
    public static long paraInteiro(String valor) {
        Resultado r = validar(valor);
        if (!r.valido()) {
            throw new IllegalArgumentException("Identificador inválido: " + r.erro() + ".");
        }
        String dados = extrairDados(r.canonico());
        long n = 0;
        for (int i = 0; i < 14; i += 2) {
            n = n * PARES + (dados.charAt(i) - 'A') * 9 + dados.charAt(i + 1) - '1';
        }
        return n;
    }

    /** Identificador canônico a partir da forma compacta. */
    public static String deInteiro(long n) {
        if (n < 0 || n >= PARES * POR_TIPO) {
            throw new IllegalArgumentException("Inteiro fora do intervalo do LNLN.");
        }
        return montar(pares(n, 7));
    }

    /**
     * Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e
     * nunca corrija automaticamente.
     */
    public static List<String> candidatosCorrecao(String valor) {
        String c = normalizar(valor);
        List<String> saida = new ArrayList<>();
        if (!CANONICA.matcher(c).matches() || validar(c).valido()) {
            return saida;
        }
        for (int i = 0; i < 16; i++) {
            for (char ch : (i % 2 == 0 ? LETRAS : DIGITOS).toCharArray()) {
                String candidato = c.substring(0, i) + ch + c.substring(i + 1);
                if (ch != c.charAt(i) && validar(candidato).valido()) {
                    saida.add(candidato);
                }
            }
        }
        return saida;
    }
}
