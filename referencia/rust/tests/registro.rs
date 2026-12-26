// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Testes do registro de tipos e da linha de comando.

mod comum;
use comum::{casos, chave, texto, textos};
use lnln::*;
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashSet};
use std::future::Future;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use std::{fs, thread};

/// Pasta temporária, apagada no fim do teste.
struct Pasta(PathBuf);

impl Pasta {
    fn nova() -> Self {
        let pasta = std::env::temp_dir().join(format!("lnln-{}", &nova_chave().unwrap()[..16]));
        fs::create_dir(&pasta).unwrap();
        Self(pasta)
    }

    fn arquivo(&self) -> PathBuf {
        self.0.join("tipos.json")
    }

    fn criar(&self) -> Registro {
        Registro::criar(self.arquivo(), chave()).unwrap().com_avisos(|_| ())
    }

    fn abrir(&self) -> Registro {
        Registro::abrir(self.arquivo(), chave()).unwrap().com_avisos(|_| ())
    }

    fn conteudo(&self) -> String {
        fs::read_to_string(self.arquivo()).unwrap()
    }

    fn escrever(&self, texto: &str) {
        fs::write(self.arquivo(), texto).unwrap();
    }

    fn nomes(&self) -> Vec<String> {
        fs::read_dir(&self.0).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect()
    }
}

impl Drop for Pasta {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn so_tipos(r: &Registro) -> Vec<String> {
    r.tipos().into_iter().map(|(_, tipo)| tipo).collect()
}

fn distintos(lista: &[String]) -> usize {
    lista.iter().collect::<HashSet<_>>().len()
}

/// Confere que foi recusado, com esses trechos na mensagem.
fn recusa<T, E: std::fmt::Display>(resposta: Result<T, E>, trechos: &[&str]) {
    let mensagem = resposta.err().expect("deveria ser recusado").to_string();
    assert!(trechos.iter().all(|t| mensagem.contains(t)), "{mensagem}");
}

#[test]
fn conferir_cada_conflito() {
    for v in casos("registros") {
        let erros: Vec<_> = conferir_registro(&v["registro"]).iter().map(|p| p.erro).collect();
        assert_eq!(json!(erros), v["erros"]);
    }
    assert_eq!(conferir_registro(&Value::Null)[0].erro, "ESTRUTURA_INVALIDA");
}

#[test]
fn registrar_e_estavel_e_nao_repete() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    let tipos: Vec<_> = (0..230).map(|i| r.registrar(&format!("classe_{i}")).unwrap()).collect();
    let mut ordenados = tipos.clone();
    ordenados.sort();
    assert_eq!(ordenados, tipos_sorteaveis());
    recusa(r.registrar("mais_uma"), &["cheio", "escolha um reservado"]);
    let reaberto = Registro::abrir(pasta.arquivo(), &nova_chave().unwrap()).unwrap(); // outra chave não muda o que já existe
    assert_eq!(so_tipos(&reaberto), tipos);
    assert_eq!(reaberto.registrar("classe_7").unwrap(), tipos[7]);
    for classe in ["extra_1", "extra_2"] {
        assert_eq!(r.registrar_reservado(classe, "Z6").unwrap(), "Z6");
    }
}

#[test]
fn trocar_ou_perder_a_chave() {
    let pasta = Pasta::nova();
    let antes = pasta.criar();
    let ids: Vec<_> = (0..40)
        .map(|i| {
            let classe = format!("classe_{i}");
            antes.registrar(&classe).unwrap();
            (antes.gerar(&classe).unwrap(), classe)
        })
        .collect();
    let depois = Registro::abrir(pasta.arquivo(), &nova_chave().unwrap()).unwrap().com_avisos(|_| ());
    for i in 0..40 {
        depois.registrar(&format!("nova_{i}")).unwrap();
    }
    assert_eq!(distintos(&so_tipos(&depois)), 80);
    for (id, classe) in &ids {
        assert_eq!(depois.tipo(classe).unwrap(), antes.tipo(classe).unwrap());
        assert!(!depois.validar_classe(id, classe).unwrap().tipo_diferente);
    }
    let sem_chave = Registro::abrir(pasta.arquivo(), "").unwrap();
    assert_eq!(sem_chave.registrar("classe_0").unwrap(), antes.tipo("classe_0").unwrap());
    assert!(matches!(sem_chave.registrar("outra"), Err(ErroRegistro::Motor(Erro::Chave))));
    assert!(!format!("{antes:?}").contains(chave()));
}

