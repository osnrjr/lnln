// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Package lnln implementa o LNLN 1.0.2: identificador interno legível por pessoas.
//
//	r := lnln.Validar("Q9N5-S3F4-V6F3-Z3K5")                      // r.Valido, r.Erro, r.Canonico, r.Aviso
//	codigo, err := lnln.Gerar("Q9", lnln.ChaveDoAmbiente())       // grave com UNIQUE
//
// Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../exemplo/loja.go).
// Só usa a biblioteca padrão. Especificação: ../../LNLN.md.
package lnln

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"regexp"
	"slices"
	"strings"
)

const (
	Versao              = "1.0.2"
	Letras              = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	Digitos             = "123456789"
	Mascara             = "LNLN-LNLN-LNLN-LNLN"
	Pares               = 234                 // 26 letras × 9 números
	PorTipo       int64 = 164_170_508_913_216 // 234^6: combinações dos 12 caracteres sorteados
	Modulo              = 233
	Sorteaveis          = 230 // A1 a Z5
	VariavelChave       = "LNLN_CHAVE"
)

// Erros de Resultado.Erro, na ordem em que são conferidos, e o aviso de Resultado.Aviso.
const (
	TamanhoInvalido     = "TAMANHO_INVALIDO"
	FormatoInvalido     = "FORMATO_INVALIDO"
	VerificadorInvalido = "VERIFICADOR_INVALIDO"
	TipoDiferente       = "TIPO_DIFERENTE"
)

var (
	pesos      = [14]int{46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202}
	reservados = []string{"Z6", "Z7", "Z8", "Z9"}

	regexCanonica = regexp.MustCompile(`^(?:[A-Z][1-9]){8}$`)
	regexTipo     = regexp.MustCompile(`^[A-Z][1-9]$`)
	regexClasse   = regexp.MustCompile(`^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*$`)
	regexChave    = regexp.MustCompile(`^[0-9a-fA-F]{64}$`)
)

// ErrChave indica chave ausente ou sem 64 dígitos hexadecimais. A mensagem nunca mostra a chave.
var ErrChave = errors.New("defina " + VariavelChave + " com 64 dígitos hexadecimais (comando: registro chave)")

// ErrTipo indica um tipo que não é uma letra A–Z seguida de um número 1–9.
var ErrTipo = errors.New("tipo inválido: use uma letra A–Z e um número 1–9 (ex.: R1)")

// Resultado de uma validação. Erro e Aviso são vazios quando não há; Canonico é vazio se o código for inválido.
type Resultado struct {
	Valido   bool
	Erro     string
	Canonico string
	Aviso    string
}

// Pesos devolve os 14 pesos do verificador.
func Pesos() []int { return slices.Clone(pesos[:]) }

// TiposReservados devolve os tipos que nunca saem do sorteio: só por escolha do programador.
func TiposReservados() []string { return slices.Clone(reservados) }

// Normalizar deixa somente A–Z/0–9, em maiúsculas. Percorre bytes: nenhum caractere de fora do ASCII pode virar letra.
func Normalizar(valor string) string {
	saida := make([]byte, 0, len(valor))
	for i := 0; i < len(valor); i++ {
		c := valor[i]
		switch {
		case 'a' <= c && c <= 'z':
			saida = append(saida, c-'a'+'A')
		case 'A' <= c && c <= 'Z', '0' <= c && c <= '9':
			saida = append(saida, c)
		}
	}
	return string(saida)
}

// Formatar devolve a forma de exibição, LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave a forma de Normalizar.
func Formatar(valor string) string {
	c := Normalizar(valor)
	if len(c) != 16 {
		return c
	}
	return c[:4] + "-" + c[4:8] + "-" + c[8:12] + "-" + c[12:]
}

// ValorCaractere devolve A=1 … Z=26; os números 1–9 valem o próprio número.
func ValorCaractere(c byte) (int, error) {
	switch {
	case 'A' <= c && c <= 'Z':
		return int(c) - 64, nil
	case '1' <= c && c <= '9':
		return int(c) - 48, nil
	}
	return 0, errors.New("caractere fora do alfabeto LNLN")
}

