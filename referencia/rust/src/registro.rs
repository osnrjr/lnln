// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

use crate::{Erro, TIPOS_RESERVADOS, VERSAO, Validado, eh_classe, eh_tipo, extrair_tipo, formatar, normalizar, sortear_tipo, validar, validar_tipo};
use serde_json::{Map, Value};
use std::collections::BTreeMap;
use std::fs;
use std::future::Future;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, PoisonError, RwLock};
use std::time::{Duration, Instant};
use std::{fmt, thread};

/// Uma classe no arquivo. Os campos ficam na ordem em que estavam (recurso `preserve_order` do serde_json).
type Item = Map<String, Value>;

const ESPERA_TRAVA: Duration = Duration::from_secs(10);

/// Problema apontado por [`conferir_registro`]: o nome do erro na especificação e a explicação.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Problema {
    pub erro: &'static str,
    pub detalhe: String,
}

#[derive(Debug)]
#[non_exhaustive]
pub enum ErroRegistro {
    /// O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.
    Ausente(PathBuf),
    JaExiste(PathBuf),
    /// Outro processo está registrando, ou a trava foi abandonada.
    Trava(PathBuf),
    Conflito(Vec<Problema>),
    NaoRegistrada(String),
    /// O tipo escolhido não é reservado, ou a classe já tem outro.
    Escolha(String),
    /// [`refazer`] depende de decisões do programador.
    FaltaDecidir(Vec<String>),
    CodigoInvalido { classe: String, codigo: String },
    /// 5 códigos seguidos já existiam.
    Colisoes(String),
    Motor(Erro),
    Json(serde_json::Error),
    Arquivo(io::Error),
}

impl fmt::Display for ErroRegistro {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ausente(caminho) => write!(
                f,
                "Registro não encontrado: {}. Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos códigos já \
                 gravados (refazer). Se o projeto está começando agora, crie um (novo)",
                caminho.display()
            ),
            Self::JaExiste(caminho) => write!(f, "O registro já existe: {}. Nada foi alterado", caminho.display()),
            Self::Trava(trava) => write!(f, "Outro processo está registrando tipos. Se não houver nenhum, apague {}", trava.display()),
            Self::Conflito(problemas) => {
                let textos: Vec<_> = problemas.iter().map(|p| format!("{}: {}", p.erro, p.detalhe)).collect();
                f.write_str(&textos.join("; "))
            }
            Self::NaoRegistrada(classe) => write!(f, "Classe não registrada: {classe:?}"),
            Self::Escolha(motivo) => f.write_str(motivo),
            Self::FaltaDecidir(duvidas) => write!(f, "Falta decidir. {}", duvidas.join("; ")),
            Self::CodigoInvalido { classe, codigo } => write!(f, "Código inválido em {classe}: {codigo:?}"),
            Self::Colisoes(classe) => write!(f, "5 códigos seguidos de {classe} já existiam. Verifique o gerador e o banco"),
            Self::Motor(erro) => erro.fmt(f),
            Self::Json(erro) => write!(f, "JSON inválido: {erro}"),
            Self::Arquivo(erro) => erro.fmt(f),
        }
    }
}

impl std::error::Error for ErroRegistro {}

impl From<Erro> for ErroRegistro {
    fn from(erro: Erro) -> Self {
        Self::Motor(erro)
    }
}

impl From<serde_json::Error> for ErroRegistro {
    fn from(erro: serde_json::Error) -> Self {
        Self::Json(erro)
    }
}

impl From<io::Error> for ErroRegistro {
    fn from(erro: io::Error) -> Self {
        Self::Arquivo(erro)
    }
}

/// Erro de [`Registro::emitir`]: do registro ou o que a função de gravar devolveu.
#[derive(Debug)]
pub enum ErroEmissao<E> {
    Registro(ErroRegistro),
    Banco(E),
}

impl<E: fmt::Display> fmt::Display for ErroEmissao<E> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Registro(erro) => erro.fmt(f),
            Self::Banco(erro) => erro.fmt(f),
        }
    }
}

