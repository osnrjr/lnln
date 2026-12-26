// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! LNLN 1.0.2: identificador interno legível por pessoas.
//!
//! ```
//! assert_eq!(lnln::validar("q9n5-s3f4-v6f3-z3k5").unwrap(), "Q9N5S3F4V6F3Z3K5");
//! let chave = lnln::nova_chave()?; // num projeto: lnln::chave_do_ambiente()
//! let codigo = lnln::gerar("Q9", &chave)?; // grave com UNIQUE
//! # Ok::<(), lnln::Erro>(())
//! ```
//!
//! Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../exemplo/loja.rs).
//! Especificação: ../../LNLN.md.
#![forbid(unsafe_code)]

mod registro;
pub use registro::*;

use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;
use std::fmt;

pub const VERSAO: &str = "1.0.2";
pub const LETRAS: &str = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
pub const DIGITOS: &str = "123456789";
pub const PESOS: [u32; 14] = [46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202];
pub const MODULO: u32 = 233;
/// 26 letras × 9 números.
pub const PARES: i64 = 234;
/// 234⁶: combinações dos 12 caracteres sorteados.
pub const POR_TIPO: i64 = PARES.pow(6);
/// A1 a Z5.
pub const SORTEAVEIS: i64 = 230;
/// Nunca saem do sorteio: só por escolha do programador.
pub const TIPOS_RESERVADOS: [&str; 4] = ["Z6", "Z7", "Z8", "Z9"];
pub const VARIAVEL_CHAVE: &str = "LNLN_CHAVE";

/// Por que um código foi recusado, na ordem em que os erros são conferidos.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Invalido {
    Tamanho,
    Formato,
    Verificador,
}

impl Invalido {
    /// O nome do erro na especificação.
    pub fn codigo(self) -> &'static str {
        match self {
            Self::Tamanho => "TAMANHO_INVALIDO",
            Self::Formato => "FORMATO_INVALIDO",
            Self::Verificador => "VERIFICADOR_INVALIDO",
        }
    }
}

impl fmt::Display for Invalido {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.codigo())
    }
}

impl std::error::Error for Invalido {}

/// Um código válido. Com `tipo_diferente`, traz o aviso TIPO_DIFERENTE da especificação: o tipo não é nenhum dos esperados.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Validado {
    pub canonico: String,
    pub tipo_diferente: bool,
}

/// Erro de uso do motor. Nenhuma mensagem mostra a chave.
#[derive(Debug, Clone, PartialEq, Eq)]
#[non_exhaustive]
pub enum Erro {
    /// O código não é um LNLN válido.
    Invalido(Invalido),
    /// O tipo não é uma letra A–Z seguida de um número 1–9.
    Tipo,
    /// Chave ausente ou sem 64 dígitos hexadecimais.
    Chave,
    Classe(String),
    /// Os 230 tipos sorteáveis já têm dono.
    Cheio,
    Dados,
    ForaDoIntervalo,
    /// O sistema não forneceu números aleatórios seguros.
    Sorteio(String),
}

impl fmt::Display for Erro {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Invalido(motivo) => write!(f, "Identificador inválido: {motivo}"),
            Self::Tipo => write!(f, "Tipo inválido: use uma letra A–Z e um número 1–9 (ex.: R1)"),
            Self::Chave => write!(f, "Defina {VARIAVEL_CHAVE} com 64 dígitos hexadecimais. Crie uma com: registro chave"),
            Self::Classe(nome) => write!(f, "Nome de classe inválido: {nome:?}. Use minúsculas sem acento (ex.: pedido, vendas.pedido)"),
            Self::Cheio => write!(
                f,
                "Registro cheio: os {SORTEAVEIS} tipos sorteáveis já têm dono. Para continuar, escolha um reservado (Z6 a Z9), que aceita várias classes"
            ),
            Self::Dados => write!(f, "São necessários 14 caracteres de dados, em pares de letra e número (16, com o verificador)"),
            Self::ForaDoIntervalo => write!(f, "Inteiro fora do intervalo do LNLN"),
            Self::Sorteio(causa) => write!(f, "O sistema não forneceu números aleatórios seguros: {causa}"),
        }
    }
}

impl std::error::Error for Erro {}

impl From<Invalido> for Erro {
    fn from(motivo: Invalido) -> Self {
        Self::Invalido(motivo)
    }
}

/// Somente A–Z/0–9, em maiúsculas. Retira o resto ANTES de converter: nada de fora do ASCII pode virar letra.
pub fn normalizar(valor: &str) -> String {
    valor.chars().filter(char::is_ascii_alphanumeric).map(|c| c.to_ascii_uppercase()).collect()
}