// CalcularVerificador devolve o par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).
func CalcularVerificador(dados14 string) (string, error) {
	if len(dados14) != 14 {
		return "", fmt.Errorf("são necessários 14 caracteres de dados; recebidos %d", len(dados14))
	}
	soma := 0
	for i, peso := range pesos {
		v, err := ValorCaractere(dados14[i])
		if err != nil {
			return "", err
		}
		soma += peso * v
	}
	return par(soma % Modulo), nil
}

// par devolve o par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).
func par(indice int) string { return Letras[indice/9:indice/9+1] + Digitos[indice%9:indice%9+1] }

// emPares escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.
func emPares(n int64, quantos int) string {
	saida := ""
	for i := 0; i < quantos; i++ {
		saida = par(int(n%Pares)) + saida
		n /= Pares
	}
	return saida
}

// Montar insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.
func Montar(dados14 string) (string, error) {
	verificador, err := CalcularVerificador(dados14)
	if err != nil {
		return "", err
	}
	return dados14[:2] + verificador + dados14[2:], nil
}

// ExtrairDados devolve os 14 caracteres de dados (o identificador sem as posições 3 e 4).
func ExtrairDados(valor string) (string, error) {
	c := Normalizar(valor)
	if len(c) != 16 {
		return "", errors.New("o identificador canônico tem 16 caracteres")
	}
	return c[:2] + c[4:], nil
}

// ExtrairTipo devolve o tipo da entidade (posições 1 e 2).
func ExtrairTipo(valor string) string {
	c := Normalizar(valor)
	return c[:min(2, len(c))]
}

// Validar confere na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.
func Validar(valor string) Resultado {
	c := Normalizar(valor)
	if len(c) != 16 {
		return Resultado{Erro: TamanhoInvalido}
	}
	if !regexCanonica.MatchString(c) {
		return Resultado{Erro: FormatoInvalido}
	}
	if verificador, err := CalcularVerificador(c[:2] + c[4:]); err != nil || verificador != c[2:4] {
		return Resultado{Erro: VerificadorInvalido}
	}
	return Resultado{Valido: true, Canonico: c}
}

// ValidarTipo valida e compara o tipo com os esperados. O tipo não invalida: se o código for de outro, continua válido e
// traz o aviso TIPO_DIFERENTE. Quem decide é a busca na tabela da classe. O error é só para um tipo esperado malformado.
func ValidarTipo(valor string, tiposEsperados ...string) (Resultado, error) {
	r := Validar(valor)
	if !r.Valido {
		return r, nil
	}
	for _, tipo := range tiposEsperados {
		if !regexTipo.MatchString(tipo) {
			return Resultado{}, ErrTipo
		}
	}
	if !slices.Contains(tiposEsperados, r.Canonico[:2]) {
		r.Aviso = TipoDiferente
	}
	return r, nil
}

// ------------------------------------------------------------ chave e geração

// NovaChave cria uma chave para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.
func NovaChave() (string, error) {
	bytes, err := sortearBytes(32)
	return hex.EncodeToString(bytes), err
}

func sortearBytes(quantos int) ([]byte, error) {
	bytes := make([]byte, quantos)
	if _, err := rand.Read(bytes); err != nil {
		return nil, fmt.Errorf("o sistema não forneceu números aleatórios seguros: %w", err)
	}
	return bytes, nil
}

// ChaveDoAmbiente lê LNLN_CHAVE. Não há valor padrão: sem ela, devolve "", que Gerar recusa.
func ChaveDoAmbiente() string { return os.Getenv(VariavelChave) }

// derivar calcula HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo
// modulo. O resto é calculado byte a byte: nenhum valor intermediário passa de 63 bits.
func derivar(chave, uso, contexto, complemento string, modulo int64) (int64, error) {
	if !regexChave.MatchString(chave) {
		return 0, ErrChave
	}
	bytes, err := hex.DecodeString(chave)
	if err != nil {
		return 0, ErrChave
	}
	mac := hmac.New(sha256.New, bytes)
	mac.Write([]byte(strings.Join([]string{"LNLN-" + Versao, uso, contexto, complemento}, "|")))
	var resto int64
	for _, b := range mac.Sum(nil) {
		resto = (resto*256 + int64(b)) % modulo
	}
	return resto, nil
}