impl<E: fmt::Debug + fmt::Display> std::error::Error for ErroEmissao<E> {}

impl<E> From<ErroRegistro> for ErroEmissao<E> {
    fn from(erro: ErroRegistro) -> Self {
        Self::Registro(erro)
    }
}

// ------------------------------------------------------------ conferência

fn texto<'a>(item: &'a Item, campo: &str) -> &'a str {
    item.get(campo).and_then(Value::as_str).unwrap_or_default()
}

fn anteriores(item: &Item) -> impl Iterator<Item = &str> {
    item.get("anteriores").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str)
}

/// O tipo atual e, depois dele, os anteriores.
fn tipos_do_item(item: &Item) -> Vec<&str> {
    std::iter::once(texto(item, "tipo")).chain(anteriores(item)).collect()
}

fn item_bem_formado(valor: &Value) -> Option<&Item> {
    let item = valor.as_object()?;
    let certos = item.iter().all(|(campo, v)| match campo.as_str() {
        "classe" | "tipo" => v.is_string(),
        "hifen" => v.is_boolean(),
        "reservado" | "compartilhado" => *v == Value::Bool(true),
        "anteriores" => v.as_array().is_some_and(|lista| !lista.is_empty() && lista.iter().all(Value::is_string)),
        _ => false,
    });
    let tipos = tipos_do_item(item);
    let repetido = tipos.iter().enumerate().any(|(i, t)| tipos[..i].contains(t)); // nem entre si, nem com o atual
    (certos && item.contains_key("classe") && item.contains_key("tipo") && !repetido).then_some(item)
}

/// Os itens e o hífen geral, se a estrutura externa estiver certa.
fn abrir_estrutura(valor: &Value) -> Option<(&Vec<Value>, bool)> {
    let registro = valor.as_object()?;
    let conhecidos = registro.keys().all(|c| ["versao", "hifen", "tipos"].contains(&c.as_str()));
    let hifen = registro.get("hifen").map_or(Some(true), Value::as_bool)?;
    let tipos = registro.get("tipos")?.as_array()?;
    (conhecidos && registro.get("versao")?.as_str()? == VERSAO).then_some((tipos, hifen))
}