#[test]
fn tipo_com_dono_avisa_e_sorteia_o_proximo() {
    let pasta = Pasta::nova();
    let tipos: Vec<_> = casos("derivacao_tipo").iter().filter(|v| v["classe"] == "pedido").map(|v| texto(v, "tipo")).collect();
    pasta.escrever(&json!({"versao": "1.0.2", "tipos": [{"classe": "antiga", "tipo": tipos[0]}]}).to_string());
    let avisos = Arc::new(Mutex::new(vec![]));
    let copia = avisos.clone();
    let r = pasta.abrir().com_avisos(move |t| copia.lock().unwrap().push(t.to_string()));
    assert_eq!(r.registrar("pedido").unwrap(), tipos[1]);
    assert!(avisos.lock().unwrap()[0].contains(&format!("{} já pertence a antiga", tipos[0])));
}

#[test]
fn reservado_so_por_escolha() {
    let pasta = Pasta::nova();
    let avisos = Arc::new(Mutex::new(vec![]));
    let copia = avisos.clone();
    // escolher não sorteia, então não usa a chave
    let sem_chave = Registro::criar(pasta.arquivo(), "").unwrap().com_avisos(move |t| copia.lock().unwrap().push(t.to_string()));
    assert_eq!(sem_chave.registrar_reservado("sistema", "Z9").unwrap(), "Z9");
    assert!(pasta.conteudo().contains(r#""reservado": true"#));
    for (classe, tipo) in [("sistema", "Z8"), ("outra", "A1"), ("outra", "Z5"), ("outra", "")] {
        assert!(matches!(sem_chave.registrar_reservado(classe, tipo), Err(ErroRegistro::Escolha(_))));
    }
    sem_chave.registrar_reservado("auditoria", "Z9").unwrap();
    assert!(avisos.lock().unwrap()[0].contains("Z9 também é o tipo de sistema. A tabela única"));
    assert!(matches!(sem_chave.gerar("sistema"), Err(ErroRegistro::Motor(Erro::Chave))));
    let r = pasta.abrir();
    let id = r.gerar("sistema").unwrap();
    assert_eq!(r.classes(&id), ["sistema", "auditoria"]);
    assert!(!r.validar_classe(&id, "auditoria").unwrap().tipo_diferente);
}

#[test]
fn nome_malicioso_nao_altera_o_arquivo() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    let antes = pasta.conteudo();
    for classe in [r#"a", "tipo": "Z8"#, "a\nb", "a\n", "Pedido", "", "a.", "a..b", "ção"] {
        assert!(matches!(r.registrar_reservado(classe, "Z9"), Err(ErroRegistro::Conflito(_))));
        assert!(matches!(r.registrar(classe), Err(ErroRegistro::Motor(Erro::Classe(_)))));
    }
    assert_eq!(pasta.conteudo(), antes);
    assert_eq!(pasta.nomes(), ["tipos.json"]);
}

#[test]
fn registros_simultaneos_em_processos_e_threads() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    let filhos: Vec<_> = (0..3)
        .map(|n| {
            let mut comando = Command::new(env!("CARGO_BIN_EXE_registro"));
            comando.arg("registrar").arg(pasta.arquivo()).args((0..10).map(|i| format!("p{n}_{i}"))).env(VARIAVEL_CHAVE, chave());
            comando.stdout(Stdio::null()).stderr(Stdio::null()).spawn().unwrap()
        })
        .collect();
    thread::scope(|escopo| {
        for i in 0..20 {
            let r = &r;
            escopo.spawn(move || r.registrar(&format!("t_{i}")).unwrap());
        }
    });
    for mut filho in filhos {
        assert!(filho.wait().unwrap().success());
    }
    let tipos = so_tipos(&pasta.abrir());
    assert_eq!((tipos.len(), distintos(&tipos)), (50, 50));
    assert_eq!(pasta.nomes(), ["tipos.json"]);
}

