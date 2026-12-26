// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
/**
 * LNLN 1.0.2: identificador interno legível por humanos (implementação de referência, ES2020).
 *
 * Formato canônico de 16 caracteres, exibido como LNLN-LNLN-LNLN-LNLN
 * (L = letra A–Z maiúscula; N = número 1–9, sem o 0 para não confundir com O).
 *   posições 1–2: tipo da classe/objeto (A1–Z5 por sorteio; Z6–Z9 reservados, só por escolha do programador)
 *   posições 3–4: par verificador = resto módulo 233 da soma ponderada dos outros 14
 *   posições 5–16: sorteadas a partir da chave do projeto (LNLN_CHAVE, no .env)
 *
 * A chave só faz projetos diferentes terem tipos diferentes. NÃO é uma chave de segurança.
 * Validar não a exige e pode rodar no navegador. Gerar e sortear tipo são tarefas do servidor.
 *
 * Sem dependências. Roda no Node 20+ e, para validar, no navegador. Especificação: ../../LNLN.md
 */

export const VERSAO = '1.0.2';
export const LETRAS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
export const DIGITOS = '123456789';
export const MASCARA = 'LNLN-LNLN-LNLN-LNLN';
export const CLASSES = 'LN'.repeat(8);
/** Pesos normativos (posições 1–2 e 5–16). Nunca mudam. */
export const PESOS = Object.freeze([46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202]);
export const MODULO = 233;
/** Nunca saem no sorteio de tipos: só são usados quando o programador escolhe. */
export const TIPOS_RESERVADOS = Object.freeze(['Z6', 'Z7', 'Z8', 'Z9']);
const SORTEAVEIS = 234 - TIPOS_RESERVADOS.length; // A1–Z5
export const REGEX_CANONICA = /^(?:[A-Z][1-9]){8}$/;
const REGEX_CLASSE = /^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*$/;
const POR_TIPO = 234n ** 6n;

export const ERROS = Object.freeze({
  TAMANHO_INVALIDO: 'TAMANHO_INVALIDO',
  FORMATO_INVALIDO: 'FORMATO_INVALIDO',
  VERIFICADOR_INVALIDO: 'VERIFICADOR_INVALIDO',
});

/** Aviso de validar(): código válido, mas de um tipo que não era o esperado. */
export const TIPO_DIFERENTE = 'TIPO_DIFERENTE';

/**
 * Somente A–Z/0–9, em maiúsculas (remove hífens, espaços e qualquer outro caractere). A remoção vem antes:
 * toUpperCase() transformaria caracteres de fora do ASCII em letras (ſ em S, ß em SS).
 */
export function normalizar(valor) {
  return valor == null ? '' : String(valor).replace(/[^A-Za-z0-9]/g, '').toUpperCase();
}

/** Forma de exibição, com hífens (4-4-4-4) ou sem. Só para mostrar: grave sempre a forma canônica. */
export function formatar(valor, hifen = true) {
  const c = normalizar(valor);
  return hifen && c.length === 16 ? c.match(/.{4}/g).join('-') : c;
}

/** A=1 … Z=26; '1'..'9' = 1..9. */
export function valorCaractere(ch) {
  const code = ch.charCodeAt(0);
  if (code >= 65 && code <= 90) return code - 64;
  if (code >= 49 && code <= 57) return code - 48;
  throw new RangeError(`Caractere fora do alfabeto LNLN: ${ch}`);
}

/** Par verificador (letra + número) dos 14 caracteres de dados (posições 1–2 e 5–16). */
export function calcularVerificador(dados14) {
  if (dados14.length !== 14) throw new RangeError('São necessários 14 caracteres de dados.');
  let soma = 0;
  for (let i = 0; i < 14; i++) soma += PESOS[i] * valorCaractere(dados14[i]);
  return par(soma % MODULO);
}

/** Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9). */
function par(indice) {
  return LETRAS[Math.floor(indice / 9)] + DIGITOS[indice % 9];
}

/** Escreve n (BigInt) em base 234, com um par LN por algarismo. */
function pares(n, quantos) {
  let saida = '';
  for (let i = 0; i < quantos; i++) {
    saida = par(Number(n % 234n)) + saida;
    n /= 234n;
  }
  return saida;
}

