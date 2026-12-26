// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Comando comparar responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve
// {operação: [respostas]}.
package main

import (
	"encoding/hex"
	"encoding/json"
	"log"
	"os"
	"strconv"

	"lnln"
)

func main() {
	var entrada map[string][][]json.RawMessage
	if err := json.NewDecoder(os.Stdin).Decode(&entrada); err != nil {
		log.Fatal(err)
	}
	respostas := map[string][]any{}
	for operacao, casos := range entrada {
		for _, args := range casos {
			resposta, err := responder(operacao, args)
			if err != nil {
				resposta = "ERRO"
			}
			respostas[operacao] = append(respostas[operacao], resposta)
		}
	}
	if err := json.NewEncoder(os.Stdout).Encode(respostas); err != nil {
		log.Fatal(err)
	}
}

func ler[T any](bruto json.RawMessage) (valor T) {
	if err := json.Unmarshal(bruto, &valor); err != nil {
		log.Fatalf("%s: %v", bruto, err)
	}
	return valor
}

func campos(r lnln.Resultado) []any {
	ouNulo := func(texto string) any {
		if texto == "" {
			return nil
		}
		return texto
	}
	return []any{r.Valido, ouNulo(r.Erro), r.Canonico, ouNulo(r.Aviso)}
}

func responder(operacao string, a []json.RawMessage) (any, error) {
	if operacao == "tipos_sorteaveis" {
		return lnln.TiposSorteaveis(), nil
	}
	if operacao == "conferir_registro" {
		problemas, err := lnln.ConferirRegistro(a[0])
		if err != nil {
			log.Fatal(err)
		}
		erros := []string{}
		for _, p := range problemas {
			erros = append(erros, p.Erro)
		}
		return erros, nil
	}
	texto := ler[string](a[0])
	switch operacao {
	case "normalizar":
		return lnln.Normalizar(texto), nil
	case "formatar":
		if len(a) > 1 && !ler[bool](a[1]) {
			return lnln.Normalizar(texto), nil
		}
		return lnln.Formatar(texto), nil
	case "validar":
		return campos(lnln.Validar(texto)), nil
	case "validar_com_tipo":
		var tipos []string
		if a[1][0] == '"' {
			tipos = []string{ler[string](a[1])}
		} else {
			tipos = ler[[]string](a[1])
		}
		r, err := lnln.ValidarTipo(texto, tipos...)
		return campos(r), err
	case "extrair_tipo":
		return lnln.ExtrairTipo(texto), nil
	case "extrair_dados":
		return lnln.ExtrairDados(texto)
	case "para_inteiro":
		n, err := lnln.ParaInteiro(texto)
		return strconv.FormatInt(n, 10), err
	case "de_inteiro":
		n, err := strconv.ParseInt(texto, 10, 64)
		if err != nil {
			log.Fatal(err)
		}
		return lnln.DeInteiro(n)
	case "candidatos_correcao":
		return lnln.CandidatosCorrecao(texto), nil
	case "gerar":
		sorteio, err := hex.DecodeString(ler[string](a[2]))
		if err != nil {
			log.Fatal(err)
		}
		return lnln.GerarComSorteio(texto, ler[string](a[1]), sorteio)
	case "sortear_tipo":
		avisos := []string{}
		tipo, err := lnln.SortearTipo(texto, ler[[]string](a[1]), ler[string](a[2]), func(t string) { avisos = append(avisos, t) })
		return []any{tipo, avisos}, err
	}
	log.Fatalf("operação desconhecida: %s", operacao)
	return nil, nil
}