/// Todos os problemas do conteúdo de um registro, na ordem em que aparecem. Vazio quer dizer íntegro.
pub fn conferir_registro(valor: &Value) -> Vec<Problema> {
    match abrir_estrutura(valor) {
        Some((itens, _)) => conferir_itens(itens),
        None => vec![Problema {
            erro: "ESTRUTURA_INVALIDA",
            detalhe: format!(r#"esperado {{"versao": "{VERSAO}", "tipos": [...]}} e, se quiser, "hifen": true ou false"#),
        }],
    }
}

fn conferir_itens(itens: &[Value]) -> Vec<Problema> {
    let mut problemas = vec![];
    let mut apontar = |erro, detalhe| problemas.push(Problema { erro, detalhe });
    let mut por_classe = BTreeMap::new();
    let mut donos: BTreeMap<&str, (&str, bool)> = BTreeMap::new();
    for (i, valor) in itens.iter().enumerate() {
        let Some(item) = item_bem_formado(valor) else {
            apontar("ESTRUTURA_INVALIDA", format!("item {}", i + 1));
            continue;
        };
        let (classe, tipo, compartilha) = (texto(item, "classe"), texto(item, "tipo"), item.contains_key("compartilhado"));
        if !eh_classe(classe) {
            apontar("CLASSE_INVALIDA", format!("{classe:?}"));
        }
        let primeiro = *por_classe.entry(classe).or_insert((i, tipo));
        if primeiro.0 != i {
            apontar("CLASSE_DUPLICADA", format!("{classe:?} aparece com {:?} e {tipo:?}", primeiro.1));
        }
        match (TIPOS_RESERVADOS.contains(&tipo), item.contains_key("reservado")) {
            (true, false) => apontar("TIPO_RESERVADO", format!(r#"{classe:?} usa {tipo} sem a marca "reservado": true"#)),
            (false, true) if eh_tipo(tipo) => {
                apontar("TIPO_RESERVADO", format!("{classe:?} usa {tipo} marcado como reservado, mas ele é um tipo comum"));
            }
            _ => {}
        }
        for t in tipos_do_item(item) {
            if !eh_tipo(t) {
                apontar("TIPO_INVALIDO", format!("{classe:?} usa {t:?}"));
            }
            let (dono, dono_compartilha) = *donos.entry(t).or_insert((classe, compartilha));
            if dono != classe && !TIPOS_RESERVADOS.contains(&t) && !(compartilha && dono_compartilha) {
                apontar("TIPO_DUPLICADO", format!("{t:?} pertence a {dono:?} e a {classe:?}"));
            }
        }
    }
    problemas
}

// ------------------------------------------------------------ arquivo

/// O conteúdo do arquivo. Nunca é alterado: cada mudança cria outro.
#[derive(Clone)]
struct Estado {
    hifen: bool,
    itens: Vec<Item>,
}

impl Estado {
    fn item(&self, classe: &str) -> Result<&Item, ErroRegistro> {
        self.itens.iter().find(|i| texto(i, "classe") == classe).ok_or_else(|| ErroRegistro::NaoRegistrada(classe.into()))
    }

    fn classes(&self, tipo: &str) -> Vec<String> {
        self.itens.iter().filter(|i| tipos_do_item(i).contains(&tipo)).map(|i| texto(i, "classe").into()).collect()
    }
}

fn com_sufixo(caminho: &Path, sufixo: &str) -> PathBuf {
    let mut nome = caminho.as_os_str().to_owned();
    nome.push(sufixo);
    nome.into()
}

/// Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira. A trava é retirada quando este
/// valor sai de uso, mesmo em caso de erro.
struct Trava(PathBuf);

impl Trava {
    fn obter(caminho: &Path, espera: Duration) -> Result<Self, ErroRegistro> {
        let trava = com_sufixo(caminho, ".trava");
        let inicio = Instant::now();
        loop {
            match fs::OpenOptions::new().write(true).create_new(true).open(&trava) {
                Ok(_) => return Ok(Self(trava)),
                Err(e) if e.kind() != io::ErrorKind::AlreadyExists => return Err(e.into()),
                Err(_) if inicio.elapsed() >= espera => return Err(ErroRegistro::Trava(trava)),
                Err(_) => thread::sleep(Duration::from_millis(50)),
            }
        }
    }
}

impl Drop for Trava {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0); // se falhar, o próximo registro aponta a trava
    }
}

fn ler(caminho: &Path) -> Result<Estado, ErroRegistro> {
    let conteudo = fs::read_to_string(caminho).map_err(|e| match e.kind() {
        io::ErrorKind::NotFound => ErroRegistro::Ausente(caminho.into()),
        _ => e.into(),
    })?;
    let valor: Value = serde_json::from_str(&conteudo)?;
    let problemas = conferir_registro(&valor);
    match abrir_estrutura(&valor) {
        Some((itens, hifen)) if problemas.is_empty() => Ok(Estado { hifen, itens: itens.iter().filter_map(Value::as_object).cloned().collect() }),
        _ => Err(ErroRegistro::Conflito(problemas)),
    }
}

/// Numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.
fn em_linha(valor: &Value) -> String {
    match valor {
        Value::Object(campos) => {
            let partes: Vec<_> = campos.iter().map(|(campo, v)| format!("{}: {}", Value::from(campo.as_str()), em_linha(v))).collect();
            format!("{{{}}}", partes.join(", "))
        }
        Value::Array(lista) => format!("[{}]", lista.iter().map(em_linha).collect::<Vec<_>>().join(", ")),
        simples => simples.to_string(),
    }
}

fn gravar(caminho: &Path, estado: &Estado) -> Result<(), ErroRegistro> {
    let itens: Vec<_> = estado.itens.iter().cloned().map(Value::Object).collect();
    let problemas = conferir_itens(&itens);
    if !problemas.is_empty() {
        return Err(ErroRegistro::Conflito(problemas)); // nada com conflito chega ao arquivo
    }
    let linhas: Vec<_> = itens.iter().map(|i| format!("    {}", em_linha(i))).collect();
    let lista = if linhas.is_empty() { "[]".into() } else { format!("[\n{}\n  ]", linhas.join(",\n")) };
    let novo = com_sufixo(caminho, ".novo");
    fs::write(&novo, format!("{{\n  \"versao\": \"{VERSAO}\",\n  \"hifen\": {},\n  \"tipos\": {lista}\n}}\n", estado.hifen))?;
    Ok(fs::rename(novo, caminho)?)
}

fn estrear(caminho: &Path, itens: Vec<Item>) -> Result<(), ErroRegistro> {
    let _trava = Trava::obter(caminho, ESPERA_TRAVA)?;
    match fs::symlink_metadata(caminho) {
        Ok(_) => Err(ErroRegistro::JaExiste(caminho.into())),
        Err(e) if e.kind() == io::ErrorKind::NotFound => gravar(caminho, &Estado { hifen: true, itens }),
        Err(e) => Err(e.into()),
    }
}

fn incluir<T: PartialEq>(lista: &mut Vec<T>, valor: T) {
    if !lista.contains(&valor) {
        lista.push(valor);
    }
}

/// Recria um registro perdido a partir dos códigos já gravados: pares (classe, código). Basta um código, ou só os 2 primeiros
/// caracteres, de cada tipo que aparece em cada tabela. Não usa a chave; depois, chame [`Registro::abrir`].
///
/// Duas situações dependem do programador; sem a decisão, [`ErroRegistro::FaltaDecidir`] e nada é gravado:
/// - classe com mais de um tipo: `atuais` (classe → tipo) diz qual segue em uso; os outros continuam ocupados por ela;
/// - tipo sorteável em mais de uma classe: com `compartilhar`, elas passam a usar a tabela única.
pub fn refazer(
    caminho: impl AsRef<Path>,
    codigos: &[(impl AsRef<str>, impl AsRef<str>)],
    atuais: &BTreeMap<String, String>,
    compartilhar: bool,
) -> Result<(), ErroRegistro> {
    let mut classes: Vec<(&str, Vec<String>)> = vec![]; // na ordem em que aparecem
    let mut tipos: Vec<(String, Vec<&str>)> = vec![];
    for (classe, codigo) in codigos {
        let (classe, codigo) = (classe.as_ref(), codigo.as_ref());
        let limpo = normalizar(codigo);
        if limpo.len() != 2 && validar(&limpo).is_err() {
            return Err(ErroRegistro::CodigoInvalido { classe: classe.into(), codigo: codigo.into() });
        }
        let tipo = limpo[..2].to_string();
        match classes.iter_mut().find(|(c, _)| *c == classe) {
            Some((_, ts)) => incluir(ts, tipo.clone()),
            None => classes.push((classe, vec![tipo.clone()])),
        }
        match tipos.iter_mut().find(|(t, _)| *t == tipo) {
            Some((_, donas)) => incluir(donas, classe),
            None => tipos.push((tipo, vec![classe])),
        }
    }
    tipos.retain(|(t, donas)| donas.len() > 1 && !TIPOS_RESERVADOS.contains(&t.as_str())); // só os divididos
    let mut duvidas = vec![];
    for (classe, ts) in &classes {
        if ts.len() > 1 && !atuais.contains_key(*classe) {
            duvidas.push(format!("{classe} tem os tipos {}: escolha o atual", ts.join(", ")));
        }
    }
    for (classe, tipo) in atuais {
        if !classes.iter().any(|(c, ts)| c == classe && ts.contains(tipo)) {
            duvidas.push(format!("{tipo} não é um tipo de {classe}"));
        }
    }
    if !compartilhar {
        duvidas.extend(tipos.iter().map(|(t, donas)| format!("{t} está em {}: confirme o compartilhamento", donas.join(", "))));
    }
    if !duvidas.is_empty() {
        return Err(ErroRegistro::FaltaDecidir(duvidas));
    }
    let itens = classes.iter().map(|(classe, ts)| {
        let atual = atuais.get(*classe).unwrap_or(&ts[0]);
        let mut item = item_novo(classe, atual, TIPOS_RESERVADOS.contains(&atual.as_str()));
        if tipos.iter().any(|(_, donas)| donas.contains(classe)) {
            item.insert("compartilhado".into(), true.into());
        }
        if ts.len() > 1 {
            item.insert("anteriores".into(), ts.iter().filter(|t| *t != atual).cloned().collect());
        }
        item
    });
    estrear(caminho.as_ref(), itens.collect())
}

fn item_novo(classe: &str, tipo: &str, reservado: bool) -> Item {
    let mut item = Item::new();
    item.insert("classe".into(), classe.into());
    item.insert("tipo".into(), tipo.into());
    if reservado {
        item.insert("reservado".into(), true.into());
    }
    item
}

/// Registro de tipos: decide e guarda, num arquivo JSON, qual tipo (par LN) identifica cada classe/objeto.
///
/// O tipo é sorteado a partir da chave do projeto e do nome da classe. Depois de atribuído, vale o que está no arquivo: trocar
/// ou perder a chave não muda nenhum tipo existente.
///
/// Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias threads, num `Arc`. A linha de comando está em
/// src/bin/registro.rs. Especificação: ../../LNLN.md, seção 5.
pub struct Registro {
    caminho: PathBuf,
    chave: String,
    avisar: Box<dyn Fn(&str) + Send + Sync>,
    espera: Duration,
    estado: RwLock<Arc<Estado>>,
}

/// Não mostra a chave.
impl fmt::Debug for Registro {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Registro").field("caminho", &self.caminho).finish_non_exhaustive()
    }
}

