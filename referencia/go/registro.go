// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

package lnln

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"maps"
	"os"
	"slices"
	"strings"
	"sync/atomic"
	"time"
)

// Registro de tipos: decide e guarda, num arquivo JSON, qual tipo (par LN) identifica cada classe/objeto.
//
// O tipo é sorteado a partir da chave do projeto e do nome da classe. Depois de atribuído, vale o que está no arquivo:
// trocar ou perder a chave não muda nenhum tipo existente.
//
// Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias goroutines. A linha de comando está em
// cmd/registro. Especificação: ../../LNLN.md, seção 5.
type Registro struct {
	caminho string
	chave   string
	avisar  func(string)
	estado  atomic.Pointer[estado]
}

// EsperaTrava é o tempo à espera de outro processo que esteja registrando. Só mude antes de usar o registro.
var EsperaTrava = 10 * time.Second

var (
	// ErrAusente: o arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.
	ErrAusente = errors.New("registro não encontrado. Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos " +
		"códigos já gravados (refazer). Se o projeto está começando agora, crie um (novo)")
	ErrJaExiste     = errors.New("o registro já existe. Nada foi alterado")
	ErrTrava        = errors.New("outro processo está registrando tipos")
	ErrClasse       = errors.New("classe não registrada")
	ErrFaltaDecidir = errors.New("falta decidir")
	ErrColisoes     = errors.New("5 códigos seguidos já existiam. Verifique o gerador e o banco")
)

// Problema apontado por ConferirRegistro.
type Problema struct{ Erro, Detalhe string }

// ErroConflito traz todos os problemas de um registro recusado.
type ErroConflito struct{ Problemas []Problema }

func (e *ErroConflito) Error() string {
	partes := make([]string, len(e.Problemas))
	for i, p := range e.Problemas {
		partes[i] = p.Erro + ": " + p.Detalhe
	}
	return strings.Join(partes, "; ")
}

// ------------------------------------------------------------ JSON
// O arquivo é regravado com os campos na ordem em que estavam. Um map do Go perderia essa ordem.

type campo struct {
	nome  string
	valor any
}

type objeto []campo

func (o objeto) procurar(nome string) (any, bool) {
	for _, c := range o {
		if c.nome == nome {
			return c.valor, true
		}
	}
	return nil, false
}

func (o objeto) tem(nome string) bool {
	_, ok := o.procurar(nome)
	return ok
}

// com devolve uma cópia com o campo trocado, no lugar em que está, ou acrescentado no fim.
func (o objeto) com(nome string, valor any) objeto {
	novo := slices.Clone(o)
	for i := range novo {
		if novo[i].nome == nome {
			novo[i].valor = valor
			return novo
		}
	}
	return append(novo, campo{nome, valor})
}

func (o objeto) sem(nome string) objeto {
	return slices.DeleteFunc(slices.Clone(o), func(c campo) bool { return c.nome == nome })
}

func lerJSON(texto []byte) (any, error) {
	d := json.NewDecoder(bytes.NewReader(texto))
	valor, err := lerValor(d)
	if err != nil {
		return nil, fmt.Errorf("JSON inválido: %w", err)
	}
	if _, err := d.Token(); err != io.EOF {
		return nil, errors.New("JSON inválido: há texto depois do fim")
	}
	return valor, nil
}

// lerValor confia no Decoder para a sintaxe: Token recusa vírgula, chave ou dois-pontos fora do lugar.
func lerValor(d *json.Decoder) (any, error) {
	t, err := d.Token()
	if err != nil {
		return nil, err
	}
	switch t {
	case json.Delim('{'):
		o := objeto{}
		for d.More() {
			nome, err := d.Token()
			if err != nil {
				return nil, err
			}
			valor, err := lerValor(d)
			if err != nil {
				return nil, err
			}
			o = o.com(nome.(string), valor)
		}
		_, err = d.Token()
		return o, err
	case json.Delim('['):
		lista := []any{}
		for d.More() {
			valor, err := lerValor(d)
			if err != nil {
				return nil, err
			}
			lista = append(lista, valor)
		}
		_, err = d.Token()
		return lista, err
	}
	return t, nil
}

