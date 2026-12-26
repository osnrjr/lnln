// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Comando registro: administra o registro de tipos do LNLN (a opção --env lê a chave de um arquivo .env).
//
//	registro chave                                      cria uma chave para o .env
//	registro novo tipos.json                            começa o registro de um projeto novo
//	registro registrar tipos.json pedido cliente --env .env
//	registro registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
//	registro hifen tipos.json nao                       exibição geral: sim ou nao
//	registro hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
//	registro refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
//	registro conferir tipos.json                        sai com erro se houver conflito
//	registro listar tipos.json
//
// Saída: 0 certo, 1 recusado, 2 comando escrito errado. Compile com go build: go run troca todo erro por 1.
package main

import (
	"encoding/csv"
	"errors"
	"fmt"
	"io"
	"math"
	"os"
	"regexp"
	"slices"
	"strings"

	"lnln"
)

// errUso marca um comando escrito errado.
var errUso = errors.New("uso")

func uso(formato string, args ...any) error {
	return fmt.Errorf("%w: %s (registro sem argumentos mostra os comandos)", errUso, fmt.Sprintf(formato, args...))
}

type acao struct {
	opcoes         map[string]bool // true = pede valor
	minimo, maximo int
}

var (
	nomes = []string{"chave", "novo", "registrar", "refazer", "hifen", "conferir", "listar"}
	acoes = map[string]acao{
		"chave":     {nil, 0, 0},
		"novo":      {nil, 1, 1},
		"registrar": {map[string]bool{"env": true, "reservado": true}, 2, math.MaxInt},
		"refazer":   {map[string]bool{"atual": true, "compartilhar": false}, 2, 2},
		"hifen":     {nil, 2, math.MaxInt},
		"conferir":  {nil, 1, 1},
		"listar":    {nil, 1, 1},
	}
	linhaChave = regexp.MustCompile(`(?m)^(?:export )?[ \t]*` + lnln.VariavelChave + `[ \t]*=(.*)$`)
)

func main() { os.Exit(rodar(os.Args[1:], os.Stdout, os.Stderr)) }

func rodar(args []string, saida, erros io.Writer) int {
	linhas, err := executar(args, func(texto string) { fmt.Fprintln(erros, texto) })
	if err != nil {
		fmt.Fprintln(erros, "Erro:", err)
		if errors.Is(err, errUso) {
			return 2
		}
		return 1
	}
	for _, linha := range linhas {
		fmt.Fprintln(saida, linha)
	}
	return 0
}

func executar(argv []string, avisar func(string)) ([]string, error) {
	if len(argv) == 0 || !slices.Contains(nomes, argv[0]) {
		return nil, fmt.Errorf("%w: registro %s ... (veja o começo de cmd/registro/main.go)", errUso, strings.Join(nomes, "|"))
	}
	nome := argv[0]
	args, opcoes, err := separar(argv[1:], acoes[nome].opcoes)
	if err != nil {
		return nil, err
	}
	if len(args) < acoes[nome].minimo || len(args) > acoes[nome].maximo {
		return nil, uso("%s: quantidade de argumentos incorreta", nome)
	}
	if nome == "chave" {
		chave, err := lnln.NovaChave()
		return []string{lnln.VariavelChave + "=" + chave}, err
	}
	arquivo := args[0]
	chave := lnln.ChaveDoAmbiente()
	switch nome {
	case "novo":
		_, err := lnln.Criar(arquivo, chave, avisar)
		return []string{"Registro novo: " + arquivo + ". Versione este arquivo junto com o código."}, err
	case "refazer":
		if err := refazer(arquivo, args[1], opcoes); err != nil {
			return nil, err
		}
	}
	if env, tem := opcoes["env"]; tem {
		if chave, err = chaveDoEnv(env[0]); err != nil {
			return nil, err
		}
	}
	r, err := lnln.Abrir(arquivo, chave, avisar)
	if err != nil {
		return nil, err
	}
	switch nome {
	case "registrar":
		err = registrar(r, args[1:], opcoes["reservado"])
	case "hifen":
		err = definirHifen(r, args[1], args[2:])
	case "conferir":
		return resumir(r)
	}
	if err != nil {
		return nil, err
	}
	var linhas []string
	for _, classe := range r.Classes() {
		linha, err := descrever(r, classe)
		if err != nil {
			return nil, err
		}
		linhas = append(linhas, linha)
	}
	return linhas, nil
}

func separar(argv []string, aceitas map[string]bool) (args []string, opcoes map[string][]string, err error) {
	opcoes = map[string][]string{}
	for i := 0; i < len(argv); i++ {
		texto, eOpcao := strings.CutPrefix(argv[i], "--")
		if !eOpcao {
			args = append(args, argv[i])
			continue
		}
		nome, valor, temValor := strings.Cut(texto, "=")
		pedeValor, aceita := aceitas[nome]
		if !aceita || (!pedeValor && temValor) {
			return nil, nil, uso("opção desconhecida: %s", argv[i])
		}
		if pedeValor && !temValor {
			if i++; i == len(argv) {
				return nil, nil, uso("--%s pede um valor", nome)
			}
			valor = argv[i]
		}
		opcoes[nome] = append(opcoes[nome], valor)
	}
	return args, opcoes, nil
}