export function montar(dados14) {
  return dados14.slice(0, 2) + calcularVerificador(dados14) + dados14.slice(2);
}

/** Os 14 caracteres de dados (o identificador sem as posições 3 e 4). */
export function extrairDados(valor) {
  const c = normalizar(valor);
  if (c.length !== 16) throw new RangeError('O identificador canônico tem 16 caracteres.');
  return c.slice(0, 2) + c.slice(4);
}

/** Tipo da entidade (posições 1 e 2). */
export function extrairTipo(valor) {
  return normalizar(valor).slice(0, 2);
}

function conferirTipo(tipo) {
  if (typeof tipo !== 'string' || !/^[A-Z][1-9]$/.test(tipo)) {
    throw new RangeError(`Tipo inválido: ${tipo}. Use uma letra A–Z e um número 1–9 (ex.: R1).`);
  }
  return tipo;
}

/**
 * { valido, erro, canonico, aviso }, com os erros na ordem normativa. O tipo não invalida: se for outro que não
 * o esperado, o código continua válido e aviso é TIPO_DIFERENTE. Quem decide é a busca na tabela da classe.
 * tipoEsperado aceita um tipo ('R1') ou uma lista (por exemplo, o registro de tipos do sistema).
 */
export function validar(valor, tipoEsperado = null) {
  const falha = (erro) => ({ valido: false, erro, canonico: '', aviso: null });
  const c = normalizar(valor);
  if (c.length !== 16) return falha(ERROS.TAMANHO_INVALIDO);
  if (!REGEX_CANONICA.test(c)) return falha(ERROS.FORMATO_INVALIDO);
  const tipo = c.slice(0, 2);
  if (c.slice(2, 4) !== calcularVerificador(tipo + c.slice(4))) return falha(ERROS.VERIFICADOR_INVALIDO);
  let aviso = null;
  if (tipoEsperado !== null) {
    const esperados = typeof tipoEsperado === 'string' ? [tipoEsperado] : [...tipoEsperado];
    if (!esperados.map(conferirTipo).includes(tipo)) aviso = TIPO_DIFERENTE;
  }
  return { valido: true, erro: null, canonico: c, aviso };
}

const hex = (bytes) => Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');

/** Chave nova para o .env do projeto: 32 bytes sorteados, em 64 dígitos hexadecimais. */
export function novaChave() {
  return hex(globalThis.crypto.getRandomValues(new Uint8Array(32)));
}

