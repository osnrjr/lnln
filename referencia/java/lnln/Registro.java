// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
package lnln;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.NoSuchElementException;
import java.util.Set;
import java.util.function.Consumer;
import java.util.function.Supplier;

/**
 * Registro de tipos do LNLN 1.0.2: decide e guarda qual tipo (par LN) identifica cada classe/objeto.
 *
 * O tipo é sorteado a partir da chave do projeto (LNLN_CHAVE, no .env) e do nome da classe. Depois de atribuído, vale o
 * que está no arquivo: trocar ou perder a chave não muda nenhum tipo existente.
 *
 * Linha de comando, com Java 22 ou mais novo, sem compilar antes (a opção --env lê a chave de um arquivo .env):
 * <pre>
 *   java Registro.java chave                                      cria uma chave para o .env
 *   java Registro.java novo tipos.json                            começa o registro de um projeto novo
 *   java Registro.java registrar tipos.json pedido cliente --env .env
 *   java Registro.java registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
 *   java Registro.java hifen tipos.json nao                       exibição geral: sim ou nao
 *   java Registro.java hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
 *   java Registro.java refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
 *   java Registro.java conferir tipos.json                        sai com erro se houver conflito
 *   java Registro.java listar tipos.json
 * </pre>
 *
 * Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias threads.
 * Sem dependências. Especificação: ../../../LNLN.md, seção 5.
 */
public final class Registro {
    /** Um problema apontado por {@link #conferir}. */
    public record Problema(String erro, String detalhe) {
        @Override
        public String toString() {
            return erro + ": " + detalhe;
        }
    }

    public static final class RegistroInvalido extends IllegalStateException {
        public final transient List<Problema> problemas;

        RegistroInvalido(List<Problema> problemas) {
            super(String.join("; ", problemas.stream().map(Problema::toString).toList()));
            this.problemas = problemas;
        }
    }

    /** O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando. */
    public static final class RegistroAusente extends IllegalStateException {
        RegistroAusente(Path caminho) {
            super("Registro não encontrado: " + caminho + ". Recupere-o do git ou de um backup. Se ele não existe mais, "
                    + "refaça-o pelos códigos já gravados (refazer). Se o projeto está começando agora, crie um (novo).");
        }
    }

    /** Grava um código no banco; devolve false se a restrição de unicidade recusar. */
    @FunctionalInterface
    public interface Gravador<E extends Exception> {
        boolean gravar(String codigo, boolean naTabelaUnica) throws E;
    }

    /** Milissegundos à espera de outro processo que esteja registrando. */
    public static volatile long esperaTrava = 10_000;

    private static final Set<String> CAMPOS = Set.of("classe", "tipo", "reservado", "compartilhado", "anteriores", "hifen");

    /** O conteúdo do arquivo. Nunca é alterado: cada mudança cria outro. */
    private record Estado(boolean hifen, Map<String, Map<String, Object>> itens) {
    }

    private final Path caminho;
    private final String chave;
    private final Consumer<String> avisar;
    private volatile Estado estado;

    /** Abre o registro com a chave de LNLN_CHAVE e com os avisos em System.err. */
    public Registro(Path caminho) {
        this(caminho, null, System.err::println);
    }

    /** {@code chave} null = LNLN_CHAVE; {@code avisar} recebe os avisos de tipo já ocupado. */
    public Registro(Path caminho, String chave, Consumer<String> avisar) {
        this.caminho = caminho;
        this.chave = chave;
        this.avisar = avisar;
        this.estado = ler();
    }

    /** Registro vazio de um projeto que está começando. Recusa se o arquivo já existir. */
    public static Registro criar(Path caminho, String chave, Consumer<String> avisar) {
        estrear(caminho, List.of());
        return new Registro(caminho, chave, avisar);
    }

