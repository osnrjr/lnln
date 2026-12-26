// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

//! Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.

use lnln::Erro;
use serde_json::{Map, Value, json};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let entrada: Map<String, Value> = serde_json::from_reader(std::io::stdin().lock())?;
    let mut respostas = Map::new();
    for (operacao, casos) in &entrada {
        let casos = casos.as_array().ok_or("esperada uma lista de casos")?;
        let lista = casos.iter().map(|args| responder(operacao, args).unwrap_or_else(|_| "ERRO".into()));
        respostas.insert(operacao.clone(), lista.collect());
    }
    println!("{}", Value::Object(respostas));
    Ok(())
}

fn textos(valor: &Value) -> Vec<&str> {
    match valor {
        Value::Array(lista) => lista.iter().map(|v| v.as_str().expect("texto")).collect(),
        unico => vec![unico.as_str().expect("texto")],
    }
}

fn responder(operacao: &str, args: &Value) -> Result<Value, Erro> {
    // Um &str nunca é nulo: a entrada nula vale como texto vazio.
    let texto = |i: usize| if args[i].is_null() { "" } else { args[i].as_str().expect("texto") };
    Ok(match operacao {
        "normalizar" => lnln::normalizar(texto(0)).into(),
        "formatar" if args.get(1) == Some(&json!(false)) => lnln::normalizar(texto(0)).into(),
        "formatar" => lnln::formatar(texto(0)).into(),
        "validar" => match lnln::validar(texto(0)) {
            Ok(canonico) => json!([true, null, canonico, null]),
            Err(motivo) => json!([false, motivo.codigo(), "", null]),
        },
        "validar_com_tipo" => match lnln::validar_tipo(texto(0), &textos(&args[1])) {
            Ok(r) => json!([true, null, r.canonico, r.tipo_diferente.then_some("TIPO_DIFERENTE")]),
            Err(Erro::Invalido(motivo)) => json!([false, motivo.codigo(), "", null]),
            Err(erro) => return Err(erro),
        },
        "extrair_tipo" => lnln::extrair_tipo(texto(0)).into(),
        "extrair_dados" => lnln::extrair_dados(texto(0))?.into(),
        "para_inteiro" => lnln::para_inteiro(texto(0))?.to_string().into(),
        "de_inteiro" => lnln::de_inteiro(texto(0).parse().expect("inteiro"))?.into(),
        "candidatos_correcao" => lnln::candidatos_correcao(texto(0)).into(),
        // O tipo &[u8; 16] já impede outro tamanho; a entrada com 15 bytes é recusada aqui.
        "gerar" if texto(2).len() != 32 => return Err(Erro::Dados),
        "gerar" => {
            let sorteio = u128::from_str_radix(texto(2), 16).expect("16 bytes em hexadecimal");
            lnln::gerar_com_sorteio(texto(0), texto(1), &sorteio.to_be_bytes())?.into()
        }
        "sortear_tipo" => {
            let mut avisos = vec![];
            let tipo = lnln::sortear_tipo(texto(0), &textos(&args[1]), texto(2), |t| avisos.push(t.to_string()))?;
            json!([tipo, avisos])
        }
        "conferir_registro" => lnln::conferir_registro(&args[0]).iter().map(|p| p.erro).collect(),
        "tipos_sorteaveis" => lnln::tipos_sorteaveis().into(),
        _ => panic!("operação desconhecida: {operacao}"),
    })
}