// emLinha escreve numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.
func emLinha(valor any) string {
	switch v := valor.(type) {
	case objeto:
		partes := make([]string, len(v))
		for i, c := range v {
			partes[i] = emLinha(c.nome) + ": " + emLinha(c.valor)
		}
		return "{" + strings.Join(partes, ", ") + "}"
	case []any:
		partes := make([]string, len(v))
		for i, x := range v {
			partes[i] = emLinha(x)
		}
		return "[" + strings.Join(partes, ", ") + "]"
	}
	var b strings.Builder
	e := json.NewEncoder(&b)
	e.SetEscapeHTML(false)
	if err := e.Encode(valor); err != nil {
		panic(err) // só há textos e booleanos
	}
	return strings.TrimSuffix(b.String(), "\n")
}

// ------------------------------------------------------------ conferência

func classeDoItem(o objeto) string { v, _ := o.procurar("classe"); return v.(string) }
func tipoDoItem(o objeto) string   { v, _ := o.procurar("tipo"); return v.(string) }

func anterioresDoItem(o objeto) []string {
	v, _ := o.procurar("anteriores")
	lista, _ := v.([]any)
	tipos := make([]string, len(lista))
	for i, t := range lista {
		tipos[i] = t.(string)
	}
	return tipos
}

// tiposDoItem devolve o tipo atual e, depois dele, os anteriores.
func tiposDoItem(o objeto) []string { return append([]string{tipoDoItem(o)}, anterioresDoItem(o)...) }

func itemBemFormado(valor any) bool {
	item, ok := valor.(objeto)
	if !ok || !item.tem("classe") || !item.tem("tipo") {
		return false
	}
	for _, c := range item {
		certo := false
		switch c.nome {
		case "classe", "tipo":
			_, certo = c.valor.(string)
		case "hifen":
			_, certo = c.valor.(bool)
		case "reservado", "compartilhado":
			certo = c.valor == any(true)
		case "anteriores":
			lista, eLista := c.valor.([]any)
			certo = eLista && len(lista) > 0 && !slices.ContainsFunc(lista, func(t any) bool { _, texto := t.(string); return !texto })
		}
		if !certo {
			return false
		}
	}
	tipos := tiposDoItem(item) // os anteriores não se repetem nem incluem o tipo atual
	slices.Sort(tipos)
	return len(slices.Compact(slices.Clone(tipos))) == len(tipos)
}

// ConferirRegistro aponta todos os problemas do texto JSON de um registro, na ordem em que aparecem. Lista vazia quer
// dizer registro íntegro. O error é só para o que não for JSON.
func ConferirRegistro(texto []byte) ([]Problema, error) {
	valor, err := lerJSON(texto)
	if err != nil {
		return nil, err
	}
	return conferir(valor), nil
}

func conferir(valor any) []Problema {
	registro, _ := valor.(objeto)
	versao, _ := registro.procurar("versao")
	lista, _ := registro.procurar("tipos")
	itens, temLista := lista.([]any)
	hifen, temHifen := registro.procurar("hifen")
	_, hifenCerto := hifen.(bool)
	estranho := slices.ContainsFunc(registro, func(c campo) bool { return !slices.Contains([]string{"versao", "hifen", "tipos"}, c.nome) })
	if versao != any(Versao) || !temLista || (temHifen && !hifenCerto) || estranho {
		return []Problema{{"ESTRUTURA_INVALIDA", `esperado {"versao": "` + Versao + `", "tipos": [...]} e, se quiser, "hifen": true ou false`}}
	}
	type dono struct {
		classe      string
		compartilha bool
	}
	problemas := []Problema{}
	apontar := func(erro, formato string, args ...any) {
		problemas = append(problemas, Problema{erro, fmt.Sprintf(formato, args...)})
	}
	porClasse := map[string]string{}
	donos := map[string]dono{}
	for i, valor := range itens {
		if !itemBemFormado(valor) {
			apontar("ESTRUTURA_INVALIDA", "item %d", i+1)
			continue
		}
		item := valor.(objeto)
		classe, tipo, compartilha := classeDoItem(item), tipoDoItem(item), item.tem("compartilhado")
		if !regexClasse.MatchString(classe) {
			apontar("CLASSE_INVALIDA", "%s", classe)
		}
		if outro, repetida := porClasse[classe]; repetida {
			apontar("CLASSE_DUPLICADA", "%s aparece com %s e %s", classe, outro, tipo)
		} else {
			porClasse[classe] = tipo
		}
		if reservado := slices.Contains(reservados, tipo); reservado != item.tem("reservado") && regexTipo.MatchString(tipo) {
			if reservado {
				apontar("TIPO_RESERVADO", `%s usa %s sem a marca "reservado": true`, classe, tipo)
			} else {
				apontar("TIPO_RESERVADO", "%s usa %s marcado como reservado, mas ele é um tipo comum", classe, tipo)
			}
		}
		for _, t := range tiposDoItem(item) {
			if !regexTipo.MatchString(t) {
				apontar("TIPO_INVALIDO", "%s usa %q", classe, t)
			}
			d, ocupado := donos[t]
			if !ocupado {
				donos[t] = dono{classe, compartilha}
			} else if d.classe != classe && !slices.Contains(reservados, t) && !(compartilha && d.compartilha) {
				apontar("TIPO_DUPLICADO", "%s pertence a %s e a %s", t, d.classe, classe)
			}
		}
	}
	return problemas
}