    /**
     * Refaz um registro perdido a partir dos códigos já gravados: pares {classe, código}. Basta um código, ou só os 2
     * primeiros caracteres, de cada tipo que aparece em cada tabela. Não usa a chave.
     *
     * Duas situações dependem do programador; sem a decisão, nada é gravado:
     * - classe com mais de um tipo: {@code atuais} (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
     * - tipo sorteável em mais de uma classe: com {@code compartilhar}, elas passam a usar a tabela única.
     *
     * Só grava o arquivo; depois, abra-o com {@code new Registro(...)}.
     */
    public static void refazer(Path caminho, Iterable<String[]> codigos, Map<String, String> atuais, boolean compartilhar) {
        Map<String, Set<String>> porClasse = new LinkedHashMap<>();
        Map<String, Set<String>> classesDoTipo = new LinkedHashMap<>();
        for (String[] par : codigos) {
            String codigo = Lnln.normalizar(par[1]);
            Lnln.Resultado r = Lnln.validar(codigo);
            if (codigo.length() != 2 && !r.valido()) {
                throw new IllegalArgumentException("Código inválido em " + par[0] + ": '" + par[1] + "' (" + r.erro() + ").");
            }
            String tipo = codigo.substring(0, 2);
            porClasse.computeIfAbsent(par[0], c -> new LinkedHashSet<>()).add(tipo);
            classesDoTipo.computeIfAbsent(tipo, t -> new LinkedHashSet<>()).add(par[0]);
        }
        classesDoTipo.entrySet().removeIf(e -> e.getValue().size() < 2 || Lnln.TIPOS_RESERVADOS.contains(e.getKey()));
        List<String> duvidas = new ArrayList<>();
        porClasse.forEach((classe, tipos) -> {
            if (tipos.size() > 1 && !atuais.containsKey(classe)) {
                duvidas.add(classe + " tem os tipos " + String.join(", ", tipos) + ": escolha o atual");
            }
        });
        atuais.forEach((classe, tipo) -> {
            if (!porClasse.getOrDefault(classe, Set.of()).contains(tipo)) {
                duvidas.add(tipo + " não é um tipo de " + classe);
            }
        });
        if (!compartilhar) {
            classesDoTipo.forEach((tipo, classes) -> duvidas.add(tipo + " está em " + String.join(", ", classes) + ": confirme o compartilhamento"));
        }
        if (!duvidas.isEmpty()) {
            throw new IllegalArgumentException("Falta decidir. " + String.join("; ", duvidas) + ".");
        }
        List<Map<String, Object>> itens = new ArrayList<>();
        porClasse.forEach((classe, tipos) -> {
            String tipo = atuais.getOrDefault(classe, tipos.iterator().next());
            Map<String, Object> item = new LinkedHashMap<>(Map.of("classe", classe));
            item.put("tipo", tipo);
            if (Lnln.TIPOS_RESERVADOS.contains(tipo)) {
                item.put("reservado", true);
            }
            if (classesDoTipo.values().stream().anyMatch(c -> c.contains(classe))) {
                item.put("compartilhado", true);
            }
            if (tipos.size() > 1) {
                item.put("anteriores", tipos.stream().filter(t -> !t.equals(tipo)).toList());
            }
            itens.add(item);
        });
        estrear(caminho, itens);
    }

    private static void estrear(Path caminho, Collection<Map<String, Object>> itens) {
        comTrava(caminho, () -> {
            if (Files.exists(caminho)) {
                throw new IllegalStateException(caminho + " já existe. Nada foi alterado.");
            }
            gravar(caminho, itens, true);
            return null;
        });
    }

    private Estado ler() {
        if (!Files.isRegularFile(caminho)) {
            throw new RegistroAusente(caminho);
        }
        Object dados;
        try {
            dados = Json.ler(Files.readString(caminho));
        } catch (IOException erro) {
            throw new UncheckedIOException("Não foi possível ler " + caminho + ".", erro);
        }
        recusarConflito(dados);
        Map<?, ?> registro = (Map<?, ?>) dados;
        Map<String, Map<String, Object>> itens = new LinkedHashMap<>();
        for (Object item : (List<?>) registro.get("tipos")) {
            Map<String, Object> campos = new LinkedHashMap<>();
            ((Map<?, ?>) item).forEach((nome, valor) -> campos.put((String) nome, valor));
            itens.put((String) campos.get("classe"), campos);
        }
        return new Estado(!Boolean.FALSE.equals(registro.get("hifen")), itens);
    }

    /** Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira. */
    private static <T> T comTrava(Path caminho, Supplier<T> acao) {
        Path trava = vizinho(caminho, ".trava");
        long limite = System.nanoTime() + esperaTrava * 1_000_000;
        while (true) {
            try {
                Files.createFile(trava);
                break;
            } catch (FileAlreadyExistsException ocupada) {
                if (System.nanoTime() - limite > 0) {
                    throw new IllegalStateException("Outro processo está registrando tipos. Se não houver nenhum, apague " + trava + ".");
                }
                try {
                    Thread.sleep(50);
                } catch (InterruptedException parada) {
                    Thread.currentThread().interrupt();
                    throw new IllegalStateException("Interrompido à espera da trava.", parada);
                }
            } catch (IOException erro) {
                throw new UncheckedIOException("Não é possível gravar ao lado de " + caminho + ".", erro);
            }
        }
        try {
            return acao.get();
        } finally {
            try {
                Files.deleteIfExists(trava);
            } catch (IOException erro) {
                throw new UncheckedIOException("Não foi possível apagar " + trava + ".", erro);
            }
        }
    }

