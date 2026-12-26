// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Teste com dois usuários (especificação, seção 10.6).  Rodar:  go test
package loja

import (
	"database/sql"
	"encoding/json"
	"errors"
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/mattn/go-sqlite3"

	"lnln"
)

const rede = "198.51.100.7"

func gerar() (string, error) {
	texto, err := os.ReadFile("../../vetores-teste.json")
	if err != nil {
		return "", err
	}
	var v struct {
		Chave string `json:"chave_de_teste"`
	}
	if err := json.Unmarshal(texto, &v); err != nil {
		return "", err
	}
	return lnln.Gerar(TipoPedido, v.Chave)
}

func sortear(t *testing.T) string {
	t.Helper()
	codigo, err := gerar()
	if err != nil {
		t.Fatal(err)
	}
	return codigo
}

// comPedido cria um banco novo, com um pedido de Bruno.
func comPedido(t *testing.T) (bd *sql.DB, uuid, codigo string) {
	t.Helper()
	bd, err := AbrirBanco(":memory:", "esquema.sql")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { bd.Close() })
	uuid, codigo, err = CriarPedido(bd, "bruno", "pedido de Bruno", gerar)
	if err != nil {
		t.Fatal(err)
	}
	return bd, uuid, codigo
}

// espera compara a resposta e a espécie do erro.
func espera(t *testing.T, obtido string, err error, esperado string, especie error) {
	t.Helper()
	if obtido != esperado || !errors.Is(err, especie) {
		t.Fatalf("obtido (%q, %v), esperado (%q, %v)", obtido, err, esperado, especie)
	}
}

func TestAnaNaoVeNemMudaOPedidoDeBruno(t *testing.T) {
	bd, uuid, codigo := comPedido(t) // Ana tem os identificadores verdadeiros
	achado, err := Buscar(bd, "ana", codigo, rede)
	espera(t, achado, err, "", ErrNaoEncontrado)
	texto, err := Ver(bd, "ana", uuid)
	espera(t, texto, err, "", ErrNaoEncontrado)
	espera(t, "", Alterar(bd, "ana", uuid, "trocado"), "", ErrNaoEncontrado)
	espera(t, "", Excluir(bd, "ana", uuid), "", ErrNaoEncontrado)
	texto, err = Ver(bd, "bruno", uuid)
	espera(t, texto, err, "pedido de Bruno", nil)
}

func TestBrunoConsegueTudo(t *testing.T) { // a recusa a Ana veio da permissão
	bd, uuid, codigo := comPedido(t)
	achado, err := Buscar(bd, "bruno", strings.ToLower(codigo), "203.0.113.9")
	espera(t, achado, err, uuid, nil)
	espera(t, "", Alterar(bd, "bruno", uuid, "novo"), "", nil)
	texto, err := Ver(bd, "bruno", uuid)
	espera(t, texto, err, "novo", nil)
	espera(t, "", Excluir(bd, "bruno", uuid), "", nil)
}

func TestSemODonoNemOUUIDProtege(t *testing.T) {
	bd, uuid, _ := comPedido(t)
	texto, err := VerERRADO(bd, "ana", uuid)
	espera(t, texto, err, "pedido de Bruno", nil) // IDOR
	if !regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`).MatchString(uuid) {
		t.Fatalf("%s não é um UUID v4", uuid)
	}
}

func TestMesmaRespostaRegistrosDiferentes(t *testing.T) {
	bd, _, codigo := comPedido(t)
	ultimo := "1"
	if codigo[15] == '1' {
		ultimo = "2"
	}
	for _, digitado := range []string{codigo, sortear(t), codigo[:15] + ultimo, "abc"} {
		achado, err := Buscar(bd, "ana", digitado, rede)
		espera(t, achado, err, "", ErrNaoEncontrado)
	}
	linhas, err := bd.Query("SELECT evento, usuario || origem || rota || evento FROM evento ORDER BY rowid")
	if err != nil {
		t.Fatal(err)
	}
	defer linhas.Close()
	var eventos []string
	for linhas.Next() {
		var evento, tudo string
		if err := linhas.Scan(&evento, &tudo); err != nil {
			t.Fatal(err)
		}
		eventos = append(eventos, evento)
		if strings.Contains(tudo, codigo) {
			t.Fatal("o código apareceu no registro de eventos")
		}
	}
	if !slices.Equal(eventos, []string{"SEM_PERMISSAO", "INEXISTENTE", "VERIFICADOR_INVALIDO", "TAMANHO_INVALIDO"}) {
		t.Fatal(eventos, linhas.Err())
	}
}

func TestLimitePorUsuario(t *testing.T) { // Ana é barrada, e Bruno, na mesma rede, não
	bd, uuid, codigo := comPedido(t)
	for i := 0; i < Maximo; i++ {
		achado, err := Buscar(bd, "ana", sortear(t), rede)
		espera(t, achado, err, "", ErrNaoEncontrado)
	}
	achado, err := Buscar(bd, "ana", codigo, rede)
	espera(t, achado, err, "", ErrMuitasTentativas)
	achado, err = Buscar(bd, "bruno", codigo, rede)
	espera(t, achado, err, uuid, nil)
}

func TestCodigoRepetidoPedeOutroSorteio(t *testing.T) {
	bd, _, repetido := comPedido(t)
	outro := sortear(t)
	fila := []string{repetido, outro}
	_, codigo, err := CriarPedido(bd, "ana", "x", func() (string, error) {
		proximo := fila[0]
		fila = fila[1:]
		return proximo, nil
	})
	espera(t, codigo, err, outro, nil)
	vezes := 0
	_, _, err = CriarPedido(bd, "ana", "x", func() (string, error) { vezes++; return "A1A1A1A1A1A1A1A1", nil })
	var recusa sqlite3.Error
	if !errors.As(err, &recusa) || recusa.ExtendedCode != sqlite3.ErrConstraintCheck || vezes != 1 {
		t.Fatalf("código inválido deveria parar na primeira recusa: %v, %d vezes", err, vezes)
	}
}