impl Registro {
    /// Abre um registro existente. A chave só é usada para sortear tipos e gerar códigos.
    pub fn abrir(caminho: impl Into<PathBuf>, chave: &str) -> Result<Self, ErroRegistro> {
        let caminho = caminho.into();
        let estado = RwLock::new(Arc::new(ler(&caminho)?));
        Ok(Self { caminho, chave: chave.into(), avisar: Box::new(|texto| eprintln!("{texto}")), espera: ESPERA_TRAVA, estado })
    }

    /// Começa o registro vazio de um projeto novo. Recusa se o arquivo já existir.
    pub fn criar(caminho: impl Into<PathBuf>, chave: &str) -> Result<Self, ErroRegistro> {
        let caminho = caminho.into();
        estrear(&caminho, vec![])?;
        Self::abrir(caminho, chave)
    }

    /// Para onde vão os avisos de tipo já ocupado. Sem isto, vão para a saída de erros.
    pub fn com_avisos(mut self, avisar: impl Fn(&str) + Send + Sync + 'static) -> Self {
        self.avisar = Box::new(avisar);
        self
    }

    /// Quanto esperar por outro processo que esteja registrando. Sem isto, 10 segundos.
    pub fn com_espera(mut self, espera: Duration) -> Self {
        self.espera = espera;
        self
    }

