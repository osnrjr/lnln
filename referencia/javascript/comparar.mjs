// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.
import {
  candidatosCorrecao, conferirRegistro, deInteiro, extrairDados, extrairTipo, formatar, gerar, normalizar, paraInteiro,
  sortearTipo, tiposSorteaveis, validar,
} from './lnln.mjs';

const conferir = (...args) => {
  const r = validar(...args);
  return [r.valido, r.erro, r.canonico, r.aviso];
};
const OPERACOES = {
  normalizar,
  formatar,
  validar: conferir,
  validar_com_tipo: conferir,
  extrair_tipo: extrairTipo,
  extrair_dados: extrairDados,
  para_inteiro: (texto) => String(paraInteiro(texto)),
  de_inteiro: (n) => deInteiro(BigInt(n)),
  candidatos_correcao: candidatosCorrecao,
  gerar: (tipo, chave, sorteio) => gerar(tipo, chave, Uint8Array.from(Buffer.from(sorteio, 'hex'))),
  sortear_tipo: async (classe, usados, chave) => {
    const avisos = [];
    return [await sortearTipo(classe, usados, chave, (t) => avisos.push(t)), avisos];
  },
  conferir_registro: (registro) => conferirRegistro(registro).map((p) => p.erro),
  tipos_sorteaveis: tiposSorteaveis,
};

const partes = [];
for await (const parte of process.stdin) partes.push(parte);
const respostas = {};
for (const [operacao, casos] of Object.entries(JSON.parse(Buffer.concat(partes).toString('utf8')))) {
  respostas[operacao] = [];
  for (const args of casos) {
    try {
      respostas[operacao].push(await OPERACOES[operacao](...args));
    } catch (erro) {
      if (!(erro instanceof RangeError)) throw erro; // recusa da entrada é RangeError; o resto é defeito
      respostas[operacao].push('ERRO');
    }
  }
}
process.stdout.write(JSON.stringify(respostas));
