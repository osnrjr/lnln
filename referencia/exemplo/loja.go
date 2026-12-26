// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

// Package loja é um exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
//
// O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta.
// usuario vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
package loja

import (
	"crypto/rand"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"time"

	"github.com/mattn/go-sqlite3"

	"lnln"
)

const (
	TipoPedido = "Q9" // num projeto, vem do tipos.json
	Maximo     = 10   // falhas por minuto e por usuário; ajuste ao uso real
	janela     = 60
)

var (
	ErrMuitasTentativas = errors.New("muitas tentativas") // num sistema web: resposta 429
	// ErrNaoEncontrado é a mesma resposta para o que não existe, é inválido ou é de outra pessoa. Num sistema web: 404.
	ErrNaoEncontrado = errors.New("pedido não encontrado")
)

func AbrirBanco(endereco, esquema string) (*sql.DB, error) {
	texto, err := os.ReadFile(esquema)
	if err != nil {
		return nil, err
	}
	bd, err := sql.Open("sqlite3", endereco)
	if err != nil {
		return nil, err
	}
	bd.SetMaxOpenConns(1) // em memória, cada conexão teria um banco próprio
	if _, err := bd.Exec(string(texto)); err != nil {
		return nil, errors.Join(err, bd.Close())
	}
	return bd, nil
}

// novoUUID cria um UUID v4: 122 bits do gerador seguro.
func novoUUID() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	b[6], b[8] = b[6]&0x0f|0x40, b[8]&0x3f|0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[:4], b[4:6], b[6:8], b[8:10], b[10:]), nil
}

// CriarPedido insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes. gerar sorteia o código:
// num projeto, uma função que chame lnln.Gerar(TipoPedido, chave).
func CriarPedido(bd *sql.DB, usuario, descricao string, gerar func() (string, error)) (uuid, codigo string, err error) {
	for i := 0; i < 5; i++ {
		if uuid, err = novoUUID(); err != nil {
			return "", "", err
		}
		if codigo, err = gerar(); err != nil {
			return "", "", err
		}
		_, err = bd.Exec("INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)", uuid, codigo, usuario, descricao)
		if err == nil {
			return uuid, codigo, nil
		}
		var recusa sqlite3.Error
		if !errors.As(err, &recusa) || recusa.ExtendedCode != sqlite3.ErrConstraintUnique {
			return "", "", err
		}
	}
	return "", "", errors.New("5 códigos seguidos já existiam. Verifique o gerador e o banco")
}

// ------------------------------------------------------------ rotas: UUID e dono

func Ver(bd *sql.DB, usuario, uuid string) (string, error) {
	return primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario)
}

func Alterar(bd *sql.DB, usuario, uuid, descricao string) error {
	return mudarUm(bd, "UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?", descricao, uuid, usuario)
}

func Excluir(bd *sql.DB, usuario, uuid string) error {
	return mudarUm(bd, "DELETE FROM pedido WHERE uuid = ? AND dono = ?", uuid, usuario)
}

// VerERRADO: NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.
func VerERRADO(bd *sql.DB, _ /* usuario */, uuid string) (string, error) {
	return primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ?", uuid)
}

// primeiro devolve a única coluna da linha, ou ErrNaoEncontrado.
func primeiro(bd *sql.DB, consulta string, valores ...any) (texto string, err error) {
	err = bd.QueryRow(consulta, valores...).Scan(&texto)
	if errors.Is(err, sql.ErrNoRows) {
		return "", ErrNaoEncontrado
	}
	return texto, err
}

// mudarUm confere que uma linha mudou. Sem isso, a tentativa de Ana pareceria ter dado certo.
func mudarUm(bd *sql.DB, comando string, valores ...any) error {
	r, err := bd.Exec(comando, valores...)
	if err != nil {
		return err
	}
	if n, err := r.RowsAffected(); err != nil || n == 1 {
		return err
	}
	return ErrNaoEncontrado
}

// ------------------------------------------------------------ busca: LNLN e dono

// Buscar devolve o UUID do pedido, para abrir a página. Código inválido, inexistente ou de outra pessoa dão a MESMA
// resposta, ErrNaoEncontrado; só o registro interno os distingue.
func Buscar(bd *sql.DB, usuario, digitado, origem string) (string, error) {
	agora := float64(time.Now().UnixMilli()) / 1000
	var falhas int
	if err := bd.QueryRow("SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?", usuario, agora-janela).Scan(&falhas); err != nil {
		return "", err
	}
	if falhas >= Maximo {
		return "", ErrMuitasTentativas
	}
	r := lnln.Validar(digitado)
	evento := r.Erro
	if r.Valido {
		uuid, err := primeiro(bd, "SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?", r.Canonico, usuario)
		if !errors.Is(err, ErrNaoEncontrado) {
			return uuid, err // achou, ou o banco falhou
		}
		switch _, err := primeiro(bd, "SELECT 1 FROM pedido WHERE id_interno = ?", r.Canonico); {
		case err == nil:
			evento = "SEM_PERMISSAO"
		case errors.Is(err, ErrNaoEncontrado):
			evento = "INEXISTENTE"
		default:
			return "", err
		}
	}
	if _, err := bd.Exec("INSERT INTO evento VALUES (?, ?, ?, ?, ?)", agora, usuario, origem, "busca de pedido", evento); err != nil { // sem o código
		return "", err
	}
	return "", ErrNaoEncontrado
}
