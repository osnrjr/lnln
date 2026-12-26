// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Leitura de vetores-teste.json.
use serde_json::Value;
use std::sync::LazyLock;

pub fn vetores() -> &'static Value {
    static VETORES: LazyLock<Value> = LazyLock::new(|| {
        let caminho = concat!(env!("CARGO_MANIFEST_DIR"), "/../../vetores-teste.json");
        serde_json::from_str(&std::fs::read_to_string(caminho).unwrap()).unwrap()
    });
    &VETORES
}

pub fn casos(nome: &str) -> &'static [Value] {
    vetores()[nome].as_array().unwrap()
}

pub fn chave() -> &'static str {
    texto(vetores(), "chave_de_teste")
}

pub fn texto<'a>(caso: &'a Value, campo: &str) -> &'a str {
    caso[campo].as_str().unwrap()
}

/// O campo pode ser um texto ou uma lista deles.
pub fn textos<'a>(caso: &'a Value, campo: &str) -> Vec<&'a str> {
    match &caso[campo] {
        Value::Array(lista) => lista.iter().map(|v| v.as_str().unwrap()).collect(),
        unico => vec![unico.as_str().unwrap()],
    }
}