#[test]
fn trava_abandonada_e_apontada() {
    let pasta = Pasta::nova();
    let r = pasta.criar().com_espera(Duration::ZERO);
    fs::write(pasta.0.join("tipos.json.trava"), "").unwrap();
    recusa(r.registrar("pedido"), &["apague", "tipos.json.trava"]);
    assert!(pasta.abrir().tipos().is_empty());
}

#[test]
fn gerar_validar_e_emitir_por_classe() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    r.registrar("pedido").unwrap();
    r.registrar("cliente").unwrap();
    r.registrar_reservado("sistema", "Z9").unwrap();
    let id = r.gerar("pedido").unwrap();
    assert!(!r.validar(&id).unwrap().tipo_diferente);
    assert!(!r.validar_classe(&id, "pedido").unwrap().tipo_diferente);
    assert!(r.validar_classe(&id, "cliente").unwrap().tipo_diferente);
    assert_eq!(r.classes(&id), ["pedido"]);
    assert!(matches!(r.gerar("nao_registrada"), Err(ErroRegistro::NaoRegistrada(_))));

    let mut recebidos = vec![];
    let emitido = r.emitir("sistema", |codigo, unica| {
        assert!(unica);
        recebidos.push(codigo.to_string());
        Ok::<_, String>(recebidos.len() == 3)
    });
    assert_eq!(emitido.unwrap(), recebidos[2]);
    assert_eq!(distintos(&recebidos), 3);
    recusa(r.emitir("pedido", |_, _| Ok::<_, String>(false)), &["já existiam"]);
    let mut vezes = 0;
    let falha = r.emitir("pedido", |_, _| {
        vezes += 1;
        Err::<bool, _>("banco fora do ar")
    });
    assert!(matches!(falha, Err(ErroEmissao::Banco("banco fora do ar"))));
    assert_eq!(vezes, 1); // outro erro do banco não é colisão
}

/// Os servidores web em Rust exigem que a espera possa trocar de thread (`Send`).
fn esperar<T>(futuro: impl Future<Output = T> + Send) -> T {
    let mut futuro = std::pin::pin!(futuro);
    let mut contexto = std::task::Context::from_waker(std::task::Waker::noop());
    loop {
        if let std::task::Poll::Ready(valor) = futuro.as_mut().poll(&mut contexto) {
            return valor;
        }
    }
}

#[test]
fn emitir_em_banco_assincrono() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    r.registrar("pedido").unwrap();
    let recebidos = Mutex::new(vec![]);
    let emitido = esperar(r.emitir_async("pedido", |codigo, unica| {
        let recebidos = &recebidos;
        async move {
            assert!(!unica);
            let mut lista = recebidos.lock().unwrap();
            lista.push(codigo);
            Ok::<_, String>(lista.len() == 3)
        }
    }));
    assert_eq!(emitido.unwrap(), recebidos.lock().unwrap()[2]);
    recusa(esperar(r.emitir_async("pedido", |_, _| async { Err::<bool, _>("banco") })), &["banco"]);
    recusa(esperar(r.emitir_async("pedido", |_, _| async { Ok::<_, String>(false) })), &["já existiam"]);
}

#[test]
fn registro_ausente_nao_cria_outro_sozinho() {
    let pasta = Pasta::nova();
    recusa(Registro::abrir(pasta.arquivo(), chave()), &["git", "refazer", "novo"]);
    let r = pasta.criar();
    r.registrar("pedido").unwrap();
    fs::remove_file(pasta.arquivo()).unwrap(); // sumiu com o sistema aberto
    assert!(matches!(r.registrar("cliente"), Err(ErroRegistro::Ausente(_))));
    assert!(pasta.nomes().is_empty());
    pasta.criar();
    assert!(matches!(Registro::criar(pasta.arquivo(), chave()), Err(ErroRegistro::JaExiste(_))));
    assert!(matches!(Registro::criar(pasta.0.join("nao/tipos.json"), chave()), Err(ErroRegistro::Arquivo(_))));
}