    private static Path vizinho(Path caminho, String fim) {
        return caminho.resolveSibling(caminho.getFileName() + fim);
    }

    private static void recusarConflito(Object dados) {
        List<Problema> problemas = conferir(dados);
        if (!problemas.isEmpty()) {
            throw new RegistroInvalido(problemas);
        }
    }

    private static void gravar(Path caminho, Collection<Map<String, Object>> itens, boolean hifen) {
        recusarConflito(Map.of("versao", Lnln.VERSAO, "hifen", hifen, "tipos", List.copyOf(itens))); // nada com conflito chega ao arquivo
        String lista = itens.isEmpty() ? "[]" : "[\n" + String.join(",\n", itens.stream().map(i -> "    " + Json.escrever(i)).toList()) + "\n  ]";
        String texto = "{\n  \"versao\": \"" + Lnln.VERSAO + "\",\n  \"hifen\": " + hifen + ",\n  \"tipos\": " + lista + "\n}\n";
        try {
            Path novo = Files.writeString(vizinho(caminho, ".novo"), texto);
            Files.move(novo, caminho, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException erro) {
            throw new UncheckedIOException("Não foi possível gravar " + caminho + ".", erro);
        }
    }

    // ------------------------------------------------------------ conferência
    @SuppressWarnings("unchecked") // conferido em itemBemFormado
    private static List<String> anterioresDoItem(Map<?, ?> item) {
        return item.containsKey("anteriores") ? (List<String>) item.get("anteriores") : List.of();
    }

    /** O tipo atual e, depois dele, os anteriores. */
    private static List<String> tiposDoItem(Map<?, ?> item) {
        List<String> tipos = new ArrayList<>(List.of((String) item.get("tipo")));
        tipos.addAll(anterioresDoItem(item));
        return tipos;
    }

    private static boolean itemBemFormado(Object valor) {
        if (!(valor instanceof Map<?, ?> item) || !(item.get("classe") instanceof String) || !(item.get("tipo") instanceof String)
                || !CAMPOS.containsAll(item.keySet()) || (item.containsKey("hifen") && !(item.get("hifen") instanceof Boolean))) {
            return false;
        }
        for (String marca : List.of("reservado", "compartilhado")) {
            if (item.containsKey(marca) && !Boolean.TRUE.equals(item.get(marca))) {
                return false;
            }
        }
        if (!item.containsKey("anteriores")) {
            return true;
        }
        // lista não vazia, sem repetir nem incluir o tipo atual
        if (!(item.get("anteriores") instanceof List<?> antes) || antes.isEmpty() || !antes.stream().allMatch(t -> t instanceof String)) {
            return false;
        }
        Set<Object> diferentes = new HashSet<>(antes);
        diferentes.add(item.get("tipo"));
        return diferentes.size() == antes.size() + 1;
    }

    /**
     * Todos os problemas do registro, na ordem em que aparecem. Lista vazia = registro íntegro.
     *
     * @param registro o resultado de {@link Json#ler}
     */
    public static List<Problema> conferir(Object registro) {
        if (!(registro instanceof Map<?, ?> campos) || !Lnln.VERSAO.equals(campos.get("versao")) || !(campos.get("tipos") instanceof List<?> lista)
                || (campos.containsKey("hifen") && !(campos.get("hifen") instanceof Boolean)) || !Set.of("versao", "hifen", "tipos").containsAll(campos.keySet())) {
            return List.of(new Problema("ESTRUTURA_INVALIDA", "esperado {\"versao\": \"" + Lnln.VERSAO + "\", \"tipos\": [...]} e, se quiser, \"hifen\": true ou false"));
        }
        List<Problema> problemas = new ArrayList<>();
        Map<String, String> porClasse = new HashMap<>();
        record Dono(String classe, boolean compartilha) {
        }
        Map<String, Dono> donos = new HashMap<>();
        for (int i = 0; i < lista.size(); i++) {
            if (!itemBemFormado(lista.get(i))) {
                problemas.add(new Problema("ESTRUTURA_INVALIDA", "item " + (i + 1)));
                continue;
            }
            Map<?, ?> item = (Map<?, ?>) lista.get(i);
            String classe = (String) item.get("classe");
            String tipo = (String) item.get("tipo");
            boolean compartilha = item.containsKey("compartilhado");
            if (!Lnln.CLASSE.matcher(classe).matches()) {
                problemas.add(new Problema("CLASSE_INVALIDA", classe));
            }
            String outro = porClasse.putIfAbsent(classe, tipo);
            if (outro != null) {
                problemas.add(new Problema("CLASSE_DUPLICADA", classe + " aparece com " + outro + " e " + tipo));
            }
            boolean reservado = Lnln.TIPOS_RESERVADOS.contains(tipo);
            if (reservado != item.containsKey("reservado") && Lnln.TIPO.matcher(tipo).matches()) {
                problemas.add(new Problema("TIPO_RESERVADO", classe + " usa " + tipo
                        + (reservado ? " sem a marca \"reservado\": true" : " marcado como reservado, mas ele é um tipo comum")));
            }
            for (String t : tiposDoItem(item)) {
                if (!Lnln.TIPO.matcher(t).matches()) {
                    problemas.add(new Problema("TIPO_INVALIDO", classe + " usa '" + t + "'"));
                }
                Dono dono = donos.computeIfAbsent(t, x -> new Dono(classe, compartilha));
                if (!dono.classe().equals(classe) && !Lnln.TIPOS_RESERVADOS.contains(t) && !(compartilha && dono.compartilha())) {
                    problemas.add(new Problema("TIPO_DUPLICADO", t + " pertence a " + dono.classe() + " e a " + classe));
                }
            }
        }
        return problemas;
    }

    // ------------------------------------------------------------ tipos
    private static Map<String, Object> item(Estado e, String classe) {
        Map<String, Object> item = e.itens().get(classe);
        if (item == null) {
            throw new NoSuchElementException("classe não registrada: '" + classe + "'");
        }
        return item;
    }

    /** Tipo atual de cada classe, na ordem do registro. */
    public Map<String, String> tipos() {
        Map<String, String> tipos = new LinkedHashMap<>();
        estado.itens().forEach((classe, item) -> tipos.put(classe, (String) item.get("tipo")));
        return Collections.unmodifiableMap(tipos);
    }

    /** Tipo atual de uma classe registrada; NoSuchElementException se ela não estiver no registro. */
    public String tipo(String classe) {
        return (String) item(estado, classe).get("tipo");
    }

    /** Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe. */
    public List<String> anteriores(String classe) {
        return List.copyOf(anterioresDoItem(item(estado, classe)));
    }

    /** Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca. */
    public List<String> classes(String valor) {
        return classes(estado, valor);
    }

    private static List<String> classes(Estado e, String valor) {
        String tipo = Lnln.extrairTipo(valor);
        return e.itens().entrySet().stream().filter(i -> tiposDoItem(i.getValue()).contains(tipo)).map(Map.Entry::getKey).toList();
    }

    /** Verdadeiro se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido). */
    public boolean usaTabelaUnica(String classe) {
        Map<String, Object> item = item(estado, classe);
        return item.containsKey("reservado") || item.containsKey("compartilhado");
    }

    /** Atribui por sorteio e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem. */
    public String registrar(String classe) {
        return registrar(classe, null);
    }

    /**
     * Com {@code reservado} ("Z6" a "Z9"), usa esse tipo, que pode já servir a outras classes. Com null, sorteia; se o
     * sorteado já tiver dono, avisa e sorteia o próximo.
     */
    public String registrar(String classe, String reservado) {
        if (reservado != null && !Lnln.TIPOS_RESERVADOS.contains(reservado)) {
            throw new IllegalArgumentException(reservado + " não é um tipo reservado. Só " + String.join(", ", Lnln.TIPOS_RESERVADOS) + " podem ser escolhidos.");
        }
        return comTrava(caminho, () -> {
            Estado atual = ler(); // outro processo pode ter gravado desde a abertura
            estado = atual;
            if (atual.itens().containsKey(classe)) {
                String tipo = tipo(classe);
                if (reservado != null && !reservado.equals(tipo)) {
                    throw new IllegalArgumentException(classe + " já tem o tipo " + tipo + ", que não pode mudar.");
                }
                return tipo;
            }
            Map<String, String> donos = new HashMap<>();
            atual.itens().forEach((dono, item) -> tiposDoItem(item).forEach(t -> donos.put(t, dono)));
            Map<String, Object> novo = new LinkedHashMap<>(Map.of("classe", classe));
            if (reservado == null) {
                novo.put("tipo", Lnln.sortearTipo(classe, donos.keySet(), chave,
                        t -> avisar.accept("Aviso: " + t + " já pertence a " + donos.get(t) + ". Sorteando o próximo tipo para " + classe + ".")));
            } else {
                List<String> outras = classes(atual, reservado);
                if (!outras.isEmpty()) {
                    avisar.accept("Aviso: " + reservado + " também é o tipo de " + String.join(", ", outras) + ". A tabela única impede códigos iguais entre elas.");
                }
                novo.put("tipo", reservado);
                novo.put("reservado", true);
            }
            mudar(atual, atual.hifen(), classe, novo);
            return tipo(classe);
        });
    }

    /** Grava o arquivo e só depois troca o estado em memória. */
    private void mudar(Estado atual, boolean hifen, String classe, Map<String, Object> item) {
        Map<String, Map<String, Object>> itens = new LinkedHashMap<>(atual.itens());
        if (classe != null) {
            itens.put(classe, item);
        }
        gravar(caminho, itens.values(), hifen);
        estado = new Estado(hifen, itens);
    }

    // ------------------------------------------------------------ códigos
    public String gerar(String classe) {
        return Lnln.gerar(tipo(classe), chave);
    }

    /**
     * Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes. {@code gravador} deve, numa só transação,
     * inserir na tabela da classe e, se {@code naTabelaUnica}, também em lnln_emitido; devolve false (com a transação
     * desfeita) quando a restrição de unicidade recusar. Outros erros do banco devem ser lançados.
     */
    public <E extends Exception> String emitir(String classe, Gravador<E> gravador) throws E {
        for (int i = 0; i < 5; i++) {
            String codigo = gerar(classe);
            if (gravador.gravar(codigo, usaTabelaUnica(classe))) {
                return codigo;
            }
        }
        throw new IllegalStateException("5 códigos seguidos de " + classe + " já existiam. Verifique o gerador e o banco.");
    }

    /** Valida a estrutura e avisa se o tipo não for de nenhuma classe do registro. */
    public Lnln.Resultado validar(String valor) {
        return Lnln.validar(valor, estado.itens().values().stream().flatMap(i -> tiposDoItem(i).stream()).toList());
    }

    /** Valida a estrutura e avisa se o tipo não for da classe. */
    public Lnln.Resultado validar(String valor, String classe) {
        return Lnln.validar(valor, tiposDoItem(item(estado, classe)));
    }

    // ------------------------------------------------------------ exibição
    /** Exibição geral, com ou sem hífen. Pode mudar a qualquer momento, porque não altera nenhum código gravado. */
    public void definirHifen(boolean hifen) {
        comTrava(caminho, () -> {
            mudar(ler(), hifen, null, null);
            return null;
        });
    }

    /** Exibição só de uma classe; com null, ela volta a seguir a geral. */
    public void definirHifen(String classe, Boolean hifen) {
        comTrava(caminho, () -> {
            Estado atual = ler();
            Map<String, Object> campos = new LinkedHashMap<>(item(atual, classe));
            campos.remove("hifen");
            if (hifen != null) {
                campos.put("hifen", hifen);
            }
            mudar(atual, atual.hifen(), classe, campos);
            return null;
        });
    }

    /** A configuração geral. */
    public boolean mostraHifen() {
        return estado.hifen();
    }

    /** O que vale para a classe: a configuração dela ou, se não houver, a geral. */
    public boolean mostraHifen(String classe) {
        return mostraHifen(estado, classe);
    }

    private static boolean mostraHifen(Estado e, String classe) {
        return (Boolean) e.itens().getOrDefault(classe, Map.of()).getOrDefault("hifen", e.hifen());
    }

    /**
     * Código como deve aparecer na tela, com a classe deduzida do tipo. Num tipo com várias classes não há como deduzir,
     * e vale a configuração geral.
     */
    public String exibir(String valor) {
        Estado e = estado;
        List<String> possiveis = classes(e, valor);
        return Lnln.formatar(valor, possiveis.size() == 1 ? mostraHifen(e, possiveis.get(0)) : e.hifen());
    }

    /** Código como deve aparecer na tela, para uma classe conhecida. */
    public String exibir(String valor, String classe) {
        return Lnln.formatar(valor, mostraHifen(classe));
    }

    public static void main(String[] args) {
        System.exit(Comando.rodar(args, Comando.utf8(java.io.FileDescriptor.out), Comando.utf8(java.io.FileDescriptor.err)));
    }
}
