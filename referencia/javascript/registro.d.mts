// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// Tipos TypeScript de registro.mjs (só Node).
import type { ProblemaRegistro, ResultadoValidacao } from './lnln.mjs';

export type TipoReservado = 'Z6' | 'Z7' | 'Z8' | 'Z9';

export class RegistroInvalido extends Error {
  constructor(problemas: ProblemaRegistro[]);
  readonly problemas: ProblemaRegistro[];
}

export class RegistroAusente extends Error {
  constructor(caminho: string);
}

export interface OpcoesRefazer {
  atuais?: Record<string, string>;
  compartilhar?: boolean;
  chave?: string;
  avisar?: (texto: string) => void;
}

export class Registro {
  static ESPERA_TRAVA: number;
  static criar(caminho: string, chave?: string, avisar?: (texto: string) => void): Promise<Registro>;
  static refazer(caminho: string, codigos: Iterable<readonly [classe: string, codigo: string]>, opcoes?: OpcoesRefazer): Promise<Registro>;
  constructor(caminho: string, chave?: string, avisar?: (texto: string) => void);
  get tipos(): Map<string, string>;
  tipo(classe: string): string;
  anteriores(classe: string): string[];
  classes(valor: string): string[];
  usaTabelaUnica(classe: string): boolean;
  registrar(classe: string, reservado?: TipoReservado | null): Promise<string>;
  gerar(classe: string): Promise<string>;
  emitir(classe: string, gravar: (codigo: string, naTabelaUnica: boolean) => boolean | Promise<boolean>, tentativas?: number): Promise<string>;
  validar(valor: string | null | undefined, classe?: string | null): ResultadoValidacao;
  definirHifen(hifen: boolean): Promise<void>;
  definirHifen(hifen: boolean | null, classe: string): Promise<void>;
  mostraHifen(classe?: string | null): boolean;
  exibir(valor: string, classe?: string | null): string;
}

export function main(argv: string[], escrever?: (texto: string) => void, escreverErro?: (texto: string) => void): Promise<0 | 1 | 2>;
