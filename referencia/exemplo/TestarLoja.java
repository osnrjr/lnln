// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Teste com dois usuários (especificação, seção 10.6). Requer o driver JDBC do SQLite; os comandos estão no README.md.

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import lnln.Lnln;

public class TestarLoja {
    private static final String REDE = "198.51.100.7";
    private static String chave;

    private interface ComPedido {
        void rodar(Connection bd, String uuid, String codigo) throws Throwable;
    }

    /** Cada teste recebe um banco novo, com um pedido de Bruno. */
    private static void comPedido(String nome, ComPedido corpo) {
        MiniTeste.teste(nome, () -> {
            try (Connection bd = Loja.abrirBanco("jdbc:sqlite::memory:", MiniTeste.projeto().resolve("referencia/exemplo/esquema.sql"))) {
                var pedido = Loja.criarPedido(bd, "bruno", "pedido de Bruno", chave);
                corpo.rodar(bd, pedido.uuid(), pedido.codigo());
            }
        });
    }

    public static void main(String[] args) throws Exception {
        chave = (String) ((Map<?, ?>) MiniTeste.vetores()).get("chave_de_teste");

        comPedido("Ana não vê nem muda o pedido de Bruno, mesmo com os identificadores verdadeiros", (bd, uuid, codigo) -> {
            MiniTeste.igual(Loja.buscar(bd, "ana", codigo, REDE), null);
            MiniTeste.igual(Loja.ver(bd, "ana", uuid), null);
            MiniTeste.igual(Loja.alterar(bd, "ana", uuid, "trocado"), false);
            MiniTeste.igual(Loja.excluir(bd, "ana", uuid), false);
            MiniTeste.igual(Loja.ver(bd, "bruno", uuid), "pedido de Bruno");
        });

        comPedido("Bruno consegue tudo: a recusa a Ana veio da permissão", (bd, uuid, codigo) -> {
            MiniTeste.igual(Loja.buscar(bd, "bruno", codigo.toLowerCase(), "203.0.113.9"), uuid);
            MiniTeste.igual(Loja.alterar(bd, "bruno", uuid, "novo"), true);
            MiniTeste.igual(Loja.ver(bd, "bruno", uuid), "novo");
            MiniTeste.igual(Loja.excluir(bd, "bruno", uuid), true);
        });

        comPedido("sem o dono na consulta, nem o UUID protege", (bd, uuid, codigo) ->
            MiniTeste.igual(Loja.verERRADO(bd, "ana", uuid), "pedido de Bruno")); // IDOR

        comPedido("mesma resposta para quem pergunta, registros diferentes para quem observa", (bd, uuid, codigo) -> {
            String errado = codigo.substring(0, 15) + (codigo.endsWith("1") ? "2" : "1");
            for (String digitado : List.of(codigo, Lnln.gerar("Q9", chave), errado, "abc")) {
                MiniTeste.igual(Loja.buscar(bd, "ana", digitado, REDE), null);
            }
            List<String> eventos = new ArrayList<>();
            try (ResultSet linhas = bd.createStatement().executeQuery("SELECT * FROM evento ORDER BY rowid")) {
                while (linhas.next()) {
                    eventos.add(linhas.getString("evento"));
                    for (int i = 1; i <= 5; i++) {
                        MiniTeste.igual(linhas.getString(i).contains(codigo), false);
                    }
                }
            }
            MiniTeste.igual(eventos, List.of("SEM_PERMISSAO", "INEXISTENTE", "VERIFICADOR_INVALIDO", "TAMANHO_INVALIDO"));
        });

        comPedido("limite por usuário: Ana é barrada, e Bruno, na mesma rede, não", (bd, uuid, codigo) -> {
            for (int i = 0; i < Loja.MAXIMO; i++) {
                Loja.buscar(bd, "ana", Lnln.gerar("Q9", chave), REDE);
            }
            MiniTeste.recusa(Loja.MuitasTentativas.class, () -> Loja.buscar(bd, "ana", codigo, REDE));
            MiniTeste.igual(Loja.buscar(bd, "bruno", codigo, REDE), uuid);
        });

        comPedido("código repetido pede outro sorteio; código inválido, não", (bd, uuid, codigo) -> {
            String outro = Lnln.gerar("Q9", chave);
            var sorteios = new ArrayDeque<>(List.of(codigo, outro));
            MiniTeste.igual(Loja.criarPedido(bd, "ana", "x", sorteios::remove).codigo(), outro);
            int[] vezes = {0};
            var erro = MiniTeste.recusa(SQLException.class, () -> Loja.criarPedido(bd, "ana", "x", () -> {
                vezes[0]++;
                return "A1A1A1A1A1A1A1A1";
            }));
            MiniTeste.casa("CHECK", erro.getMessage());
            MiniTeste.igual(vezes[0], 1);
        });

        MiniTeste.resumo();
    }
}
