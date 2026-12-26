// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

package main

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"lnln"
)

func TestLinhaDeComando(t *testing.T) {
	t.Setenv(lnln.VariavelChave, "")
	pasta := t.TempDir()
	arquivo, env, csv := filepath.Join(pasta, "tipos.json"), filepath.Join(pasta, ".env"), filepath.Join(pasta, "codigos.csv")
	escrever := func(caminho, texto string) {
		if err := os.WriteFile(caminho, []byte(texto), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	// conferir roda o comando, compara o código de saída e procura o texto.
	conferir := func(codigo int, regex string, args ...string) {
		t.Helper()
		var saida strings.Builder
		if obtido := rodar(args, &saida, &saida); obtido != codigo || !regexp.MustCompile(`(?s)`+regex).MatchString(saida.String()) {
			t.Fatalf("%q: saída %d, esperada %d; %s", args, obtido, codigo, saida.String())
		}
	}
	chave, err := lnln.NovaChave()
	if err != nil {
		t.Fatal(err)
	}
	escrever(env, "OUTRA=1\r\nLNLN_CHAVE=\""+chave+"\"\r\n")
	conferir(1, "registro não encontrado", "registrar", arquivo, "pedido", "--env", env)
	conferir(0, "Registro novo", "novo", arquivo)
	conferir(1, "já existe", "novo", arquivo)
	conferir(1, "defina LNLN_CHAVE", "registrar", arquivo, "pedido")
	conferir(0, "pedido com hífen\n.. cliente", "registrar", arquivo, "pedido", "cliente", "--env", env)
	conferir(0, "2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma", "conferir", arquivo)
	conferir(1, "uma classe por vez", "registrar", arquivo, "um", "dois", "--reservado", "Z7")
	conferir(0, `Z7 sistema \(reservado; tabela única\)`, "registrar", arquivo, "sistema", "--reservado=Z7")
	conferir(0, "cliente sem hífen", "hifen", arquivo, "nao")
	conferir(0, "pedido com hífen\n.. cliente sem hífen", "hifen", arquivo, "sim", "pedido")
	conferir(1, "não registrada", "hifen", arquivo, "sim", "nao_existe")
	conferir(1, "com ou sem", "hifen", arquivo, "geral")
	conferir(0, `^LNLN_CHAVE=[0-9a-f]{64}\n$`, "chave")
	for _, errado := range [][]string{{}, {"nada"}, {"novo"}, {"hifen", arquivo, "talvez"}, {"listar", arquivo, "--env", env}, {"registrar", arquivo, "x", "--env"}} {
		conferir(2, "", errado...)
	}
	texto, err := os.ReadFile(arquivo)
	if err != nil {
		t.Fatal(err)
	}
	escrever(arquivo, strings.ReplaceAll(string(texto), "cliente", "pedido"))
	conferir(1, "CLASSE_DUPLICADA", "conferir", arquivo)

	os.Remove(arquivo)
	escrever(csv, "pedido,Q9\r\npedido, B3\n\"cliente\",B3\n")
	conferir(1, "falta decidir", "refazer", arquivo, csv)
	conferir(2, "classe=tipo", "refazer", arquivo, csv, "--atual", "pedido")
	conferir(0, `Q9 pedido \(tabela única; antes: B3\)`, "refazer", arquivo, csv, "--atual", "pedido=Q9", "--compartilhar")
	os.Remove(arquivo)
	for _, ruim := range []string{"", "pedido\n", "classe,codigo\n"} {
		escrever(csv, ruim)
		conferir(1, "Erro", "refazer", arquivo, csv)
	}
	if _, err := os.Stat(arquivo); err == nil {
		t.Fatal("um registro foi criado a partir de um CSV inválido")
	}
}