func registrar(r *lnln.Registro, classes, reservado []string) error {
	if len(reservado) > 0 && len(classes) > 1 {
		return errors.New("com --reservado, informe uma classe por vez")
	}
	for _, classe := range classes {
		var err error
		if len(reservado) > 0 {
			_, err = r.RegistrarReservado(classe, reservado[0])
		} else {
			_, err = r.Registrar(classe)
		}
		if err != nil {
			return err
		}
	}
	return nil
}

func definirHifen(r *lnln.Registro, escolha string, classes []string) error {
	if !slices.Contains([]string{"sim", "nao", "geral"}, escolha) {
		return uso("hifen: use sim, nao ou geral")
	}
	if len(classes) == 0 {
		if escolha == "geral" {
			return errors.New("o padrão geral precisa ser com ou sem hífen")
		}
		return r.DefinirHifen(escolha == "sim")
	}
	for _, classe := range classes {
		var err error
		if escolha == "geral" {
			err = r.SeguirHifenGeral(classe)
		} else {
			err = r.DefinirHifenDaClasse(classe, escolha == "sim")
		}
		if err != nil {
			return err
		}
	}
	return nil
}

func lerTexto(caminho string) (string, error) {
	var texto []byte
	var err error
	if caminho == "-" {
		texto, err = io.ReadAll(os.Stdin)
	} else {
		texto, err = os.ReadFile(caminho)
	}
	return strings.ReplaceAll(string(texto), "\r\n", "\n"), err
}

// chaveDoEnv devolve a chave do arquivo ou, se não estiver nele, "", que será recusada se for preciso sortear.
func chaveDoEnv(caminho string) (string, error) {
	texto, err := lerTexto(caminho)
	if m := linhaChave.FindStringSubmatch(texto); m != nil {
		return strings.Trim(strings.TrimSpace(m[1]), `'"`), err
	}
	return "", err
}

func refazer(arquivo, origem string, opcoes map[string][]string) error {
	texto, err := lerTexto(origem)
	if err != nil {
		return err
	}
	leitor := csv.NewReader(strings.NewReader(texto))
	leitor.FieldsPerRecord = 2
	leitor.TrimLeadingSpace = true
	linhas, err := leitor.ReadAll()
	if err != nil {
		return fmt.Errorf("%s: esperado \"classe,código\" em cada linha: %w", origem, err)
	}
	if len(linhas) == 0 {
		return fmt.Errorf("%s está vazio: não há códigos para refazer o registro", origem)
	}
	var codigos []lnln.CodigoGravado
	for _, l := range linhas {
		codigos = append(codigos, lnln.CodigoGravado{Classe: strings.TrimSpace(l[0]), Codigo: strings.TrimSpace(l[1])})
	}
	atuais := map[string]string{}
	for _, texto := range opcoes["atual"] {
		classe, tipo, certo := strings.Cut(texto, "=")
		if !certo {
			return uso("--atual: use classe=tipo, por exemplo pedido=Q9")
		}
		atuais[classe] = tipo
	}
	_, compartilhar := opcoes["compartilhar"]
	return lnln.Refazer(arquivo, codigos, atuais, compartilhar)
}

func resumir(r *lnln.Registro) ([]string, error) {
	tipos := map[string]bool{}
	var unica []string
	for _, classe := range r.Classes() {
		tipo, err1 := r.Tipo(classe)
		antes, err2 := r.Anteriores(classe)
		usa, err3 := r.UsaTabelaUnica(classe)
		if err := errors.Join(err1, err2, err3); err != nil {
			return nil, err
		}
		for _, t := range append(antes, tipo) {
			tipos[t] = true
		}
		if usa {
			unica = append(unica, classe)
		}
	}
	for _, t := range lnln.TiposReservados() {
		delete(tipos, t)
	}
	if len(unica) == 0 {
		unica = []string{"nenhuma"}
	}
	return []string{fmt.Sprintf("Registro íntegro: %d de %d tipos sorteáveis em uso; classes que usam a tabela única: %s.",
		len(tipos), lnln.Sorteaveis, strings.Join(unica, ", "))}, nil
}

func descrever(r *lnln.Registro, classe string) (string, error) {
	tipo, err1 := r.Tipo(classe)
	antes, err2 := r.Anteriores(classe)
	unica, err3 := r.UsaTabelaUnica(classe)
	if err := errors.Join(err1, err2, err3); err != nil {
		return "", err
	}
	var notas []string
	if slices.Contains(lnln.TiposReservados(), tipo) {
		notas = append(notas, "reservado")
	}
	if unica {
		notas = append(notas, "tabela única")
	}
	if len(antes) > 0 {
		notas = append(notas, "antes: "+strings.Join(antes, ", "))
	}
	linha := tipo + " " + classe
	if len(notas) > 0 {
		linha += " (" + strings.Join(notas, "; ") + ")"
	}
	if r.MostraHifen(classe) {
		return linha + " com hífen", nil
	}
	return linha + " sem hífen", nil
}
