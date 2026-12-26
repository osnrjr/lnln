// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Administra o registro de tipos do LNLN (a opção --env lê a chave de um arquivo .env).
//!
//! ```text
//! registro chave                                      cria uma chave para o .env
//! registro novo tipos.json                            começa o registro de um projeto novo
//! registro registrar tipos.json pedido cliente --env .env
//! registro registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
//! registro hifen tipos.json nao                       exibição geral: sim ou nao
//! registro hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
//! registro refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
//! registro conferir tipos.json                        sai com erro se houver conflito
//! registro listar tipos.json
//! ```
//!
//! Saída: 0 certo, 1 recusado, 2 comando escrito errado.

use lnln::{ErroRegistro, Registro, TIPOS_RESERVADOS, VARIAVEL_CHAVE};
use std::collections::BTreeMap;
use std::io::{Read, Write};
use std::process::ExitCode;

enum Falha {
    /// Comando escrito errado.
    Uso(String),
    Recusado(String),
}

impl<E: std::error::Error> From<E> for Falha {
    fn from(erro: E) -> Self {
        Self::Recusado(erro.to_string())
    }
}

fn uso<T>(motivo: impl Into<String>) -> Result<T, Falha> {
    Err(Falha::Uso(motivo.into()))
}

fn recusado<T>(motivo: impl Into<String>) -> Result<T, Falha> {
    Err(Falha::Recusado(motivo.into()))
}

fn main() -> ExitCode {
    let args: Result<Vec<_>, _> = std::env::args_os().skip(1).map(|a| a.into_string()).collect();
    let resposta = match args {
        Ok(args) => executar(&args),
        Err(_) => uso("os argumentos precisam ser texto UTF-8"),
    };
    let (motivo, codigo) = match resposta {
        Ok(linhas) => {
            let _ = writeln!(std::io::stdout(), "{}", linhas.join("\n")); // quem lê pode ter fechado a saída
            return ExitCode::SUCCESS;
        }
        Err(Falha::Recusado(motivo)) => (motivo, 1),
        Err(Falha::Uso(motivo)) => (format!("{motivo}. Os comandos estão no começo de src/bin/registro.rs"), 2),
    };
    eprintln!("Erro: {motivo}");
    ExitCode::from(codigo)
}

/// Opção → valores informados.
type Opcoes = BTreeMap<String, Vec<String>>;

fn executar(argv: &[String]) -> Result<Vec<String>, Falha> {
    let nome = argv.first().map_or("", String::as_str);
    // opções (true = pede valor) e quantidade de argumentos
    let (aceitas, minimo, maximo): (&[(&str, bool)], _, _) = match nome {
        "chave" => (&[], 0, 0),
        "novo" | "conferir" | "listar" => (&[], 1, 1),
        "registrar" => (&[("env", true), ("reservado", true)], 2, usize::MAX),
        "refazer" => (&[("atual", true), ("compartilhar", false)], 2, 2),
        "hifen" => (&[], 2, usize::MAX),
        _ => return uso("use registro chave|novo|registrar|refazer|hifen|conferir|listar"),
    };
    let (args, opcoes) = separar(&argv[1..], aceitas)?;
    if args.len() < minimo || args.len() > maximo {
        return uso(format!("{nome}: quantidade de argumentos incorreta"));
    }
    if nome == "chave" {
        return Ok(vec![format!("{VARIAVEL_CHAVE}={}", lnln::nova_chave()?)]);
    }
    let arquivo = &args[0];
    if nome == "novo" {
        Registro::criar(arquivo, "")?;
        return Ok(vec![format!("Registro novo: {arquivo}. Versione este arquivo junto com o código.")]);
    }
    if nome == "refazer" {
        refazer(arquivo, &args[1], &opcoes)?;
    }
    let chave = match opcoes.get("env").and_then(|v| v.last()) {
        Some(env) => chave_do_env(&ler(env)?),
        None => lnln::chave_do_ambiente(),
    };
    let r = Registro::abrir(arquivo, &chave)?;
    match nome {
        "registrar" => registrar(&r, &args[1..], opcoes.get("reservado").and_then(|v| v.last()))?,
        "hifen" => definir_hifen(&r, &args[1], &args[2..])?,
        "conferir" => return Ok(vec![resumir(&r)?]),
        _ => {}
    }
    Ok(r.tipos().iter().map(|(classe, tipo)| descrever(&r, classe, tipo)).collect::<Result<_, _>>()?)
}

fn separar(argv: &[String], aceitas: &[(&str, bool)]) -> Result<(Vec<String>, Opcoes), Falha> {
    let (mut args, mut opcoes) = (vec![], Opcoes::new());
    let mut resto = argv.iter();
    while let Some(texto) = resto.next() {
        let Some(opcao) = texto.strip_prefix("--") else {
            args.push(texto.clone());
            continue;
        };
        let (nome, valor) = opcao.split_once('=').map_or((opcao, None), |(n, v)| (n, Some(v.to_string())));
        let valor = match (aceitas.iter().find(|(n, _)| *n == nome), valor) {
            (Some((_, true)), Some(valor)) => valor,
            (Some((_, true)), None) => match resto.next() {
                Some(valor) => valor.clone(),
                None => return uso(format!("--{nome} pede um valor")),
            },
            (Some((_, false)), None) => String::new(),
            _ => return uso(format!("opção desconhecida: {texto}")),
        };
        opcoes.entry(nome.into()).or_default().push(valor);
    }
    Ok((args, opcoes))
}