/// Forma de exibição, LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave a forma de [`normalizar`].
pub fn formatar(valor: &str) -> String {
    let c = normalizar(valor);
    if c.len() != 16 {
        return c;
    }
    [&c[..4], &c[4..8], &c[8..12], &c[12..]].join("-")
}

/// A=1 … Z=26; os números 1–9 valem o próprio número.
pub fn valor_caractere(c: u8) -> Option<u32> {
    match c {
        b'A'..=b'Z' => Some(u32::from(c - b'A') + 1),
        b'1'..=b'9' => Some(u32::from(c - b'0')),
        _ => None,
    }
}

/// Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).
pub fn calcular_verificador(dados14: &str) -> Result<String, Erro> {
    if dados14.len() != 14 {
        return Err(Erro::Dados);
    }
    let mut soma = 0;
    for (c, peso) in dados14.bytes().zip(PESOS) {
        soma += peso * valor_caractere(c).ok_or(Erro::Dados)?;
    }
    Ok(par(i64::from(soma % MODULO)))
}

/// Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).
fn par(indice: i64) -> String {
    let (letra, digito) = ((indice / 9) as usize, (indice % 9) as usize);
    [&LETRAS[letra..=letra], &DIGITOS[digito..=digito]].concat()
}

/// Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.
fn em_pares(n: i64, quantos: u32) -> String {
    (0..quantos).rev().map(|i| par(n / PARES.pow(i) % PARES)).collect()
}

/// Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.
pub fn montar(dados14: &str) -> Result<String, Erro> {
    let verificador = calcular_verificador(dados14)?;
    Ok([&dados14[..2], &verificador, &dados14[2..]].concat())
}

/// Os 14 caracteres de dados (o identificador sem as posições 3 e 4).
pub fn extrair_dados(valor: &str) -> Result<String, Erro> {
    let c = normalizar(valor);
    if c.len() == 16 { Ok([&c[..2], &c[4..]].concat()) } else { Err(Erro::Dados) }
}

/// O tipo da entidade (posições 1 e 2).
pub fn extrair_tipo(valor: &str) -> String {
    normalizar(valor).chars().take(2).collect()
}

/// Se o texto é só de pares letra A–Z e número 1–9.
fn so_pares(texto: &str) -> bool {
    texto.len() % 2 == 0 && texto.bytes().enumerate().all(|(i, c)| if i % 2 == 0 { c.is_ascii_uppercase() } else { matches!(c, b'1'..=b'9') })
}

pub(crate) fn eh_tipo(texto: &str) -> bool {
    texto.len() == 2 && so_pares(texto)
}

/// Minúsculas, números e `_`, em partes separadas por ponto que começam com letra.
pub(crate) fn eh_classe(texto: &str) -> bool {
    texto.split('.').all(|parte| {
        parte.starts_with(|c: char| c.is_ascii_lowercase()) && parte.bytes().all(|c| matches!(c, b'a'..=b'z' | b'0'..=b'9' | b'_'))
    })
}

/// Confere na ordem normativa e devolve a forma canônica ou o primeiro erro: tamanho, formato e verificador.
pub fn validar(valor: &str) -> Result<String, Invalido> {
    let c = normalizar(valor);
    if c.len() != 16 {
        return Err(Invalido::Tamanho);
    }
    if !so_pares(&c) {
        return Err(Invalido::Formato);
    }
    match montar(&[&c[..2], &c[4..]].concat()) {
        Ok(certo) if certo == c => Ok(c),
        _ => Err(Invalido::Verificador),
    }
}

/// Valida e compara o tipo com os esperados. O tipo não invalida: se o código for de outro, continua válido, com
/// `tipo_diferente`. Quem decide é a busca na tabela da classe.
pub fn validar_tipo(valor: &str, esperados: &[&str]) -> Result<Validado, Erro> {
    let canonico = validar(valor)?;
    if !esperados.iter().all(|t| eh_tipo(t)) {
        return Err(Erro::Tipo);
    }
    let tipo_diferente = !esperados.contains(&&canonico[..2]);
    Ok(Validado { canonico, tipo_diferente })
}

// ------------------------------------------------------------ chave e geração

fn sortear_bytes<const N: usize>() -> Result<[u8; N], Erro> {
    let mut bytes = [0; N];
    getrandom::fill(&mut bytes).map_err(|e| Erro::Sorteio(e.to_string()))?;
    Ok(bytes)
}