    fn estado(&self) -> Arc<Estado> {
        self.estado.read().unwrap_or_else(PoisonError::into_inner).clone()
    }

    /// Relê o arquivo, com a trava, grava o que `acao` devolver e só depois troca o estado em memória. Com `None`, nada muda.
    fn mudar(&self, acao: impl FnOnce(&Estado) -> Result<Option<Estado>, ErroRegistro>) -> Result<Arc<Estado>, ErroRegistro> {
        let _trava = Trava::obter(&self.caminho, self.espera)?;
        let atual = ler(&self.caminho)?; // outro processo pode ter gravado desde a abertura
        let novo = match acao(&atual)? {
            Some(novo) => {
                gravar(&self.caminho, &novo)?;
                novo
            }
            None => atual,
        };
        let novo = Arc::new(novo);
        *self.estado.write().unwrap_or_else(PoisonError::into_inner) = novo.clone();
        Ok(novo)
    }

    // -------------------------------------------------------- tipos

    /// (classe, tipo atual), na ordem do registro.
    pub fn tipos(&self) -> Vec<(String, String)> {
        self.estado().itens.iter().map(|i| (texto(i, "classe").into(), texto(i, "tipo").into())).collect()
    }

    pub fn tipo(&self, classe: &str) -> Result<String, ErroRegistro> {
        Ok(texto(self.estado().item(classe)?, "tipo").into())
    }