/** Inteiro de 256 bits: HMAC-SHA256 da chave sobre 'LNLN-1.0.2|uso|contexto|complemento'. */
async function derivar(chave, uso, contexto, complemento) {
  if (typeof chave !== 'string' || !/^[0-9a-fA-F]{64}$/.test(chave)) {
    throw new RangeError('Defina LNLN_CHAVE com 64 dígitos hexadecimais.');
  }
  const { subtle } = globalThis.crypto;
  const bytes = Uint8Array.from(chave.match(/../g), (h) => parseInt(h, 16));
  const segredo = await subtle.importKey('raw', bytes, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mensagem = new TextEncoder().encode(`LNLN-${VERSAO}|${uso}|${contexto}|${complemento}`);
  return BigInt(`0x${hex(new Uint8Array(await subtle.sign('HMAC', segredo, mensagem)))}`);
}

/**
 * Gera um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados.
 * A unicidade é responsabilidade do armazenamento (restrição única + nova tentativa em caso de
 * colisão). `sorteio` existe para testes.
 */
export async function gerar(tipo, chave, sorteio = globalThis.crypto.getRandomValues(new Uint8Array(16))) {
  conferirTipo(tipo);
  if (sorteio.length !== 16) throw new RangeError('O sorteio tem 16 bytes.');
  return montar(tipo + pares(await derivar(chave, 'id', tipo, hex(sorteio)) % POR_TIPO, 6));
}

/** Forma compacta para o banco (BigInt de até 56 bits, sem o verificador). Recusa identificador inválido. */
export function paraInteiro(valor) {
  const r = validar(valor);
  if (!r.valido) throw new RangeError(`Identificador inválido: ${r.erro}.`);
  return extrairDados(r.canonico).match(/../g)
    .reduce((n, p) => n * 234n + BigInt(LETRAS.indexOf(p[0]) * 9 + DIGITOS.indexOf(p[1])), 0n);
}

/** Identificador canônico a partir da forma compacta (BigInt). */
export function deInteiro(n) {
  if (n < 0n || n >= 234n * POR_TIPO) throw new RangeError('Inteiro fora do intervalo do LNLN.');
  return montar(pares(n, 7));
}

const tiposDoItem = (item) => [item.tipo, ...(item.anteriores ?? [])];

function itemBemFormado(item) {
  if (!item || typeof item !== 'object' || typeof item.classe !== 'string' || typeof item.tipo !== 'string') return false;
  if (Object.keys(item).some((k) => !['classe', 'tipo', 'reservado', 'compartilhado', 'anteriores', 'hifen'].includes(k))) return false;
  if ('hifen' in item && typeof item.hifen !== 'boolean') return false;
  if (['reservado', 'compartilhado'].some((k) => k in item && item[k] !== true)) return false;
  if (!('anteriores' in item)) return true;
  const antes = item.anteriores; // lista não vazia, sem repetir nem incluir o tipo atual
  return Array.isArray(antes) && antes.length > 0 && antes.every((t) => typeof t === 'string')
    && new Set([item.tipo, ...antes]).size === antes.length + 1;
}

/**
 * Problemas do registro de tipos, na ordem em que aparecem: [{ erro, detalhe }]. Vazio = íntegro.
 * O registro é { versao: '1.0.2', hifen?, tipos: [{ classe, tipo, hifen? }, …] }; um tipo de Z6 a Z9 leva também reservado: true
 * e pode servir a várias classes. Um tipo sorteado só se repete se todas elas tiverem compartilhado: true.
 * anteriores: [tipos] guarda os tipos que a classe já teve.
 */
export function conferirRegistro(registro) {
  const hifenOk = (o) => !('hifen' in o) || typeof o.hifen === 'boolean';
  if (registro?.versao !== VERSAO || !Array.isArray(registro.tipos) || !hifenOk(registro)
      || Object.keys(registro).some((k) => !['versao', 'hifen', 'tipos'].includes(k))) {
    return [{ erro: 'ESTRUTURA_INVALIDA', detalhe: `esperado { versao: '${VERSAO}', tipos: [...] } e, se quiser, hifen: true ou false` }];
  }
  const problemas = [];
  const porClasse = new Map();
  const donos = new Map();
  const anotar = (erro, detalhe) => problemas.push({ erro, detalhe });
  registro.tipos.forEach((item, i) => {
    if (!itemBemFormado(item)) {
      anotar('ESTRUTURA_INVALIDA', `item ${i + 1}`);
      return;
    }
    const { classe, tipo } = item;
    const compartilha = item.compartilhado === true;
    if (!REGEX_CLASSE.test(classe)) anotar('CLASSE_INVALIDA', classe);
    if (porClasse.has(classe)) anotar('CLASSE_DUPLICADA', `${classe} aparece com ${porClasse.get(classe)} e ${tipo}`);
    else porClasse.set(classe, tipo);
    if (/^[A-Z][1-9]$/.test(tipo) && TIPOS_RESERVADOS.includes(tipo) !== (item.reservado === true)) {
      anotar('TIPO_RESERVADO', `${classe} usa ${tipo} ${item.reservado ? 'com' : 'sem'} a marca de reservado`);
    }
    for (const t of tiposDoItem(item)) {
      if (!/^[A-Z][1-9]$/.test(t)) anotar('TIPO_INVALIDO', `${classe} usa ${t}`);
      if (!donos.has(t)) donos.set(t, { classe, compartilha });
      const dono = donos.get(t);
      if (dono.classe !== classe && !TIPOS_RESERVADOS.includes(t) && !(compartilha && dono.compartilha)) {
        anotar('TIPO_DUPLICADO', `${t} pertence a ${dono.classe} e a ${classe}`);
      }
    }
  });
  return problemas;
}

/**
 * Código como deve aparecer na página. Vale o campo hifen da classe; sem ele, o geral do registro; sem
 * nenhum, com hífen. Sem `classe`, ela é deduzida do tipo quando ele tem uma classe só.
 */
export function exibir(valor, registro, classe = null) {
  const tipo = extrairTipo(valor);
  const itens = registro.tipos.filter((i) => (classe === null ? tiposDoItem(i).includes(tipo) : i.classe === classe));
  return formatar(valor, (itens.length === 1 ? itens[0].hifen : undefined) ?? registro.hifen ?? true);
}

function itemDaClasse(registro, classe) {
  const item = registro.tipos.find((i) => i.classe === classe);
  if (!item) throw new RangeError(`Classe fora do registro: ${classe}`);
  return item;
}

/** Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados. */
export function tiposSorteaveis() {
  return Array.from({ length: SORTEAVEIS }, (_, i) => par(i));
}

/** Tipo atual de uma classe registrada. */
export function tipoDaClasse(registro, classe) {
  return itemDaClasse(registro, classe).tipo;
}

/** Verdadeiro se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido). */
export function usaTabelaUnica(registro, classe) {
  const item = itemDaClasse(registro, classe);
  return item.reservado === true || item.compartilhado === true;
}

/**
 * Gera e grava um código, sorteando outro se o banco recusar. gravar(codigo, naTabelaUnica) deve, numa só
 * transação, inserir na tabela da classe e, se naTabelaUnica, também em lnln_emitido; devolve false (com a
 * transação desfeita) quando a restrição de unicidade recusar. Outros erros do banco devem ser lançados.
 */
export async function emitir(registro, classe, chave, gravar, tentativas = 5) {
  const [problema] = conferirRegistro(registro);
  if (problema) throw new RangeError(`Registro com conflito: ${problema.erro}: ${problema.detalhe}`);
  const [tipo, naTabelaUnica] = [tipoDaClasse(registro, classe), usaTabelaUnica(registro, classe)];
  for (let i = 0; i < tentativas; i++) {
    const codigo = await gerar(tipo, chave);
    if (await gravar(codigo, naTabelaUnica)) return codigo;
  }
  throw new Error(`${tentativas} códigos seguidos de ${classe} já existiam. Verifique o gerador e o banco.`);
}

/**
 * Tipo para uma classe nova (A1–Z5), derivado da chave e do nome da classe. Se o sorteado já tiver dono,
 * chama aoColidir(tipo) e sorteia o próximo. Nunca devolve um tipo reservado.
 */
export async function sortearTipo(classe, usados, chave, aoColidir = () => {}) {
  if (typeof classe !== 'string' || !REGEX_CLASSE.test(classe)) throw new RangeError(`Nome de classe inválido: ${classe}`);
  const ocupados = new Set([...usados].map(conferirTipo).filter((t) => !TIPOS_RESERVADOS.includes(t)));
  if (ocupados.size >= SORTEAVEIS) throw new RangeError(`Registro cheio: os ${SORTEAVEIS} tipos sorteáveis já têm dono. Escolha um reservado (Z6 a Z9).`);
  for (let tentativa = 0; ; tentativa++) {
    const tipo = par(Number(await derivar(chave, 'tipo', classe, String(tentativa)) % BigInt(SORTEAVEIS)));
    if (!ocupados.has(tipo)) return tipo;
    aoColidir(tipo);
  }
}

/** Identificadores válidos a um caractere de distância (para atendimento; confirmar no armazenamento). */
export function candidatosCorrecao(valor) {
  const c = normalizar(valor);
  if (!REGEX_CANONICA.test(c) || validar(c).valido) return [];
  const saida = [];
  for (let i = 0; i < 16; i++) {
    for (const ch of CLASSES[i] === 'L' ? LETRAS : DIGITOS) {
      const candidato = c.slice(0, i) + ch + c.slice(i + 1);
      if (ch !== c[i] && validar(candidato).valido) saida.push(candidato);
    }
  }
  return saida;
}