// ------------------------------------------------------------ arquivo

// estado é o conteúdo do arquivo. Nunca é alterado: cada mudança cria outro.
type estado struct {
	hifen bool
	itens []objeto
}

func (e *estado) posicao(classe string) int {
	return slices.IndexFunc(e.itens, func(o objeto) bool { return classeDoItem(o) == classe })
}

func (e *estado) item(classe string) (objeto, error) {
	if i := e.posicao(classe); i >= 0 {
		return e.itens[i], nil
	}
	return nil, fmt.Errorf("%w: %q", ErrClasse, classe)
}

func (e *estado) classes(tipo string) []string {
	saida := []string{}
	for _, o := range e.itens {
		if slices.Contains(tiposDoItem(o), tipo) {
			saida = append(saida, classeDoItem(o))
		}
	}
	return saida
}

// Abrir lê um registro existente. avisar recebe os avisos de tipo já ocupado; com nil, eles vão para a saída de erros.
func Abrir(caminho, chave string, avisar func(string)) (*Registro, error) {
	if avisar == nil {
		avisar = func(texto string) { fmt.Fprintln(os.Stderr, texto) }
	}
	r := &Registro{caminho: caminho, chave: chave, avisar: avisar}
	e, err := ler(caminho)
	if err != nil {
		return nil, err
	}
	r.estado.Store(e)
	return r, nil
}

// Criar começa o registro vazio de um projeto novo. Recusa se o arquivo já existir.
func Criar(caminho, chave string, avisar func(string)) (*Registro, error) {
	if err := estrear(caminho, nil); err != nil {
		return nil, err
	}
	return Abrir(caminho, chave, avisar)
}

// CodigoGravado é um código, ou só os 2 primeiros caracteres dele, encontrado na tabela de uma classe.
type CodigoGravado struct{ Classe, Codigo string }

