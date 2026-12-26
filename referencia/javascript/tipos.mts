// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Confere lnln.d.mts com o compilador. Não é executado.  Rodar, nesta pasta:
//   npx -p typescript tsc --noEmit --strict --target es2022 --module nodenext tipos.mts
import {
  ERROS, conferirRegistro, deInteiro, emitir, exibir, gerar, paraInteiro, validar,
  type Erro, type Registro,
} from './lnln.mjs';
import { Registro as Registro2 } from './registro.mjs';

const r = validar('Q9N5-S3F4-V6F3-Z3K5', ['Q9', 'A2']);
if (r.valido) {
  const canonico: string = r.canonico;
  const semErro: null = r.erro;
  void [canonico, semErro];
} else {
  const erro: Erro = r.erro;
  const semAviso: null = r.aviso;
  void [erro, semAviso];
}
const literal: 'TAMANHO_INVALIDO' = ERROS.TAMANHO_INVALIDO;

const registro: Registro = { versao: '1.0.2', tipos: [{ classe: 'pedido', tipo: 'Q9', hifen: false }] };
const texto: string = exibir('Q9N5S3F4V6F3Z3K5', registro, 'pedido');
const inteiro: bigint = paraInteiro('Q9N5S3F4V6F3Z3K5');
const chave: string | undefined = undefined;       // como process.env.LNLN_CHAVE
const promessas: Promise<string>[] = [
  gerar('Q9', chave),
  emitir(registro, 'pedido', chave, () => true),
  emitir(registro, 'pedido', chave, async () => false, 3),
];
const problemas: string[] = conferirRegistro(JSON.parse('{}')).map((p) => p.erro);
void [literal, texto, deInteiro(inteiro), promessas, problemas];

// O que o compilador deve recusar:
// @ts-expect-error a forma compacta é bigint, e não number
deInteiro(5);
// @ts-expect-error gerar() devolve uma promessa: falta await
const semAwait: string = gerar('Q9', chave);
// @ts-expect-error a marca de reservado é true ou ausente
const errado: Registro = { versao: '1.0.2', tipos: [{ classe: 'pedido', tipo: 'Z9', reservado: false }] };
// @ts-expect-error gravar() precisa dizer se gravou
emitir(registro, 'pedido', chave, () => {});
void [semAwait, errado];

const reg: Registro2 = await Registro2.criar('tipos.json');
const sorteado: string = await reg.registrar('pedido');
await reg.registrar('sistema', 'Z9');
await reg.definirHifen(null, 'pedido');
void [sorteado, reg.tipos.get('pedido'), await Registro2.refazer('t.json', [['pedido', 'Q9']], { atuais: { pedido: 'Q9' } })];
// @ts-expect-error só os reservados podem ser escolhidos
await reg.registrar('outra', 'A1');
// @ts-expect-error o padrão geral precisa ser com ou sem hífen
await reg.definirHifen(null);
