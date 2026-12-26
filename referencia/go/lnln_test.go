// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Testes do motor, os mesmos de ../python/test_lnln.py.  Rodar:  go test ./...
package lnln

import (
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
)

type caso struct {
	Canonico, Formatado, Tipo, Inteiro, Entrada, Erro, Aviso, Classe, Exibido string
	Dados14                                                                   string          `json:"dados_14"`
	SorteioHex                                                                string          `json:"sorteio_hex"`
	TipoEsperado                                                              json.RawMessage `json:"tipo_esperado"`
	Usados, Erros                                                             []string
	Registro                                                                  json.RawMessage
}

var vetores = func() (v struct {
	Versao         string `json:"versao_especificacao"`
	Chave          string `json:"chave_de_teste"`
	Pesos          []int
	Modulo         int
	Reservados     []string `json:"tipos_reservados"`
	Validos        []caso
	Invalidos      []caso
	Normalizacao   []caso
	TipoEsperado   []caso `json:"tipo_esperado"`
	DerivacaoTipo  []caso `json:"derivacao_tipo"`
	DerivacaoID    []caso `json:"derivacao_id"`
	DerivacaoOutra struct {
		Chave string
		Tipos []caso
	} `json:"derivacao_tipo_outra_chave"`
	Registros []caso
	Exibicao  []caso
}) {
	texto, err := os.ReadFile("../../vetores-teste.json")
	if err == nil {
		err = json.Unmarshal(texto, &v)
	}
	if err != nil {
		panic(err)
	}
	return v
}()

// igual compara pelo conteúdo.
func igual(t *testing.T, obtido, esperado any) {
	t.Helper()
	if !reflect.DeepEqual(obtido, esperado) {
		t.Fatalf("obtido %#v, esperado %#v", obtido, esperado)
	}
}

func casa(t *testing.T, regex, texto string) {
	t.Helper()
	if !regexp.MustCompile(`(?s)` + regex).MatchString(texto) {
		t.Fatalf("%q não casa com %s", texto, regex)
	}
}

// certo devolve o valor e para o teste se houver erro.
func certo[T any](t *testing.T) func(T, error) T {
	return func(valor T, err error) T {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
		return valor
	}
}

// recusa confere que houve erro, da espécie pedida se ela não for nil, e devolve a mensagem.
func recusa(t *testing.T, err, especie error) string {
	t.Helper()
	if err == nil || (especie != nil && !errors.Is(err, especie)) {
		t.Fatalf("esperado erro %v, obtido %v", especie, err)
	}
	return err.Error()
}

func TestConstantesNormativas(t *testing.T) {
	igual(t, Versao, vetores.Versao)
	igual(t, Pesos(), vetores.Pesos)
	igual(t, Modulo, vetores.Modulo)
	igual(t, TiposReservados(), vetores.Reservados)
	igual(t, PorTipo, int64(Pares*Pares*Pares)*(Pares*Pares*Pares))
	Pesos()[0], TiposReservados()[0] = 0, "A1" // quem recebe a lista não altera o motor
	igual(t, Pesos(), vetores.Pesos)
	igual(t, TiposReservados(), vetores.Reservados)
}

func TestVetoresValidos(t *testing.T) {
	texto := certo[string](t)
	for _, v := range vetores.Validos {
		igual(t, texto(Montar(v.Dados14)), v.Canonico)
		igual(t, Formatar(v.Canonico), v.Formatado)
		igual(t, ExtrairTipo(v.Formatado), v.Tipo)
		igual(t, texto(ExtrairDados(v.Formatado)), v.Dados14)
		igual(t, Validar(v.Formatado), Resultado{Valido: true, Canonico: v.Canonico})
		n := certo[int64](t)(ParaInteiro(v.Formatado))
		igual(t, strconv.FormatInt(n, 10), v.Inteiro)
		igual(t, texto(DeInteiro(n)), v.Canonico)
	}
	_, err := ParaInteiro("X")
	recusa(t, err, nil)
	for _, n := range []int64{-1, Pares * PorTipo} {
		_, err = DeInteiro(n)
		recusa(t, err, nil)
	}
}

func TestVetoresInvalidos(t *testing.T) {
	for _, v := range vetores.Invalidos {
		igual(t, Validar(v.Entrada), Resultado{Erro: v.Erro})
	}
}