// Gerar cria um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema. A
// unicidade NÃO é garantida aqui: use UNIQUE no banco e tente de novo em caso de colisão (Registro.Emitir).
func Gerar(tipo, chave string) (string, error) {
	sorteio, err := sortearBytes(16)
	if err != nil {
		return "", err
	}
	return GerarComSorteio(tipo, chave, sorteio)
}

// GerarComSorteio é só para testes: com o sorteio informado, o resultado é sempre o mesmo. Em uso normal, chame Gerar.
func GerarComSorteio(tipo, chave string, sorteio []byte) (string, error) {
	if !regexTipo.MatchString(tipo) {
		return "", ErrTipo
	}
	if len(sorteio) != 16 {
		return "", errors.New("o sorteio tem 16 bytes")
	}
	n, err := derivar(chave, "id", tipo, hex.EncodeToString(sorteio), PorTipo)
	if err != nil {
		return "", err
	}
	return Montar(tipo + emPares(n, 6))
}

// SortearTipo escolhe o tipo de uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já
// for de outra classe, chama aoColidir (que pode ser nil) e repete com a tentativa seguinte. Nunca devolve um reservado.
func SortearTipo(classe string, usados []string, chave string, aoColidir func(tipo string)) (string, error) {
	if !regexClasse.MatchString(classe) {
		return "", fmt.Errorf("nome de classe inválido: %q. Use minúsculas sem acento (ex.: pedido, vendas.pedido)", classe)
	}
	if !slices.ContainsFunc(TiposSorteaveis(), func(t string) bool { return !slices.Contains(usados, t) }) {
		return "", fmt.Errorf("registro cheio: os %d tipos sorteáveis já têm dono. Para continuar, escolha um reservado (Z6 a Z9), que aceita várias classes", Sorteaveis)
	}
	for tentativa := 0; ; tentativa++ {
		indice, err := derivar(chave, "tipo", classe, fmt.Sprint(tentativa), Sorteaveis)
		if err != nil {
			return "", err
		}
		tipo := par(int(indice))
		if !slices.Contains(usados, tipo) {
			return tipo, nil
		}
		if aoColidir != nil {
			aoColidir(tipo)
		}
	}
}

// TiposSorteaveis devolve os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.
func TiposSorteaveis() []string {
	tipos := make([]string, Sorteaveis)
	for i := range tipos {
		tipos[i] = par(i)
	}
	return tipos
}

// ------------------------------------------------------------ forma compacta e correção

// ParaInteiro devolve a forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits.
func ParaInteiro(valor string) (int64, error) {
	r := Validar(valor)
	if !r.Valido {
		return 0, fmt.Errorf("identificador inválido: %s", r.Erro)
	}
	dados, err := ExtrairDados(r.Canonico)
	if err != nil {
		return 0, err
	}
	var n int64
	for i := 0; i < 14; i += 2 {
		n = n*Pares + int64(dados[i]-'A')*9 + int64(dados[i+1]-'1')
	}
	return n, nil
}

// DeInteiro devolve o identificador canônico a partir da forma compacta.
func DeInteiro(n int64) (string, error) {
	if n < 0 || n >= Pares*PorTipo {
		return "", errors.New("inteiro fora do intervalo do LNLN")
	}
	return Montar(emPares(n, 7))
}

// CandidatosCorrecao é para atendimento humano: identificadores válidos que diferem do informado em um só caractere.
// Confirme no banco e nunca corrija automaticamente.
func CandidatosCorrecao(valor string) []string {
	c := Normalizar(valor)
	saida := []string{}
	if !regexCanonica.MatchString(c) || Validar(c).Valido {
		return saida
	}
	for i := range c {
		alfabeto := Letras
		if i%2 == 1 {
			alfabeto = Digitos
		}
		for _, ch := range alfabeto {
			candidato := c[:i] + string(ch) + c[i+1:]
			if candidato != c && Validar(candidato).Valido {
				saida = append(saida, candidato)
			}
		}
	}
	return saida
}
