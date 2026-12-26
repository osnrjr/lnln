// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.UUID;
import java.util.function.Supplier;
import lnln.Lnln;

/**
 * Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite por JDBC.
 *
 * O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta.
 * {@code usuario} vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
 */
public final class Loja {
    static final String TIPO_PEDIDO = "Q9"; // num projeto, vem do tipos.json
    static final int MAXIMO = 10;           // falhas por minuto e por usuário; ajuste ao uso real
    static final int JANELA = 60;

    /** Num sistema web: resposta 429. */
    static final class MuitasTentativas extends RuntimeException {
        private static final long serialVersionUID = 1;
    }

    record PedidoCriado(String uuid, String codigo) {
    }

    private Loja() {
    }

    static Connection abrirBanco(String endereco, Path esquema) throws SQLException, IOException {
        Connection bd = DriverManager.getConnection(endereco); // por exemplo, jdbc:sqlite::memory:
        try (Statement s = bd.createStatement()) {
            for (String comando : Files.readString(esquema).replaceAll("--.*", "").split(";")) {
                if (!comando.isBlank()) {
                    s.execute(comando);
                }
            }
        }
        return bd;
    }

    /** Os valores vão sempre separados do SQL: é o que impede injeção. */
    private static PreparedStatement preparar(Connection bd, String sql, Object... valores) throws SQLException {
        PreparedStatement p = bd.prepareStatement(sql);
        for (int i = 0; i < valores.length; i++) {
            p.setObject(i + 1, valores[i]);
        }
        return p;
    }

    private static int executar(Connection bd, String sql, Object... valores) throws SQLException {
        try (PreparedStatement p = preparar(bd, sql, valores)) {
            return p.executeUpdate();
        }
    }

    /** A primeira coluna da primeira linha, ou null se não houver linha. */
    private static String primeiro(Connection bd, String sql, Object... valores) throws SQLException {
        try (PreparedStatement p = preparar(bd, sql, valores); ResultSet linhas = p.executeQuery()) {
            return linhas.next() ? linhas.getString(1) : null;
        }
    }

    static PedidoCriado criarPedido(Connection bd, String usuario, String descricao, String chave) throws SQLException {
        return criarPedido(bd, usuario, descricao, () -> Lnln.gerar(TIPO_PEDIDO, chave));
    }

    /** Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes. */
    static PedidoCriado criarPedido(Connection bd, String usuario, String descricao, Supplier<String> gerador) throws SQLException {
        for (int i = 0; i < 5; i++) {
            PedidoCriado novo = new PedidoCriado(UUID.randomUUID().toString(), gerador.get());
            try {
                executar(bd, "INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)", novo.uuid(), novo.codigo(), usuario, descricao);
                return novo;
            } catch (SQLException erro) {
                if (!erro.getMessage().contains("UNIQUE constraint failed")) { // texto do SQLite; em outro banco, use o código do erro
                    throw erro;
                }
            }
        }
        throw new IllegalStateException("5 códigos seguidos já existiam. Verifique o gerador e o banco.");
    }

    // ---------------------------------------------------------------- rotas: UUID e dono
    static String ver(Connection bd, String usuario, String uuid) throws SQLException {
        return primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario);
    }

    static boolean alterar(Connection bd, String usuario, String uuid, String descricao) throws SQLException {
        return executar(bd, "UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?", descricao, uuid, usuario) == 1;
    }

    static boolean excluir(Connection bd, String usuario, String uuid) throws SQLException {
        return executar(bd, "DELETE FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario) == 1;
    }

    /** NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha. */
    static String verERRADO(Connection bd, String usuario, String uuid) throws SQLException {
        return primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ?", uuid);
    }

    // ---------------------------------------------------------------- busca: LNLN e dono
    /**
     * UUID do pedido, para abrir a página, ou null. Código inválido, inexistente ou de outra pessoa dão a
     * MESMA resposta; só o registro interno os distingue.
     */
    static String buscar(Connection bd, String usuario, String digitado, String origem) throws SQLException {
        double agora = System.currentTimeMillis() / 1000.0;
        String falhas = primeiro(bd, "SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?", usuario, agora - JANELA);
        if (Integer.parseInt(falhas) >= MAXIMO) {
            throw new MuitasTentativas();
        }
        Lnln.Resultado r = Lnln.validar(digitado);
        String evento = r.erro();
        if (r.valido()) {
            String uuid = primeiro(bd, "SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?", r.canonico(), usuario);
            if (uuid != null) {
                return uuid;
            }
            boolean existe = primeiro(bd, "SELECT 1 FROM pedido WHERE id_interno = ?", r.canonico()) != null;
            evento = existe ? "SEM_PERMISSAO" : "INEXISTENTE";
        }
        executar(bd, "INSERT INTO evento VALUES (?, ?, ?, ?, ?)", agora, usuario, origem, "busca de pedido", evento); // sem o código
        return null;
    }
}