// Refazer recria um registro perdido a partir dos códigos já gravados. Basta um de cada tipo que aparece em cada tabela.
// Não usa a chave e só grava o arquivo; depois, chame Abrir.
//
// Duas situações dependem do programador; sem a decisão, devolve ErrFaltaDecidir e nada é gravado:
//   - classe com mais de um tipo: atuais (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
//   - tipo sorteável em mais de uma classe: com compartilhar, elas passam a usar a tabela única.
func Refazer(caminho string, codigos []CodigoGravado, atuais map[string]string, compartilhar bool) error {
	var classes, tipos []string // na ordem em que aparecem
	porClasse, classesDoTipo := map[string][]string{}, map[string][]string{}
	incluir := func(lista []string, valor string) []string {
		if slices.Contains(lista, valor) {
			return lista
		}
		return append(lista, valor)
	}
	for _, g := range codigos {
		codigo := Normalizar(g.Codigo)
		if r := Validar(codigo); len(codigo) != 2 && !r.Valido {
			return fmt.Errorf("código inválido em %s: %q (%s)", g.Classe, g.Codigo, r.Erro)
		}
		tipo := codigo[:2]
		classes, tipos = incluir(classes, g.Classe), incluir(tipos, tipo)
		porClasse[g.Classe] = incluir(porClasse[g.Classe], tipo)
		classesDoTipo[tipo] = incluir(classesDoTipo[tipo], g.Classe)
	}
	var duvidas, dividem []string
	for _, classe := range classes {
		if _, decidido := atuais[classe]; len(porClasse[classe]) > 1 && !decidido {
			duvidas = append(duvidas, fmt.Sprintf("%s tem os tipos %s: escolha o atual", classe, strings.Join(porClasse[classe], ", ")))
		}
	}
	for _, classe := range slices.Sorted(maps.Keys(atuais)) {
		if !slices.Contains(porClasse[classe], atuais[classe]) {
			duvidas = append(duvidas, fmt.Sprintf("%s não é um tipo de %s", atuais[classe], classe))
		}
	}
	for _, tipo := range tipos {
		if donas := classesDoTipo[tipo]; len(donas) > 1 && !slices.Contains(reservados, tipo) {
			dividem = append(dividem, donas...)
			if !compartilhar {
				duvidas = append(duvidas, fmt.Sprintf("%s está em %s: confirme o compartilhamento", tipo, strings.Join(donas, ", ")))
			}
		}
	}
	if len(duvidas) > 0 {
		return fmt.Errorf("%w. %s", ErrFaltaDecidir, strings.Join(duvidas, "; "))
	}
	itens := make([]objeto, len(classes))
	for i, classe := range classes {
		tipo, decidido := atuais[classe]
		if !decidido {
			tipo = porClasse[classe][0]
		}
		item := objeto{{"classe", classe}, {"tipo", tipo}}
		if slices.Contains(reservados, tipo) {
			item = item.com("reservado", true)
		}
		if slices.Contains(dividem, classe) {
			item = item.com("compartilhado", true)
		}
		antes := []any{}
		for _, t := range porClasse[classe] {
			if t != tipo {
				antes = append(antes, t)
			}
		}
		if len(antes) > 0 {
			item = item.com("anteriores", antes)
		}
		itens[i] = item
	}
	return estrear(caminho, itens)
}

func estrear(caminho string, itens []objeto) error {
	return comTrava(caminho, func() error {
		if _, err := os.Lstat(caminho); err == nil {
			return fmt.Errorf("%s: %w", caminho, ErrJaExiste)
		} else if !errors.Is(err, fs.ErrNotExist) {
			return err
		}
		return gravar(caminho, &estado{hifen: true, itens: itens})
	})
}

func ler(caminho string) (*estado, error) {
	texto, err := os.ReadFile(caminho)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, fmt.Errorf("%s: %w", caminho, ErrAusente)
	} else if err != nil {
		return nil, err
	}
	valor, err := lerJSON(texto)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", caminho, err)
	}
	if problemas := conferir(valor); len(problemas) > 0 {
		return nil, &ErroConflito{problemas}
	}
	registro := valor.(objeto)
	e := &estado{hifen: true}
	if h, tem := registro.procurar("hifen"); tem {
		e.hifen = h.(bool)
	}
	tipos, _ := registro.procurar("tipos")
	for _, item := range tipos.([]any) {
		e.itens = append(e.itens, item.(objeto))
	}
	return e, nil
}

