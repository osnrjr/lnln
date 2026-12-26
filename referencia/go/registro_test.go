// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

package lnln

import (
	"bufio"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

// O teste de registros simultâneos abre outros processos com este mesmo programa.
func TestMain(m *testing.M) {
	if n := os.Getenv("LNLN_TESTE_FILHO"); n != "" {
		r, err := Abrir(os.Getenv("LNLN_TESTE_ARQUIVO"), vetores.Chave, calado)
		fmt.Println("pronto")
		bufio.NewReader(os.Stdin).ReadString('\n')
		for i := 0; i < 10 && err == nil; i++ {
			_, err = r.Registrar(fmt.Sprintf("p%s_%d", n, i))
		}
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func calado(string) {}

func caminho(t *testing.T) string { return filepath.Join(t.TempDir(), "tipos.json") }

func criar(t *testing.T, arquivo string) *Registro {
	t.Helper()
	return certo[*Registro](t)(Criar(arquivo, vetores.Chave, calado))
}

func abrir(t *testing.T, arquivo string) *Registro {
	t.Helper()
	return certo[*Registro](t)(Abrir(arquivo, vetores.Chave, calado))
}

func registrar(t *testing.T, r *Registro, classes ...string) {
	t.Helper()
	for _, classe := range classes {
		certo[string](t)(r.Registrar(classe))
	}
}

func conteudo(t *testing.T, arquivo string) string {
	t.Helper()
	return string(certo[[]byte](t)(os.ReadFile(arquivo)))
}

func escrever(t *testing.T, arquivo, texto string) {
	t.Helper()
	if err := os.WriteFile(arquivo, []byte(texto), 0o644); err != nil {
		t.Fatal(err)
	}
}

func soTipos(t *testing.T, r *Registro) (tipos []string) {
	t.Helper()
	for _, classe := range r.Classes() {
		tipos = append(tipos, certo[string](t)(r.Tipo(classe)))
	}
	return tipos
}

func distintos(lista []string) int {
	copia := slices.Clone(lista)
	slices.Sort(copia)
	return len(slices.Compact(copia))
}

func arquivos(t *testing.T, arquivo string) (nomes []string) {
	t.Helper()
	for _, e := range certo[[]os.DirEntry](t)(os.ReadDir(filepath.Dir(arquivo))) {
		nomes = append(nomes, e.Name())
	}
	return nomes
}

func TestConferirCadaConflito(t *testing.T) {
	for _, v := range vetores.Registros {
		erros := []string{}
		for _, p := range certo[[]Problema](t)(ConferirRegistro(v.Registro)) {
			erros = append(erros, p.Erro)
		}
		igual(t, erros, v.Erros)
	}
	igual(t, certo[[]Problema](t)(ConferirRegistro([]byte("null")))[0].Erro, "ESTRUTURA_INVALIDA")
}

func TestRegistrarEEstavelENaoRepete(t *testing.T) {
	arquivo := caminho(t)
	r := criar(t, arquivo)
	for i := 0; i < 230; i++ {
		registrar(t, r, fmt.Sprintf("classe_%d", i))
	}
	tipos := soTipos(t, r)
	igual(t, slices.Sorted(slices.Values(tipos)), TiposSorteaveis())
	_, err := r.Registrar("mais_uma")
	casa(t, "cheio.*escolha um reservado", recusa(t, err, nil))
	reaberto := certo[*Registro](t)(Abrir(arquivo, certo[string](t)(NovaChave()), calado)) // outra chave não muda o que já existe
	igual(t, soTipos(t, reaberto), tipos)
	igual(t, certo[string](t)(reaberto.Registrar("classe_7")), tipos[7])
	for _, classe := range []string{"extra_1", "extra_2"} {
		igual(t, certo[string](t)(r.RegistrarReservado(classe, "Z6")), "Z6")
	}
}

func TestTrocarOuPerderAChave(t *testing.T) {
	arquivo := caminho(t)
	antes := criar(t, arquivo)
	ids := map[string]string{}
	for i := 0; i < 40; i++ {
		classe := fmt.Sprintf("classe_%d", i)
		registrar(t, antes, classe)
		ids[classe] = certo[string](t)(antes.Gerar(classe))
	}
	depois := certo[*Registro](t)(Abrir(arquivo, certo[string](t)(NovaChave()), calado))
	for i := 0; i < 40; i++ {
		registrar(t, depois, fmt.Sprintf("nova_%d", i))
	}
	igual(t, distintos(soTipos(t, depois)), 80)
	for classe, id := range ids {
		igual(t, certo[string](t)(depois.Tipo(classe)), certo[string](t)(antes.Tipo(classe)))
		igual(t, certo[Resultado](t)(depois.ValidarClasse(id, classe)).Aviso, "")
	}
	semChave := certo[*Registro](t)(Abrir(arquivo, "", calado))
	igual(t, certo[string](t)(semChave.Registrar("classe_0")), certo[string](t)(antes.Tipo("classe_0")))
	_, err := semChave.Registrar("outra")
	recusa(t, err, ErrChave)
}

func TestTipoComDonoAvisaESorteiaOProximo(t *testing.T) {
	arquivo := caminho(t)
	var tipos []string
	for _, v := range vetores.DerivacaoTipo {
		if v.Classe == "pedido" {
			tipos = append(tipos, v.Tipo)
		}
	}
	escrever(t, arquivo, `{"versao": "1.0.2", "tipos": [{"classe": "antiga", "tipo": "`+tipos[0]+`"}]}`)
	var avisos []string
	r := certo[*Registro](t)(Abrir(arquivo, vetores.Chave, func(texto string) { avisos = append(avisos, texto) }))
	igual(t, certo[string](t)(r.Registrar("pedido")), tipos[1])
	casa(t, tipos[0]+" já pertence a antiga", avisos[0])
}

func TestReservadoSoPorEscolha(t *testing.T) {
	arquivo := caminho(t)
	var avisos []string
	// escolher não sorteia, então não usa a chave
	semChave := certo[*Registro](t)(Criar(arquivo, "", func(texto string) { avisos = append(avisos, texto) }))
	igual(t, certo[string](t)(semChave.RegistrarReservado("sistema", "Z9")), "Z9")
	casa(t, `"reservado": true`, conteudo(t, arquivo))
	for _, par := range [][2]string{{"sistema", "Z8"}, {"outra", "A1"}, {"outra", "Z5"}, {"outra", ""}} {
		_, err := semChave.RegistrarReservado(par[0], par[1])
		recusa(t, err, nil)
	}
	certo[string](t)(semChave.RegistrarReservado("auditoria", "Z9"))
	casa(t, "Z9 também é o tipo de sistema.*tabela única", avisos[0])
	_, err := semChave.Gerar("sistema")
	recusa(t, err, ErrChave)
	r := abrir(t, arquivo)
	id := certo[string](t)(r.Gerar("sistema"))
	igual(t, r.ClassesDoCodigo(id), []string{"sistema", "auditoria"})
	igual(t, certo[Resultado](t)(r.ValidarClasse(id, "auditoria")).Aviso, "")
}

func TestNomeMaliciosoNaoAlteraOArquivo(t *testing.T) {
	arquivo := caminho(t)
	r := criar(t, arquivo)
	texto := conteudo(t, arquivo)
	for _, classe := range []string{`a", "tipo": "Z8`, "a\nb", "a\n", "Pedido", ""} {
		_, err := r.RegistrarReservado(classe, "Z9")
		var conflito *ErroConflito
		igual(t, errors.As(err, &conflito), true)
	}
	igual(t, conteudo(t, arquivo), texto)
}

func TestRegistrosSimultaneosNaoSePerdem(t *testing.T) {
	arquivo := caminho(t)
	r := criar(t, arquivo)
	var processos []*exec.Cmd
	var largada []func()
	for n := 1; n <= 3; n++ {
		p := exec.Command(os.Args[0])
		p.Env = append(os.Environ(), fmt.Sprintf("LNLN_TESTE_FILHO=%d", n), "LNLN_TESTE_ARQUIVO="+arquivo)
		p.Stderr = os.Stderr
		entrada, err1 := p.StdinPipe()
		saida, err2 := p.StdoutPipe()
		if err := errors.Join(err1, err2, p.Start()); err != nil {
			t.Fatal(err)
		}
		igual(t, certo[string](t)(bufio.NewReader(saida).ReadString('\n')), "pronto\n") // todos abriram o arquivo vazio
		processos = append(processos, p)
		largada = append(largada, func() { fmt.Fprintln(entrada) })
	}
	for _, largar := range largada {
		largar()
	}
	var grupo sync.WaitGroup
	for i := 0; i < 20; i++ {
		grupo.Add(1)
		go func() {
			defer grupo.Done()
			if _, err := r.Registrar(fmt.Sprintf("t_%d", i)); err != nil {
				t.Error(err)
			}
			r.MostraHifen("t_0") // ler durante a gravação também é seguro
		}()
	}
	grupo.Wait()
	for _, p := range processos {
		if err := p.Wait(); err != nil {
			t.Fatal(err)
		}
	}
	tipos := soTipos(t, abrir(t, arquivo))
	igual(t, []int{len(tipos), distintos(tipos)}, []int{50, 50})
	igual(t, arquivos(t, arquivo), []string{"tipos.json"})
}

func TestTravaAbandonadaEApontada(t *testing.T) {
	arquivo := caminho(t)
	r := criar(t, arquivo)
	escrever(t, arquivo+".trava", "")
	defer func(antes time.Duration) { EsperaTrava = antes }(EsperaTrava)
	EsperaTrava = 0
	_, err := r.Registrar("pedido")
	casa(t, "apague .*trava", recusa(t, err, ErrTrava))
	igual(t, len(abrir(t, arquivo).Classes()), 0)
}

func TestGerarValidarEEmitirPorClasse(t *testing.T) {
	r := criar(t, caminho(t))
	registrar(t, r, "pedido", "cliente")
	certo[string](t)(r.RegistrarReservado("sistema", "Z9"))
	id := certo[string](t)(r.Gerar("pedido"))
	igual(t, r.Validar(id).Aviso, "")
	igual(t, certo[Resultado](t)(r.ValidarClasse(id, "pedido")).Aviso, "")
	igual(t, r.ClassesDoCodigo(id), []string{"pedido"})
	igual(t, certo[Resultado](t)(r.ValidarClasse(id, "cliente")), Resultado{Valido: true, Canonico: id, Aviso: TipoDiferente})
	_, err := r.Gerar("nao_registrada")
	recusa(t, err, ErrClasse)
	_, err = r.UsaTabelaUnica("nao_registrada")
	recusa(t, err, ErrClasse)

	var recebidos []string
	emitido := certo[string](t)(r.Emitir("sistema", func(codigo string, unica bool) (bool, error) {
		igual(t, unica, true)
		recebidos = append(recebidos, codigo)
		return len(recebidos) == 3, nil
	}))
	igual(t, []any{distintos(recebidos), recebidos[2]}, []any{3, emitido})
	_, err = r.Emitir("pedido", func(string, bool) (bool, error) { return false, nil })
	recusa(t, err, ErrColisoes)
	vezes, errBanco := 0, errors.New("banco fora do ar")
	_, err = r.Emitir("pedido", func(string, bool) (bool, error) { vezes++; return false, errBanco })
	recusa(t, err, errBanco)
	igual(t, vezes, 1) // outro erro do banco não é colisão
}

func TestRegistroAusenteNaoCriaOutroSozinho(t *testing.T) {
	arquivo := caminho(t)
	_, err := Abrir(arquivo, vetores.Chave, calado)
	casa(t, "git.*refazer.*novo", recusa(t, err, ErrAusente))
	r := criar(t, arquivo)
	registrar(t, r, "pedido")
	os.Remove(arquivo) // sumiu com o sistema aberto
	_, err = r.Registrar("cliente")
	recusa(t, err, ErrAusente)
	igual(t, len(arquivos(t, arquivo)), 0)
	criar(t, arquivo)
	_, err = Criar(arquivo, vetores.Chave, calado)
	recusa(t, err, ErrJaExiste)
	_, err = Criar(filepath.Join(filepath.Dir(arquivo), "nao", "tipos.json"), vetores.Chave, calado)
	recusa(t, err, fs.ErrNotExist)
}

func TestRefazerPelosCodigosGravados(t *testing.T) {
	arquivo := caminho(t)
	original := criar(t, arquivo)
	for i := 0; i < 20; i++ {
		registrar(t, original, fmt.Sprintf("classe_%d", i))
	}
	certo[string](t)(original.RegistrarReservado("sistema", "Z9"))
	certo[string](t)(original.RegistrarReservado("auditoria", "Z9"))
	var gravados []CodigoGravado
	for _, classe := range original.Classes() {
		gravados = append(gravados, CodigoGravado{classe, certo[string](t)(original.Gerar(classe))},
			CodigoGravado{classe, Formatar(certo[string](t)(original.Gerar(classe)))})
	}
	texto := conteudo(t, arquivo)
	os.Remove(arquivo)
	if err := Refazer(arquivo, gravados, nil, false); err != nil {
		t.Fatal(err)
	}
	igual(t, conteudo(t, arquivo), texto)
	recusa(t, Refazer(arquivo, gravados, nil, false), ErrJaExiste)
}

func TestRefazerSoGravaDepoisDasDecisoes(t *testing.T) {
	arquivo := caminho(t)
	gravados := []CodigoGravado{{"pedido", "Q9"}, {"pedido", "B3"}, {"cliente", "B3"}, {"produto", "E5"}}
	casa(t, "pedido tem os tipos Q9, B3.*B3 está em pedido, cliente", recusa(t, Refazer(arquivo, gravados, nil, false), ErrFaltaDecidir))
	for _, atuais := range []map[string]string{{"pedido": "A1"}, {"nao_existe": "Q9", "pedido": "Q9"}} {
		casa(t, "não é um tipo de", recusa(t, Refazer(arquivo, gravados, atuais, true), ErrFaltaDecidir))
	}
	for _, ruim := range []string{"Q9N5-S3F4-V6F3-Z3K6", "K12WF22MT5RQ7L", ""} {
		casa(t, "código inválido em pedido", recusa(t, Refazer(arquivo, []CodigoGravado{{"pedido", ruim}}, nil, false), nil))
	}
	igual(t, len(arquivos(t, arquivo)), 0)
	if err := Refazer(arquivo, gravados, map[string]string{"pedido": "Q9"}, true); err != nil {
		t.Fatal(err)
	}
	r := abrir(t, arquivo)
	igual(t, r.Classes(), []string{"pedido", "cliente", "produto"})
	igual(t, soTipos(t, r), []string{"Q9", "B3", "E5"})
	igual(t, certo[[]string](t)(r.Anteriores("pedido")), []string{"B3"})
	for classe, usa := range map[string]bool{"pedido": true, "cliente": true, "produto": false} {
		igual(t, certo[bool](t)(r.UsaTabelaUnica(classe)), usa)
	}
	antigo := certo[string](t)(Montar("B3A1A1A1A1A1A1"))
	igual(t, certo[Resultado](t)(r.ValidarClasse(antigo, "pedido")).Aviso, "") // tipo antigo segue reconhecido
	for i := 0; i < 227; i++ {
		registrar(t, r, fmt.Sprintf("classe_%d", i))
	}
	igual(t, distintos(soTipos(t, r)), 230) // Q9, B3 e E5 nunca voltam ao sorteio
}

func TestHifenGeralEPorClasse(t *testing.T) {
	arquivo := caminho(t)
	r := criar(t, arquivo)
	registrar(t, r, "pedido", "cliente")
	if err := errors.Join(r.DefinirHifen(false), r.DefinirHifenDaClasse("pedido", true)); err != nil {
		t.Fatal(err)
	}
	registrar(t, r, "produto") // registrar não apaga a configuração
	for classe, mostra := range map[string]bool{"pedido": true, "cliente": false, "produto": false, "": false} {
		igual(t, abrir(t, arquivo).MostraHifen(classe), mostra)
	}
	id := certo[string](t)(r.Gerar("pedido"))
	igual(t, []any{len(id), strings.Contains(id, "-")}, []any{16, false})
	igual(t, r.Exibir(id, ""), Formatar(id))
	if err := r.SeguirHifenGeral("pedido"); err != nil {
		t.Fatal(err)
	}
	igual(t, r.Exibir(id, ""), id)
	recusa(t, r.DefinirHifenDaClasse("nao_registrada", true), ErrClasse)
	for _, v := range vetores.Exibicao {
		escrever(t, arquivo, string(v.Registro))
		igual(t, abrir(t, arquivo).Exibir(v.Entrada, v.Classe), v.Exibido)
	}
}

func TestRecusaArquivoComConflitoOuQueNaoEJSON(t *testing.T) {
	arquivo := caminho(t)
	for _, v := range vetores.Registros {
		if slices.Contains(v.Erros, "TIPO_DUPLICADO") {
			escrever(t, arquivo, string(v.Registro))
			_, err := Abrir(arquivo, vetores.Chave, calado)
			casa(t, "TIPO_DUPLICADO", recusa(t, err, nil))
		}
	}
	bom := `{"versao": "1.0.2", "tipos": []}`
	for _, ruim := range []string{"", "{", bom + "x", bom + bom, `{"versao": "1.0.2", "tipos": [],}`, `{"versao" "1.0.2", "tipos": []}`} {
		escrever(t, arquivo, ruim)
		_, err := Abrir(arquivo, vetores.Chave, calado)
		casa(t, "JSON inválido", recusa(t, err, nil))
	}
}