fn registrar(r: &Registro, classes: &[String], reservado: Option<&String>) -> Result<(), Falha> {
    if reservado.is_some() && classes.len() > 1 {
        return recusado("com --reservado, informe uma classe por vez");
    }
    for classe in classes {
        match reservado {
            Some(tipo) => r.registrar_reservado(classe, tipo)?,
            None => r.registrar(classe)?,
        };
    }
    Ok(())
}

fn definir_hifen(r: &Registro, escolha: &str, classes: &[String]) -> Result<(), Falha> {
    let hifen = match escolha {
        "sim" => Some(true),
        "nao" => Some(false),
        "geral" => None,
        _ => return uso("hifen: use sim, nao ou geral"),
    };
    match (classes, hifen) {
        ([], Some(hifen)) => r.definir_hifen(hifen)?,
        ([], None) => return recusado("o padrão geral precisa ser com ou sem hífen"),
        _ => classes.iter().try_for_each(|classe| r.definir_hifen_da_classe(classe, hifen))?,
    }
    Ok(())
}

fn ler(caminho: &str) -> std::io::Result<String> {
    if caminho != "-" {
        return std::fs::read_to_string(caminho);
    }
    let mut texto = String::new();
    std::io::stdin().read_to_string(&mut texto)?;
    Ok(texto)
}

/// A chave do arquivo ou, se não estiver nele, um texto vazio, que será recusado se for preciso sortear.
fn chave_do_env(texto: &str) -> String {
    let valor = texto.lines().find_map(|linha| {
        let (nome, valor) = linha.split_once('=')?;
        (nome.strip_prefix("export ").unwrap_or(nome).trim() == VARIAVEL_CHAVE).then_some(valor)
    });
    valor.unwrap_or_default().trim().trim_matches(['"', '\'']).into()
}

fn refazer(arquivo: &str, origem: &str, opcoes: &Opcoes) -> Result<(), Falha> {
    let texto = ler(origem)?;
    let limpar = |campo: &str| campo.trim().trim_matches('"').trim().to_string();
    let mut codigos = vec![];
    for (i, linha) in texto.lines().enumerate().filter(|(_, l)| !l.trim().is_empty()) {
        match linha.split(',').collect::<Vec<_>>()[..] {
            [classe, codigo] => codigos.push((limpar(classe), limpar(codigo))),
            _ => return recusado(format!("{origem}, linha {}: esperado \"classe,código\"", i + 1)),
        }
    }
    if codigos.is_empty() {
        return recusado(format!("{origem} está vazio: não há códigos para refazer o registro"));
    }
    let mut atuais = BTreeMap::new();
    for texto in opcoes.get("atual").into_iter().flatten() {
        match texto.split_once('=') {
            Some((classe, tipo)) => atuais.insert(classe.to_string(), tipo.to_string()),
            None => return uso("--atual: use classe=tipo, por exemplo pedido=Q9"),
        };
    }
    Ok(lnln::refazer(arquivo, &codigos, &atuais, opcoes.contains_key("compartilhar"))?)
}

fn resumir(r: &Registro) -> Result<String, ErroRegistro> {
    let (mut tipos, mut unica) = (std::collections::BTreeSet::new(), vec![]);
    for (classe, tipo) in r.tipos() {
        tipos.extend(r.anteriores(&classe)?);
        tipos.insert(tipo);
        if r.usa_tabela_unica(&classe)? {
            unica.push(classe);
        }
    }
    let em_uso = tipos.iter().filter(|t| !TIPOS_RESERVADOS.contains(&t.as_str())).count();
    let unica = if unica.is_empty() { "nenhuma".into() } else { unica.join(", ") };
    Ok(format!("Registro íntegro: {em_uso} de {} tipos sorteáveis em uso; classes que usam a tabela única: {unica}.", lnln::SORTEAVEIS))
}

fn descrever(r: &Registro, classe: &str, tipo: &str) -> Result<String, ErroRegistro> {
    let antes = r.anteriores(classe)?;
    let mut notas = vec![];
    if TIPOS_RESERVADOS.contains(&tipo) {
        notas.push("reservado".to_string());
    }
    if r.usa_tabela_unica(classe)? {
        notas.push("tabela única".into());
    }
    if !antes.is_empty() {
        notas.push(format!("antes: {}", antes.join(", ")));
    }
    let notas = if notas.is_empty() { String::new() } else { format!(" ({})", notas.join("; ")) };
    Ok(format!("{tipo} {classe}{notas} {} hífen", if r.mostra_hifen(Some(classe)) { "com" } else { "sem" }))
}