fn em_hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.
pub fn nova_chave() -> Result<String, Erro> {
    Ok(em_hex(&sortear_bytes::<32>()?))
}

/// Lê LNLN_CHAVE. Não há valor padrão: sem ela, devolve um texto vazio, que [`gerar`] recusa.
pub fn chave_do_ambiente() -> String {
    std::env::var(VARIAVEL_CHAVE).unwrap_or_default()
}

fn bytes_da_chave(chave: &str) -> Result<Vec<u8>, Erro> {
    if chave.len() != 64 || !chave.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(Erro::Chave);
    }
    (0..64).step_by(2).map(|i| u8::from_str_radix(&chave[i..i + 2], 16).map_err(|_| Erro::Chave)).collect()
}

/// HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo `modulo`. O resto
/// é calculado byte a byte: nenhum valor intermediário passa de 63 bits.
fn derivar(chave: &str, uso: &str, contexto: &str, complemento: &str, modulo: i64) -> Result<i64, Erro> {
    let mut mac = Hmac::<Sha256>::new_from_slice(&bytes_da_chave(chave)?).map_err(|_| Erro::Chave)?;
    mac.update(format!("LNLN-{VERSAO}|{uso}|{contexto}|{complemento}").as_bytes());
    Ok(mac.finalize().into_bytes().iter().fold(0, |resto, b| (resto * 256 + i64::from(*b)) % modulo))
}

/// Cria um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema.
///
/// A unicidade NÃO é garantida aqui: use UNIQUE no banco e tente de novo em caso de colisão ([`Registro::emitir`]).
pub fn gerar(tipo: &str, chave: &str) -> Result<String, Erro> {
    gerar_com_sorteio(tipo, chave, &sortear_bytes()?)
}

/// Só para testes: com o sorteio informado, o resultado é sempre o mesmo. Em uso normal, chame [`gerar`].
pub fn gerar_com_sorteio(tipo: &str, chave: &str, sorteio: &[u8; 16]) -> Result<String, Erro> {
    if !eh_tipo(tipo) {
        return Err(Erro::Tipo);
    }
    let n = derivar(chave, "id", tipo, &em_hex(sorteio), POR_TIPO)?;
    montar(&[tipo, &em_pares(n, 6)].concat())
}

/// Tipo de uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra classe, chama
/// `ao_colidir` com ele e repete com a tentativa seguinte. Nunca devolve um reservado.
pub fn sortear_tipo(classe: &str, usados: &[&str], chave: &str, mut ao_colidir: impl FnMut(&str)) -> Result<String, Erro> {
    if !eh_classe(classe) {
        return Err(Erro::Classe(classe.into()));
    }
    if tipos_sorteaveis().iter().all(|t| usados.contains(&t.as_str())) {
        return Err(Erro::Cheio);
    }
    let mut tentativa = 0_u64;
    loop {
        let tipo = par(derivar(chave, "tipo", classe, &tentativa.to_string(), SORTEAVEIS)?);
        if !usados.contains(&tipo.as_str()) {
            return Ok(tipo);
        }
        ao_colidir(&tipo);
        tentativa += 1;
    }
}

/// Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.
pub fn tipos_sorteaveis() -> Vec<String> {
    (0..SORTEAVEIS).map(par).collect()
}

// ------------------------------------------------------------ forma compacta e correção

/// Forma compacta para o banco (BIGINT): tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits.
pub fn para_inteiro(valor: &str) -> Result<i64, Erro> {
    let dados = extrair_dados(&validar(valor)?)?;
    Ok(dados.as_bytes().chunks(2).fold(0, |n, ln| n * PARES + i64::from(ln[0] - b'A') * 9 + i64::from(ln[1] - b'1')))
}

/// Identificador canônico a partir da forma compacta.
pub fn de_inteiro(n: i64) -> Result<String, Erro> {
    if !(0..PARES * POR_TIPO).contains(&n) {
        return Err(Erro::ForaDoIntervalo);
    }
    montar(&em_pares(n, 7))
}

/// Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e nunca
/// corrija automaticamente.
pub fn candidatos_correcao(valor: &str) -> Vec<String> {
    let c = normalizar(valor);
    if validar(&c) != Err(Invalido::Verificador) {
        return vec![];
    }
    (0..16)
        .flat_map(|i| {
            let c = &c;
            let alfabeto = if i % 2 == 0 { LETRAS } else { DIGITOS };
            alfabeto.chars().map(move |ch| format!("{}{ch}{}", &c[..i], &c[i + 1..]))
        })
        .filter(|candidato| validar(candidato).is_ok())
        .collect()
}
