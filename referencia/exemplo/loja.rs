// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
//!
//! O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta.
//! `usuario` vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.

use rusqlite::{Connection, OptionalExtension, Params, ffi, params};
use std::fmt;
use std::time::{SystemTime, UNIX_EPOCH};

/// Num projeto, vem do tipos.json.
pub const TIPO_PEDIDO: &str = "Q9";
/// Falhas por minuto e por usuário; ajuste ao uso real.
pub const MAXIMO: u32 = 10;
const JANELA: f64 = 60.0;

#[derive(Debug)]
pub enum Falha {
    /// Num sistema web: resposta 429.
    MuitasTentativas,
    /// 5 códigos seguidos já existiam: há defeito no gerador ou no banco.
    Colisoes,
    Motor(lnln::Erro),
    Banco(rusqlite::Error),
}

impl fmt::Display for Falha {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::MuitasTentativas => f.write_str("Muitas tentativas"),
            Self::Colisoes => f.write_str("5 códigos seguidos já existiam. Verifique o gerador e o banco"),
            Self::Motor(erro) => erro.fmt(f),
            Self::Banco(erro) => erro.fmt(f),
        }
    }
}

impl std::error::Error for Falha {}

impl From<lnln::Erro> for Falha {
    fn from(erro: lnln::Erro) -> Self {
        Self::Motor(erro)
    }
}

impl From<rusqlite::Error> for Falha {
    fn from(erro: rusqlite::Error) -> Self {
        Self::Banco(erro)
    }
}

pub fn abrir_banco(esquema: &str) -> rusqlite::Result<Connection> {
    let bd = Connection::open_in_memory()?;
    bd.execute_batch(esquema)?;
    Ok(bd)
}

/// Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes. Devolve (uuid, código).
///
/// `gerar` sorteia o código: num projeto, `|| lnln::gerar(TIPO_PEDIDO, &chave)`.
pub fn criar_pedido(
    bd: &Connection,
    usuario: &str,
    descricao: &str,
    mut gerar: impl FnMut() -> Result<String, lnln::Erro>,
) -> Result<(String, String), Falha> {
    for _ in 0..5 {
        let (uuid, codigo) = (uuid::Uuid::new_v4().to_string(), gerar()?);
        let valores = params![uuid, codigo, usuario, descricao];
        match bd.execute("INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)", valores) {
            Ok(_) => return Ok((uuid, codigo)),
            Err(rusqlite::Error::SqliteFailure(erro, _)) if erro.extended_code == ffi::SQLITE_CONSTRAINT_UNIQUE => {} // sorteia outro
            Err(erro) => return Err(erro.into()),
        }
    }
    Err(Falha::Colisoes)
}

/// O texto da única linha, ou `None`.
fn primeiro(bd: &Connection, consulta: &str, valores: impl Params) -> rusqlite::Result<Option<String>> {
    bd.query_row(consulta, valores, |linha| linha.get(0)).optional()
}

// ------------------------------------------------------------ rotas: UUID e dono

pub fn ver(bd: &Connection, usuario: &str, uuid: &str) -> rusqlite::Result<Option<String>> {
    primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?", [uuid, usuario])
}

pub fn alterar(bd: &Connection, usuario: &str, uuid: &str, descricao: &str) -> rusqlite::Result<bool> {
    Ok(bd.execute("UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?", [descricao, uuid, usuario])? == 1)
}

pub fn excluir(bd: &Connection, usuario: &str, uuid: &str) -> rusqlite::Result<bool> {
    Ok(bd.execute("DELETE FROM pedido WHERE uuid = ? AND dono = ?", [uuid, usuario])? == 1)
}

/// NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.
#[allow(non_snake_case)]
pub fn ver_ERRADO(bd: &Connection, _usuario: &str, uuid: &str) -> rusqlite::Result<Option<String>> {
    primeiro(bd, "SELECT descricao FROM pedido WHERE uuid = ?", [uuid])
}

// ------------------------------------------------------------ busca: LNLN e dono

/// UUID do pedido, para abrir a página, ou `None`. Código inválido, inexistente ou de outra pessoa dão a MESMA resposta; só o
/// registro interno os distingue.
pub fn buscar(bd: &Connection, usuario: &str, digitado: &str, origem: &str) -> Result<Option<String>, Falha> {
    let agora = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs_f64();
    let consulta = "SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?";
    let falhas: u32 = bd.query_row(consulta, params![usuario, agora - JANELA], |linha| linha.get(0))?;
    if falhas >= MAXIMO {
        return Err(Falha::MuitasTentativas);
    }
    let evento = match lnln::validar(digitado) {
        Err(motivo) => motivo.codigo(),
        Ok(codigo) => {
            let uuid = primeiro(bd, "SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?", [codigo.as_str(), usuario])?;
            if uuid.is_some() {
                return Ok(uuid);
            }
            let existe = primeiro(bd, "SELECT dono FROM pedido WHERE id_interno = ?", [codigo])?.is_some();
            if existe { "SEM_PERMISSAO" } else { "INEXISTENTE" }
        }
    };
    let valores = params![agora, usuario, origem, "busca de pedido", evento]; // sem o código
    bd.execute("INSERT INTO evento VALUES (?, ?, ?, ?, ?)", valores)?;
    Ok(None)
}
