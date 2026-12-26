// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Tipos TypeScript de lnln.mjs. Copie os dois arquivos juntos, para a mesma pasta.

export type Erro = 'TAMANHO_INVALIDO' | 'FORMATO_INVALIDO' | 'VERIFICADOR_INVALIDO';
export type Aviso = 'TIPO_DIFERENTE';

/** Resultado de validar(). Conferir `valido` separa os dois casos. */
export type ResultadoValidacao =
  | { valido: true; erro: null; canonico: string; aviso: Aviso | null }
  | { valido: false; erro: Erro; canonico: ''; aviso: null };

export interface ItemRegistro {
  classe: string;
  tipo: string;
  reservado?: true;
  compartilhado?: true;
  anteriores?: string[];
  hifen?: boolean;
}

/** Conteúdo do tipos.json. Ao ler o arquivo, confira com conferirRegistro(): o tipo não valida o conteúdo. */
export interface Registro {
  versao: string;
  hifen?: boolean;
  tipos: ItemRegistro[];
}

export type ErroRegistro =
  | 'ESTRUTURA_INVALIDA' | 'CLASSE_INVALIDA' | 'CLASSE_DUPLICADA'
  | 'TIPO_INVALIDO' | 'TIPO_DUPLICADO' | 'TIPO_RESERVADO';

export interface ProblemaRegistro {
  erro: ErroRegistro;
  detalhe: string;
}

export const VERSAO: '1.0.2';
export const LETRAS: string;
export const DIGITOS: string;
export const MASCARA: string;
export const CLASSES: string;
export const PESOS: readonly number[];
export const MODULO: 233;
export const TIPOS_RESERVADOS: readonly string[];
export const REGEX_CANONICA: RegExp;
export const ERROS: Readonly<{ [E in Erro]: E }>;
export const TIPO_DIFERENTE: Aviso;

export function normalizar(valor: string | null | undefined): string;
export function formatar(valor: string | null | undefined, hifen?: boolean): string;
export function valorCaractere(ch: string): number;
export function calcularVerificador(dados14: string): string;
export function montar(dados14: string): string;
export function extrairDados(valor: string): string;
export function extrairTipo(valor: string): string;
export function validar(valor: string | null | undefined, tipoEsperado?: string | Iterable<string> | null): ResultadoValidacao;
export function novaChave(): string;
/** Só no servidor. Rejeita se a chave ou o tipo forem inválidos. `sorteio` (16 bytes) existe para testes. */
export function gerar(tipo: string, chave: string | undefined, sorteio?: Uint8Array): Promise<string>;
export function paraInteiro(valor: string): bigint;
export function deInteiro(n: bigint): string;
export function conferirRegistro(registro: unknown): ProblemaRegistro[];
export function exibir(valor: string, registro: Registro, classe?: string | null): string;
export function tiposSorteaveis(): string[];
export function tipoDaClasse(registro: Registro, classe: string): string;
export function usaTabelaUnica(registro: Registro, classe: string): boolean;
/** gravar() devolve false quando a restrição de unicidade recusar, com a transação desfeita. */
export function emitir(
  registro: Registro,
  classe: string,
  chave: string | undefined,
  gravar: (codigo: string, naTabelaUnica: boolean) => boolean | Promise<boolean>,
  tentativas?: number,
): Promise<string>;
export function sortearTipo(
  classe: string,
  usados: Iterable<string>,
  chave: string | undefined,
  aoColidir?: (tipo: string) => void,
): Promise<string>;
export function candidatosCorrecao(valor: string | null | undefined): string[];