#[test]
fn refazer_pelos_codigos_gravados() {
    let pasta = Pasta::nova();
    let original = pasta.criar();
    for i in 0..20 {
        original.registrar(&format!("classe_{i}")).unwrap();
    }
    for classe in ["sistema", "auditoria"] {
        original.registrar_reservado(classe, "Z9").unwrap();
    }
    let mut gravados = vec![];
    for (classe, _) in original.tipos() {
        gravados.push((classe.clone(), original.gerar(&classe).unwrap()));
        gravados.push((classe.clone(), formatar(&original.gerar(&classe).unwrap())));
    }
    let antes = pasta.conteudo();
    fs::remove_file(pasta.arquivo()).unwrap();
    refazer(pasta.arquivo(), &gravados, &BTreeMap::new(), false).unwrap();
    assert_eq!(pasta.conteudo(), antes);
    assert!(matches!(refazer(pasta.arquivo(), &gravados, &BTreeMap::new(), false), Err(ErroRegistro::JaExiste(_))));
}

#[test]
fn refazer_so_grava_depois_das_decisoes() {
    let pasta = Pasta::nova();
    let gravados = [("pedido", "Q9"), ("pedido", "B3"), ("cliente", "B3"), ("produto", "E5")];
    let atuais = |pares: &[(&str, &str)]| pares.iter().map(|(c, t)| (c.to_string(), t.to_string())).collect::<BTreeMap<_, _>>();
    recusa(
        refazer(pasta.arquivo(), &gravados, &atuais(&[]), false),
        &["pedido tem os tipos Q9, B3", "B3 está em pedido, cliente: confirme"],
    );
    for errados in [atuais(&[("pedido", "A1")]), atuais(&[("nao_existe", "Q9"), ("pedido", "Q9")])] {
        recusa(refazer(pasta.arquivo(), &gravados, &errados, true), &["não é um tipo de"]);
    }
    for ruim in ["Q9N5-S3F4-V6F3-Z3K6", "K12WF22MT5RQ7L", ""] {
        recusa(refazer(pasta.arquivo(), &[("pedido", ruim)], &atuais(&[]), false), &["Código inválido em pedido"]);
    }
    recusa(refazer(pasta.arquivo(), &[("pedido", "99")], &atuais(&[]), false), &["TIPO_INVALIDO"]);
    assert!(pasta.nomes().is_empty());
    refazer(pasta.arquivo(), &gravados, &atuais(&[("pedido", "Q9")]), true).unwrap();
    let r = pasta.abrir();
    assert_eq!(r.tipos(), [("pedido", "Q9"), ("cliente", "B3"), ("produto", "E5")].map(|(c, t)| (c.to_string(), t.to_string())));
    assert_eq!(r.anteriores("pedido").unwrap(), ["B3"]);
    assert_eq!(["pedido", "cliente", "produto"].map(|c| r.usa_tabela_unica(c).unwrap()), [true, true, false]);
    assert!(!r.validar_classe(&montar("B3A1A1A1A1A1A1").unwrap(), "pedido").unwrap().tipo_diferente); // tipo antigo segue reconhecido
    for i in 0..227 {
        r.registrar(&format!("classe_{i}")).unwrap();
    }
    assert_eq!(distintos(&so_tipos(&r)), 230); // Q9, B3 e E5 nunca voltam ao sorteio
}

#[test]
fn hifen_geral_e_por_classe() {
    let pasta = Pasta::nova();
    let r = pasta.criar();
    r.registrar("pedido").unwrap();
    r.registrar("cliente").unwrap();
    r.definir_hifen(false).unwrap();
    r.definir_hifen_da_classe("pedido", Some(true)).unwrap();
    r.registrar("produto").unwrap(); // registrar não apaga a configuração
    let mostra = |classe| pasta.abrir().mostra_hifen(classe);
    assert_eq!([Some("pedido"), Some("cliente"), Some("produto"), None].map(mostra), [true, false, false, false]);
    let id = r.gerar("pedido").unwrap();
    assert_eq!(id, normalizar(&id));
    assert_eq!(r.exibir(&id, None), formatar(&id));
    r.definir_hifen_da_classe("pedido", None).unwrap();
    assert_eq!(r.exibir(&id, None), id);
    assert!(matches!(r.definir_hifen_da_classe("nao_registrada", Some(true)), Err(ErroRegistro::NaoRegistrada(_))));
    for v in casos("exibicao") {
        pasta.escrever(&v["registro"].to_string());
        assert_eq!(pasta.abrir().exibir(texto(v, "entrada"), v["classe"].as_str()), texto(v, "exibido"));
    }
}