func TestNormalizacaoETipoEsperado(t *testing.T) {
	for _, v := range vetores.Normalizacao {
		igual(t, Validar(v.Entrada).Canonico, v.Canonico)
	}
	igual(t, Normalizar("i1-\u0131\u0130\u017f\u212a"), "I1") // letras de fora do ASCII nunca viram I, S nem K
	for _, v := range vetores.TipoEsperado {
		var tipos []string
		if json.Unmarshal(v.TipoEsperado, &tipos) != nil {
			tipos = []string{strings.Trim(string(v.TipoEsperado), `"`)}
		}
		r := certo[Resultado](t)(ValidarTipo(v.Entrada, tipos...))
		igual(t, []any{r.Valido, r.Aviso}, []any{true, v.Aviso})
	}
	for _, tipo := range []string{"", "q9", "Q9\n"} {
		_, err := ValidarTipo(vetores.Validos[0].Canonico, tipo)
		recusa(t, err, ErrTipo)
	}
}

func TestTodaTrocaETransposicaoSaoDetectadas(t *testing.T) {
	for _, v := range vetores.Validos {
		s := v.Canonico
		for i := range s {
			for _, ch := range Letras + Digitos + "0" {
				if string(ch) != s[i:i+1] && Validar(s[:i]+string(ch)+s[i+1:]).Valido {
					t.Fatalf("%s: troca na posição %d não detectada", s, i+1)
				}
			}
			for j := i + 1; j < 16; j++ {
				trocado := []byte(s)
				trocado[i], trocado[j] = s[j], s[i]
				if s[i] != s[j] && Validar(string(trocado)).Valido {
					t.Fatalf("%s: transposição %d-%d não detectada", s, i+1, j+1)
				}
			}
		}
	}
}

func TestDerivacaoDaChave(t *testing.T) {
	texto := certo[string](t)
	for _, v := range vetores.DerivacaoTipo {
		igual(t, texto(SortearTipo(v.Classe, v.Usados, vetores.Chave, nil)), v.Tipo)
	}
	for _, v := range vetores.DerivacaoOutra.Tipos {
		igual(t, texto(SortearTipo(v.Classe, nil, vetores.DerivacaoOutra.Chave, nil)), v.Tipo)
	}
	for _, v := range vetores.DerivacaoID {
		sorteio := certo[[]byte](t)(hex.DecodeString(v.SorteioHex))
		igual(t, texto(GerarComSorteio(v.Tipo, vetores.Chave, sorteio)), v.Canonico)
	}
	todos := TiposSorteaveis()
	igual(t, len(todos), 230)
	_, err := SortearTipo("pedido", todos, vetores.Chave, nil)
	casa(t, "cheio", recusa(t, err, nil))
	igual(t, texto(SortearTipo("pedido", todos[1:], vetores.Chave, nil)), "A1")
}

func TestGeracao(t *testing.T) {
	vistos := map[string]bool{}
	for i := 0; i < 300; i++ {
		codigo := certo[string](t)(Gerar("R1", vetores.Chave))
		vistos[codigo] = true
		igual(t, certo[Resultado](t)(ValidarTipo(codigo, "R1")), Resultado{Valido: true, Canonico: codigo})
	}
	igual(t, len(vistos), 300)
	for _, tipo := range []string{"R0", "1R", "r1", "R", "R11", "11", "", "R1\n"} {
		_, err := Gerar(tipo, vetores.Chave)
		recusa(t, err, ErrTipo)
	}
}

func TestChaveObrigatoriaENuncaExibida(t *testing.T) {
	quase := vetores.Chave[1:] + "g"
	for _, ruim := range []string{"", "abc", vetores.Chave[1:], quase, vetores.Chave + "\n"} {
		_, err := Gerar("R1", ruim)
		igual(t, strings.Contains(recusa(t, err, ErrChave), quase[:8]), false)
	}
	t.Setenv(VariavelChave, "")
	_, err := Gerar("R1", ChaveDoAmbiente())
	recusa(t, err, ErrChave)
	t.Setenv(VariavelChave, vetores.Chave)
	igual(t, Validar(certo[string](t)(Gerar("R1", ChaveDoAmbiente()))).Valido, true)
	casa(t, `^[0-9a-f]{64}$`, certo[string](t)(NovaChave()))
}

func TestCandidatosDeCorrecao(t *testing.T) {
	certa := vetores.Validos[0].Canonico
	ultimo := "1"
	if certa[15] == '1' {
		ultimo = "2"
	}
	igual(t, slices.Contains(CandidatosCorrecao(certa[:15]+ultimo), certa), true)
	igual(t, len(CandidatosCorrecao(certa)), 0)
}