    /// Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.
    pub fn anteriores(&self, classe: &str) -> Result<Vec<String>, ErroRegistro> {
        Ok(anteriores(self.estado().item(classe)?).map(Into::into).collect())
    }

    /// Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.
    pub fn classes(&self, valor: &str) -> Vec<String> {
        self.estado().classes(&extrair_tipo(valor))
    }

    /// Se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).
    pub fn usa_tabela_unica(&self, classe: &str) -> Result<bool, ErroRegistro> {
        let estado = self.estado();
        let item = estado.item(classe)?;
        Ok(item.contains_key("reservado") || item.contains_key("compartilhado"))
    }

    /// Atribui por sorteio e grava o tipo de uma classe nova. Se o sorteado já tiver dono, avisa e sorteia o próximo. Classe
    /// já registrada mantém o tipo que tem.
    pub fn registrar(&self, classe: &str) -> Result<String, ErroRegistro> {
        self.incluir_classe(classe, |atual| {
            let usados: Vec<_> = atual.itens.iter().flat_map(tipos_do_item).collect();
            let tipo = sortear_tipo(classe, &usados, &self.chave, |t| {
                let dona = atual.classes(t).pop().unwrap_or_default();
                (self.avisar)(&format!("Aviso: {t} já pertence a {dona}. Sorteando o próximo tipo para {classe}."));
            })?;
            Ok(item_novo(classe, &tipo, false))
        })
    }

    /// Usa um tipo de Z6 a Z9, escolhido pelo programador, que pode já servir a outras classes.
    pub fn registrar_reservado(&self, classe: &str, reservado: &str) -> Result<String, ErroRegistro> {
        if !TIPOS_RESERVADOS.contains(&reservado) {
            let motivo = format!("{reservado:?} não é um tipo reservado. Só {} podem ser escolhidos", TIPOS_RESERVADOS.join(", "));
            return Err(ErroRegistro::Escolha(motivo));
        }
        let tipo = self.incluir_classe(classe, |atual| {
            let outras = atual.classes(reservado);
            if !outras.is_empty() {
                let outras = outras.join(", ");
                (self.avisar)(&format!("Aviso: {reservado} também é o tipo de {outras}. A tabela única impede códigos iguais entre elas."));
            }
            Ok(item_novo(classe, reservado, true))
        })?;
        if tipo == reservado { Ok(tipo) } else { Err(ErroRegistro::Escolha(format!("{classe} já tem o tipo {tipo}, que não pode mudar"))) }
    }

    /// Se a classe já estiver no registro, nada muda.
    fn incluir_classe(&self, classe: &str, criar: impl FnOnce(&Estado) -> Result<Item, ErroRegistro>) -> Result<String, ErroRegistro> {
        let estado = self.mudar(|atual| {
            if atual.item(classe).is_ok() {
                return Ok(None);
            }
            let mut novo = atual.clone();
            novo.itens.push(criar(atual)?);
            Ok(Some(novo))
        })?;
        Ok(texto(estado.item(classe)?, "tipo").into())
    }

    // -------------------------------------------------------- códigos

    /// Um código para a classe. Para gravar, prefira [`emitir`](Self::emitir).
    pub fn gerar(&self, classe: &str) -> Result<String, ErroRegistro> {
        Ok(crate::gerar(&self.tipo(classe)?, &self.chave)?)
    }

