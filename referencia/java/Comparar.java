// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import lnln.Json;
import lnln.Lnln;
import lnln.Registro;

public class Comparar {
    public static void main(String[] args) throws IOException {
        Map<?, ?> entrada = (Map<?, ?>) Json.ler(new String(System.in.readAllBytes(), StandardCharsets.UTF_8));
        Map<String, Object> respostas = new LinkedHashMap<>();
        entrada.forEach((operacao, casos) -> {
            List<Object> lista = new ArrayList<>();
            for (Object caso : (List<?>) casos) {
                try {
                    lista.add(responder((String) operacao, (List<?>) caso));
                } catch (IllegalArgumentException recusa) { // recusa da entrada; qualquer outro erro é defeito
                    lista.add("ERRO");
                }
            }
            respostas.put((String) operacao, lista);
        });
        System.out.write(Json.escrever(respostas).getBytes(StandardCharsets.UTF_8));
        System.out.flush();
    }

    @SuppressWarnings("unchecked")
    private static Object responder(String operacao, List<?> a) {
        String texto = !a.isEmpty() && a.get(0) instanceof String s ? s : null;
        return switch (operacao) {
            case "normalizar" -> Lnln.normalizar(texto);
            case "formatar" -> a.size() > 1 ? Lnln.formatar(texto, (Boolean) a.get(1)) : Lnln.formatar(texto);
            case "validar" -> campos(Lnln.validar(texto));
            case "validar_com_tipo" -> campos(a.get(1) instanceof String tipo ? Lnln.validar(texto, tipo) : Lnln.validar(texto, (List<String>) a.get(1)));
            case "extrair_tipo" -> Lnln.extrairTipo(texto);
            case "extrair_dados" -> Lnln.extrairDados(texto);
            case "para_inteiro" -> Long.toString(Lnln.paraInteiro(texto));
            case "de_inteiro" -> Lnln.deInteiro(Long.parseLong(texto));
            case "candidatos_correcao" -> Lnln.candidatosCorrecao(texto);
            case "gerar" -> Lnln.gerar(texto, (String) a.get(1), HexFormat.of().parseHex((String) a.get(2)));
            case "sortear_tipo" -> {
                List<Object> avisos = new ArrayList<>();
                yield List.of(Lnln.sortearTipo(texto, (List<String>) a.get(1), (String) a.get(2), avisos::add), avisos);
            }
            case "conferir_registro" -> Registro.conferir(a.get(0)).stream().map(Registro.Problema::erro).toList();
            case "tipos_sorteaveis" -> Lnln.tiposSorteaveis();
            default -> throw new IllegalStateException("operação desconhecida: " + operacao);
        };
    }

    private static List<Object> campos(Lnln.Resultado r) {
        return Arrays.asList(r.valido(), r.erro(), r.canonico(), r.aviso());
    }
}
