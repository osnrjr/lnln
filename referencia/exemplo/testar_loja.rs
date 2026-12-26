// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Teste com dois usuários (especificação, seção 10.6).  Rodar:  cargo test

use loja::*;
use rusqlite::{Connection, ffi};

const REDE: &str = "198.51.100.7";

fn sortear() -> Result<String, lnln::Erro> {
    let vetores: serde_json::Value = serde_json::from_str(include_str!("../../vetores-teste.json")).unwrap();
    lnln::gerar(TIPO_PEDIDO, vetores["chave_de_teste"].as_str().unwrap())
}

/// Um banco novo, com um pedido de Bruno: (banco, uuid, código).
fn com_pedido() -> (Connection, String, String) {
    let bd = abrir_banco(include_str!("esquema.sql")).unwrap();
    let (uuid, codigo) = criar_pedido(&bd, "bruno", "pedido de Bruno", sortear).unwrap();
    (bd, uuid, codigo)
}

#[test]
fn ana_nao_ve_nem_muda_o_pedido_de_bruno_mesmo_com_os_identificadores_verdadeiros() {
    let (bd, uuid, codigo) = com_pedido();
    assert_eq!(buscar(&bd, "ana", &codigo, REDE).unwrap(), None);
    assert_eq!(ver(&bd, "ana", &uuid).unwrap(), None);
    assert!(!alterar(&bd, "ana", &uuid, "trocado").unwrap());
    assert!(!excluir(&bd, "ana", &uuid).unwrap());
    assert_eq!(ver(&bd, "bruno", &uuid).unwrap().unwrap(), "pedido de Bruno");
}

#[test]
fn bruno_consegue_tudo_a_recusa_a_ana_veio_da_permissao() {
    let (bd, uuid, codigo) = com_pedido();
    assert_eq!(buscar(&bd, "bruno", &codigo.to_lowercase(), "203.0.113.9").unwrap().unwrap(), uuid);
    assert!(alterar(&bd, "bruno", &uuid, "novo").unwrap());
    assert_eq!(ver(&bd, "bruno", &uuid).unwrap().unwrap(), "novo");
    assert!(excluir(&bd, "bruno", &uuid).unwrap());
}

#[test]
fn sem_o_dono_na_consulta_nem_o_uuid_protege() {
    let (bd, uuid, _) = com_pedido();
    assert_eq!(ver_ERRADO(&bd, "ana", &uuid).unwrap().unwrap(), "pedido de Bruno"); // IDOR
}

#[test]
fn mesma_resposta_para_quem_pergunta_registros_diferentes_para_quem_observa() {
    let (bd, _, codigo) = com_pedido();
    let errado = format!("{}{}", &codigo[..15], if codigo.ends_with('1') { '2' } else { '1' });
    for digitado in [&codigo, &sortear().unwrap(), &errado, "abc"] {
        assert_eq!(buscar(&bd, "ana", digitado, REDE).unwrap(), None);
    }
    let mut consulta = bd.prepare("SELECT evento, usuario || origem || rota || evento FROM evento ORDER BY rowid").unwrap();
    let linhas = consulta.query_map([], |l| Ok((l.get(0)?, l.get(1)?))).unwrap();
    let (eventos, tudo): (Vec<String>, Vec<String>) = linhas.map(Result::unwrap).unzip();
    assert_eq!(eventos, ["SEM_PERMISSAO", "INEXISTENTE", "VERIFICADOR_INVALIDO", "TAMANHO_INVALIDO"]);
    assert!(!tudo.concat().contains(&codigo));
}

#[test]
fn limite_por_usuario_ana_e_barrada_e_bruno_na_mesma_rede_nao() {
    let (bd, uuid, codigo) = com_pedido();
    for _ in 0..MAXIMO {
        assert_eq!(buscar(&bd, "ana", &sortear().unwrap(), REDE).unwrap(), None);
    }
    assert!(matches!(buscar(&bd, "ana", &codigo, REDE), Err(Falha::MuitasTentativas)));
    assert_eq!(buscar(&bd, "bruno", &codigo, REDE).unwrap().unwrap(), uuid);
}

#[test]
fn codigo_repetido_pede_outro_sorteio_codigo_invalido_nao() {
    let (bd, _, codigo) = com_pedido();
    let outro = sortear().unwrap();
    let mut sorteios = [codigo, outro.clone()].into_iter();
    assert_eq!(criar_pedido(&bd, "ana", "x", || Ok(sorteios.next().unwrap())).unwrap().1, outro);
    let mut vezes = 0;
    let falha = criar_pedido(&bd, "ana", "x", || {
        vezes += 1;
        Ok("A1A1A1A1A1A1A1A1".into())
    });
    assert!(matches!(falha, Err(Falha::Banco(rusqlite::Error::SqliteFailure(e, _))) if e.extended_code == ffi::SQLITE_CONSTRAINT_CHECK));
    assert_eq!(vezes, 1);
}