    /// Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes.
    ///
    /// `gravar(codigo, tabela_unica)` deve, numa só transação, inserir na tabela da classe e, se `tabela_unica`, também em
    /// lnln_emitido; devolve `Ok(false)` (com a transação desfeita) quando a restrição de unicidade recusar. Qualquer outro
    /// erro do banco deve sair como `Err`, que encerra as tentativas.
    pub fn emitir<E>(&self, classe: &str, mut gravar: impl FnMut(&str, bool) -> Result<bool, E>) -> Result<String, ErroEmissao<E>> {
        let unica = self.usa_tabela_unica(classe)?;
        for _ in 0..5 {
            let codigo = self.gerar(classe)?;
            if gravar(&codigo, unica).map_err(ErroEmissao::Banco)? {
                return Ok(codigo);
            }
        }
        Err(ErroRegistro::Colisoes(classe.into()).into())
    }

    /// O mesmo que [`emitir`](Self::emitir), para bancos assíncronos.
    pub async fn emitir_async<E, F>(&self, classe: &str, mut gravar: impl FnMut(String, bool) -> F) -> Result<String, ErroEmissao<E>>
    where
        F: Future<Output = Result<bool, E>>,
    {
        let unica = self.usa_tabela_unica(classe)?;
        for _ in 0..5 {
            let codigo = self.gerar(classe)?;
            if gravar(codigo.clone(), unica).await.map_err(ErroEmissao::Banco)? {
                return Ok(codigo);
            }
        }
        Err(ErroRegistro::Colisoes(classe.into()).into())
    }

    /// Confere a estrutura e avisa se o tipo não for de nenhuma classe do registro.
    pub fn validar(&self, valor: &str) -> Result<Validado, crate::Invalido> {
        let canonico = validar(valor)?;
        let tipo_diferente = self.classes(&canonico).is_empty();
        Ok(Validado { canonico, tipo_diferente })
    }

    /// Confere a estrutura e avisa se o tipo não for da classe.
    pub fn validar_classe(&self, valor: &str, classe: &str) -> Result<Validado, ErroRegistro> {
        Ok(validar_tipo(valor, &tipos_do_item(self.estado().item(classe)?))?)
    }

    // -------------------------------------------------------- exibição

    /// Exibição geral, com ou sem hífen. Pode mudar a qualquer momento, porque não altera nenhum código gravado.
    pub fn definir_hifen(&self, hifen: bool) -> Result<(), ErroRegistro> {
        self.mudar(|atual| Ok(Some(Estado { hifen, itens: atual.itens.clone() }))).map(drop)
    }

    /// Exibição só de uma classe. Com `None`, ela volta a seguir a geral.
    pub fn definir_hifen_da_classe(&self, classe: &str, hifen: Option<bool>) -> Result<(), ErroRegistro> {
        self.mudar(|atual| {
            atual.item(classe)?;
            let mut novo = atual.clone();
            for item in novo.itens.iter_mut().filter(|i| texto(i, "classe") == classe) {
                item.shift_remove("hifen"); // remove() trocaria a ordem dos campos
                if let Some(hifen) = hifen {
                    item.insert("hifen".into(), hifen.into());
                }
            }
            Ok(Some(novo))
        })
        .map(drop)
    }

    /// O que vale para a classe: a configuração dela ou, se não houver, a geral.
    pub fn mostra_hifen(&self, classe: Option<&str>) -> bool {
        let estado = self.estado();
        classe.and_then(|c| estado.item(c).ok()?.get("hifen")?.as_bool()).unwrap_or(estado.hifen)
    }

    /// O código como deve aparecer na tela. Sem classe, ela é deduzida do tipo; num tipo com várias classes não há como
    /// deduzir, e vale a configuração geral.
    pub fn exibir(&self, valor: &str, classe: Option<&str>) -> String {
        let possiveis = self.classes(valor);
        let deduzida = if possiveis.len() == 1 { possiveis.first().map(String::as_str) } else { None };
        if self.mostra_hifen(classe.or(deduzida)) { formatar(valor) } else { normalizar(valor) }
    }
}