// comTrava deixa só um processo por vez distribuir tipos: sem isso, a segunda gravação apagaria a primeira.
func comTrava(caminho string, acao func() error) (err error) {
	trava := caminho + ".trava"
	limite := time.Now().Add(EsperaTrava)
	for {
		arquivo, err := os.OpenFile(trava, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
		if err == nil {
			arquivo.Close()
			break
		}
		if !errors.Is(err, fs.ErrExist) {
			return err
		}
		if time.Now().After(limite) {
			return fmt.Errorf("%w. Se não houver nenhum, apague %s", ErrTrava, trava)
		}
		time.Sleep(50 * time.Millisecond)
	}
	defer func() { err = errors.Join(err, os.Remove(trava)) }()
	return acao()
}

func gravar(caminho string, e *estado) error {
	itens := make([]any, len(e.itens))
	linhas := make([]string, len(e.itens))
	for i, o := range e.itens {
		itens[i], linhas[i] = o, "    "+emLinha(o)
	}
	if problemas := conferir(objeto{{"versao", Versao}, {"tipos", itens}}); len(problemas) > 0 {
		return &ErroConflito{problemas} // nada com conflito chega ao arquivo
	}
	lista := "[]"
	if len(linhas) > 0 {
		lista = "[\n" + strings.Join(linhas, ",\n") + "\n  ]"
	}
	texto := fmt.Sprintf("{\n  \"versao\": \"%s\",\n  \"hifen\": %t,\n  \"tipos\": %s\n}\n", Versao, e.hifen, lista)
	if err := os.WriteFile(caminho+".novo", []byte(texto), 0o644); err != nil {
		return err
	}
	return os.Rename(caminho+".novo", caminho)
}

// mudar relê o arquivo, com a trava, grava o que acao devolver e só depois troca o estado em memória. Se acao devolver nil,
// nada muda.
func (r *Registro) mudar(acao func(atual *estado) (*estado, error)) error {
	return comTrava(r.caminho, func() error {
		atual, err := ler(r.caminho) // outro processo pode ter gravado desde a abertura
		if err != nil {
			return err
		}
		novo, err := acao(atual)
		if err != nil {
			return err
		}
		if novo == nil {
			novo = atual
		} else if err := gravar(r.caminho, novo); err != nil {
			return err
		}
		r.estado.Store(novo)
		return nil
	})
}

// ------------------------------------------------------------ tipos

// Classes devolve todas as classes, na ordem do registro.
func (r *Registro) Classes() []string {
	saida := []string{}
	for _, o := range r.estado.Load().itens {
		saida = append(saida, classeDoItem(o))
	}
	return saida
}

// Tipo devolve o tipo atual de uma classe; ErrClasse se ela não estiver no registro.
func (r *Registro) Tipo(classe string) (string, error) {
	item, err := r.estado.Load().item(classe)
	if err != nil {
		return "", err
	}
	return tipoDoItem(item), nil
}

// Anteriores devolve os tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.
func (r *Registro) Anteriores(classe string) ([]string, error) {
	item, err := r.estado.Load().item(classe)
	if err != nil {
		return nil, err
	}
	return anterioresDoItem(item), nil
}

// ClassesDoCodigo devolve as que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.
func (r *Registro) ClassesDoCodigo(valor string) []string {
	return r.estado.Load().classes(ExtrairTipo(valor))
}

// UsaTabelaUnica diz se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).
func (r *Registro) UsaTabelaUnica(classe string) (bool, error) {
	item, err := r.estado.Load().item(classe)
	return item.tem("reservado") || item.tem("compartilhado"), err
}

// Registrar atribui por sorteio e grava o tipo de uma classe nova. Se o sorteado já tiver dono, avisa e sorteia o
// próximo. Classe já registrada mantém o tipo que tem.
func (r *Registro) Registrar(classe string) (string, error) { return r.registrar(classe, "") }

// RegistrarReservado usa um tipo de Z6 a Z9, escolhido pelo programador, que pode já servir a outras classes.
func (r *Registro) RegistrarReservado(classe, reservado string) (string, error) {
	if !slices.Contains(reservados, reservado) {
		return "", fmt.Errorf("%q não é um tipo reservado. Só %s podem ser escolhidos", reservado, strings.Join(reservados, ", "))
	}
	return r.registrar(classe, reservado)
}

func (r *Registro) registrar(classe, reservado string) (tipo string, err error) {
	err = r.mudar(func(atual *estado) (*estado, error) {
		if item, err := atual.item(classe); err == nil {
			tipo = tipoDoItem(item)
			if reservado != "" && reservado != tipo {
				return nil, fmt.Errorf("%s já tem o tipo %s, que não pode mudar", classe, tipo)
			}
			return nil, nil
		}
		novo := objeto{{"classe", classe}}
		if reservado != "" {
			tipo = reservado
			if outras := atual.classes(tipo); len(outras) > 0 {
				r.avisar(fmt.Sprintf("Aviso: %s também é o tipo de %s. A tabela única impede códigos iguais entre elas.", tipo, strings.Join(outras, ", ")))
			}
			novo = novo.com("tipo", tipo).com("reservado", true)
		} else {
			var usados []string
			for _, o := range atual.itens {
				usados = append(usados, tiposDoItem(o)...)
			}
			var err error
			tipo, err = SortearTipo(classe, usados, r.chave, func(t string) {
				donas := atual.classes(t)
				r.avisar(fmt.Sprintf("Aviso: %s já pertence a %s. Sorteando o próximo tipo para %s.", t, donas[len(donas)-1], classe))
			})
			if err != nil {
				return nil, err
			}
			novo = novo.com("tipo", tipo)
		}
		return &estado{atual.hifen, append(slices.Clone(atual.itens), novo)}, nil
	})
	if err != nil {
		return "", err
	}
	return tipo, nil
}

// ------------------------------------------------------------ códigos

// Gerar cria um código para a classe. Para gravar, prefira Emitir.
func (r *Registro) Gerar(classe string) (string, error) {
	tipo, err := r.Tipo(classe)
	if err != nil {
		return "", err
	}
	return Gerar(tipo, r.chave)
}

// Emitir gera e grava um código, sorteando outro se o banco recusar, até 5 vezes. gravar deve, numa só transação, inserir na
// tabela da classe e, se tabelaUnica, também em lnln_emitido; devolve false (com a transação desfeita) quando a restrição
// de unicidade recusar. Qualquer outro erro do banco deve ser devolvido em error, que encerra as tentativas.
func (r *Registro) Emitir(classe string, gravar func(codigo string, tabelaUnica bool) (bool, error)) (string, error) {
	unica, err := r.UsaTabelaUnica(classe)
	if err != nil {
		return "", err
	}
	for i := 0; i < 5; i++ {
		codigo, err := r.Gerar(classe)
		if err != nil {
			return "", err
		}
		if gravou, err := gravar(codigo, unica); err != nil {
			return "", err
		} else if gravou {
			return codigo, nil
		}
	}
	return "", fmt.Errorf("%s: %w", classe, ErrColisoes)
}

// Validar confere a estrutura e avisa se o tipo não for de nenhuma classe do registro.
func (r *Registro) Validar(valor string) Resultado {
	res := Validar(valor)
	if res.Valido && len(r.ClassesDoCodigo(valor)) == 0 {
		res.Aviso = TipoDiferente
	}
	return res
}

// ValidarClasse confere a estrutura e avisa se o tipo não for da classe.
func (r *Registro) ValidarClasse(valor, classe string) (Resultado, error) {
	item, err := r.estado.Load().item(classe)
	if err != nil {
		return Resultado{}, err
	}
	return ValidarTipo(valor, tiposDoItem(item)...)
}

// ------------------------------------------------------------ exibição

// DefinirHifen muda a exibição geral. Pode mudar a qualquer momento, porque não altera nenhum código gravado.
func (r *Registro) DefinirHifen(hifen bool) error {
	return r.mudar(func(atual *estado) (*estado, error) { return &estado{hifen, atual.itens}, nil })
}

// DefinirHifenDaClasse muda a exibição só de uma classe.
func (r *Registro) DefinirHifenDaClasse(classe string, hifen bool) error {
	return r.trocarItem(classe, func(o objeto) objeto { return o.sem("hifen").com("hifen", hifen) })
}

// SeguirHifenGeral desfaz DefinirHifenDaClasse.
func (r *Registro) SeguirHifenGeral(classe string) error {
	return r.trocarItem(classe, func(o objeto) objeto { return o.sem("hifen") })
}

func (r *Registro) trocarItem(classe string, troca func(objeto) objeto) error {
	return r.mudar(func(atual *estado) (*estado, error) {
		item, err := atual.item(classe)
		if err != nil {
			return nil, err
		}
		itens := slices.Clone(atual.itens)
		itens[atual.posicao(classe)] = troca(item)
		return &estado{atual.hifen, itens}, nil
	})
}

// MostraHifen devolve o que vale para a classe: a configuração dela ou, se não houver (ou com classe ""), a geral.
func (r *Registro) MostraHifen(classe string) bool {
	e := r.estado.Load()
	if item, err := e.item(classe); err == nil {
		if h, tem := item.procurar("hifen"); tem {
			return h.(bool)
		}
	}
	return e.hifen
}

// Exibir devolve o código como deve aparecer na tela. Com classe "", ela é deduzida do tipo; num tipo com várias classes
// não há como deduzir, e vale a configuração geral.
func (r *Registro) Exibir(valor, classe string) string {
	if possiveis := r.ClassesDoCodigo(valor); classe == "" && len(possiveis) == 1 {
		classe = possiveis[0]
	}
	if r.MostraHifen(classe) {
		return Formatar(valor)
	}
	return Normalizar(valor)
}