#[test]
fn recusa_arquivo_com_conflito_ou_que_nao_e_json() {
    let pasta = Pasta::nova();
    let conflito = casos("registros").iter().find(|v| textos(v, "erros").contains(&"TIPO_DUPLICADO")).unwrap();
    pasta.escrever(&conflito["registro"].to_string());
    recusa(Registro::abrir(pasta.arquivo(), chave()), &["TIPO_DUPLICADO"]);
    for ruim in ["", "{", r#"{"versao": "1.0.2", "tipos": []}x"#] {
        pasta.escrever(ruim);
        assert!(matches!(Registro::abrir(pasta.arquivo(), chave()), Err(ErroRegistro::Json(_))));
    }
}

#[test]
fn linha_de_comando() {
    let pasta = Pasta::nova();
    // Roda o comando, compara o código de saída e procura o texto. Os caminhos são relativos à pasta temporária.
    let comando = |codigo: i32, trecho: &str, linha: &str| {
        let saida = Command::new(env!("CARGO_BIN_EXE_registro"))
            .args(linha.split_whitespace())
            .current_dir(&pasta.0)
            .env_remove(VARIAVEL_CHAVE)
            .output()
            .unwrap();
        let tudo = [saida.stdout, saida.stderr].map(|s| String::from_utf8(s).unwrap()).concat();
        assert_eq!(saida.status.code(), Some(codigo), "{linha}: {tudo}");
        assert!(tudo.contains(trecho), "{linha}: {tudo}");
        tudo
    };
    let escrever = |nome: &str, texto: &str| fs::write(Path::new(&pasta.0).join(nome), texto).unwrap();
    escrever(".env", &format!("OUTRA=1\r\nLNLN_CHAVE=\"{}\"\r\n", chave()));
    comando(1, "Registro não encontrado", "registrar tipos.json pedido --env .env");
    comando(0, "Registro novo", "novo tipos.json");
    comando(1, "já existe", "novo tipos.json");
    comando(1, "Defina LNLN_CHAVE", "registrar tipos.json pedido");
    comando(0, "pedido com hífen\n", "registrar tipos.json pedido cliente --env .env");
    comando(0, "2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma", "conferir tipos.json");
    comando(1, "uma classe por vez", "registrar tipos.json um dois --reservado Z7");
    comando(0, "Z7 sistema (reservado; tabela única)", "registrar tipos.json sistema --reservado=Z7");
    comando(0, "cliente sem hífen", "hifen tipos.json nao");
    comando(0, "pedido com hífen\n", "hifen tipos.json sim pedido");
    comando(0, "cliente sem hífen", "listar tipos.json");
    comando(1, "não registrada", "hifen tipos.json sim nao_existe");
    comando(1, "com ou sem", "hifen tipos.json geral");
    let nova = comando(0, "LNLN_CHAVE=", "chave");
    assert!(gerar("Q9", nova.trim().trim_start_matches("LNLN_CHAVE=")).is_ok());
    for errado in ["", "nada", "novo", "hifen tipos.json talvez", "listar tipos.json --env .env", "registrar tipos.json x --env"] {
        comando(2, "Erro", errado);
    }
    pasta.escrever(&pasta.conteudo().replace("cliente", "pedido"));
    comando(1, "CLASSE_DUPLICADA", "conferir tipos.json");
    fs::remove_file(pasta.arquivo()).unwrap();
    escrever("codigos.csv", "pedido,Q9\r\npedido, B3\n\"cliente\",B3\n");
    comando(1, "Falta decidir", "refazer tipos.json codigos.csv");
    comando(2, "classe=tipo", "refazer tipos.json codigos.csv --atual pedido");
    comando(0, "Q9 pedido (tabela única; antes: B3)", "refazer tipos.json codigos.csv --atual pedido=Q9 --compartilhar");
    fs::remove_file(pasta.arquivo()).unwrap();
    for ruim in ["", "pedido\n", "classe,codigo\n", "pedido,Q9,B3\n"] {
        escrever("codigos.csv", ruim);
        comando(1, "Erro", "refazer tipos.json codigos.csv");
    }
    assert!(!pasta.arquivo().exists());
}
