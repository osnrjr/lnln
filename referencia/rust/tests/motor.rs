// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Testes do motor, os mesmos de ../python/test_lnln.py.  Rodar:  cargo test

mod comum;
use comum::{casos, chave, texto, textos, vetores};
use lnln::*;
use std::collections::HashSet;

#[test]
fn constantes_normativas() {
    let v = vetores();
    assert_eq!(texto(v, "versao_especificacao"), VERSAO);
    assert_eq!(v["pesos"], serde_json::json!(PESOS));
    assert_eq!(v["modulo"], MODULO);
    assert_eq!(textos(v, "tipos_reservados"), TIPOS_RESERVADOS);
}

#[test]
fn vetores_validos() {
    for v in casos("validos") {
        let (canonico, formatado) = (texto(v, "canonico"), texto(v, "formatado"));
        assert_eq!(montar(texto(v, "dados_14")).unwrap(), canonico);
        assert_eq!(formatar(canonico), formatado);
        assert_eq!(extrair_tipo(formatado), texto(v, "tipo"));
        assert_eq!(extrair_dados(formatado).unwrap(), texto(v, "dados_14"));
        assert_eq!(validar(formatado).unwrap(), canonico);
        let n = para_inteiro(formatado).unwrap();
        assert_eq!(n.to_string(), texto(v, "inteiro"));
        assert_eq!(de_inteiro(n).unwrap(), canonico);
    }
    assert_eq!(para_inteiro("X"), Err(Erro::Invalido(Invalido::Tamanho)));
    for n in [-1, PARES * POR_TIPO, i64::MIN, i64::MAX] {
        assert_eq!(de_inteiro(n), Err(Erro::ForaDoIntervalo));
    }
}

#[test]
fn vetores_invalidos() {
    for v in casos("invalidos") {
        assert_eq!(validar(texto(v, "entrada")).unwrap_err().codigo(), texto(v, "erro"));
    }
}

#[test]
fn normalizacao_e_tipo_esperado() {
    for v in casos("normalizacao") {
        assert_eq!(validar(texto(v, "entrada")).unwrap(), texto(v, "canonico"));
    }
    assert_eq!(normalizar("i1-\u{131}\u{130}\u{17f}\u{212a}"), "I1"); // letras de fora do ASCII nunca viram I, S nem K
    for ruim in ["ééé", "日本語日本語日本", "Q9é"] {
        assert!(montar(ruim).is_err() && extrair_dados(ruim).is_err()); // sem interromper o programa
    }
    for v in casos("tipo_esperado") {
        let r = validar_tipo(texto(v, "entrada"), &textos(v, "tipo_esperado")).unwrap();
        assert_eq!(r.tipo_diferente, v["aviso"] == "TIPO_DIFERENTE");
    }
    for tipo in ["", "q9", "Q9\n", "é"] {
        assert_eq!(validar_tipo(texto(&casos("validos")[0], "canonico"), &[tipo]), Err(Erro::Tipo));
    }
}

#[test]
fn toda_troca_de_um_caractere_e_toda_transposicao_sao_detectadas() {
    for v in casos("validos") {
        let s: Vec<char> = texto(v, "canonico").chars().collect();
        let recusado = |t: &[char]| validar(&t.iter().collect::<String>()).is_err();
        for i in 0..16 {
            for ch in LETRAS.chars().chain(DIGITOS.chars()).chain(['0']).filter(|ch| *ch != s[i]) {
                let mut t = s.clone();
                t[i] = ch;
                assert!(recusado(&t), "{s:?}: troca na posição {}", i + 1);
            }
            for j in (i + 1..16).filter(|j| s[i] != s[*j]) {
                let mut t = s.clone();
                t.swap(i, j);
                assert!(recusado(&t), "{s:?}: transposição {}-{}", i + 1, j + 1);
            }
        }
    }
}

#[test]
fn derivacao_da_chave() {
    for v in casos("derivacao_tipo") {
        assert_eq!(sortear_tipo(texto(v, "classe"), &textos(v, "usados"), chave(), |_| ()).unwrap(), texto(v, "tipo"));
    }
    let outra = &vetores()["derivacao_tipo_outra_chave"];
    for v in outra["tipos"].as_array().unwrap() {
        assert_eq!(sortear_tipo(texto(v, "classe"), &[], texto(outra, "chave"), |_| ()).unwrap(), texto(v, "tipo"));
    }
    for v in casos("derivacao_id") {
        let sorteio = u128::from_str_radix(texto(v, "sorteio_hex"), 16).unwrap().to_be_bytes();
        assert_eq!(gerar_com_sorteio(texto(v, "tipo"), chave(), &sorteio).unwrap(), texto(v, "canonico"));
    }
    let todos = tipos_sorteaveis();
    let todos: Vec<_> = todos.iter().map(String::as_str).collect();
    assert_eq!(todos.iter().collect::<HashSet<_>>().len(), 230);
    assert_eq!(sortear_tipo("pedido", &todos, chave(), |_| ()), Err(Erro::Cheio));
    assert_eq!(sortear_tipo("pedido", &todos[1..], chave(), |_| ()).unwrap(), "A1");
}

#[test]
fn geracao() {
    let codigos: HashSet<_> = (0..300).map(|_| gerar("R1", chave()).unwrap()).collect();
    assert_eq!(codigos.len(), 300);
    for codigo in codigos {
        assert_eq!(validar_tipo(&codigo, &["R1"]), Ok(Validado { canonico: codigo.clone(), tipo_diferente: false }));
    }
    for tipo in ["R0", "1R", "r1", "R", "R11", "11", "", "R1\n"] {
        assert_eq!(gerar(tipo, chave()), Err(Erro::Tipo));
    }
}

#[test]
fn chave_obrigatoria_e_nunca_exibida() {
    let quase = format!("{}g", &chave()[1..]);
    let com_quebra = format!("{}\n", chave());
    let acentuada = "é".repeat(32); // 64 bytes, mas não é hexadecimal
    for ruim in ["", "abc", &chave()[1..], &quase, &com_quebra, &acentuada] {
        let erro = gerar("R1", ruim).unwrap_err();
        assert_eq!(erro, Erro::Chave);
        assert!(!format!("{erro} {erro:?}").contains(&quase[..8]));
    }
    let nova = nova_chave().unwrap();
    assert!(nova.len() == 64 && nova != nova_chave().unwrap() && gerar("R1", &nova).is_ok());
}

#[test]
fn candidatos_de_correcao() {
    let certo = texto(&casos("validos")[0], "canonico");
    let errado = format!("{}{}", &certo[..15], if certo.ends_with('1') { '2' } else { '1' });
    assert!(candidatos_correcao(&errado).iter().any(|c| c == certo));
    assert!(candidatos_correcao(certo).is_empty());
}
