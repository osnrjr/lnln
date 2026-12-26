#!/usr/bin/env node
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
/**
 * Registro de tipos do LNLN 1.0.2: decide e guarda qual tipo (par LN) identifica cada classe/objeto.
 *
 * Só para Node, em desenvolvimento: lê e grava arquivos. O navegador usa apenas lnln.mjs. As regras e o formato do
 * arquivo são os mesmos de ../python/registro.py. Cada projeto usa o motor da sua linguagem.
 *
 * O tipo é sorteado a partir da chave do projeto (LNLN_CHAVE, no .env) e do nome da classe. Depois de atribuído, vale o
 * que está no arquivo: trocar ou perder a chave não muda nenhum tipo existente.
 *
 * Linha de comando (a opção --env lê a chave de um arquivo .env):
 *     node registro.mjs chave                                      cria uma chave para o .env
 *     node registro.mjs novo tipos.json                            começa o registro de um projeto novo
 *     node registro.mjs registrar tipos.json pedido cliente --env .env
 *     node registro.mjs registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
 *     node registro.mjs hifen tipos.json nao                       exibição geral: sim ou nao
 *     node registro.mjs hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
 *     node registro.mjs refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
 *     node registro.mjs conferir tipos.json                        sai com erro se houver conflito
 *     node registro.mjs listar tipos.json
 *
 * Sem dependências. Especificação: ../../LNLN.md, seção 5.
 */
import { closeSync, existsSync, openSync, readFileSync, realpathSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { setTimeout as esperar } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import {
  TIPOS_RESERVADOS, VERSAO, conferirRegistro, emitir, exibir, extrairTipo, gerar, normalizar, novaChave, sortearTipo,
  tipoDaClasse, usaTabelaUnica, validar,
} from './lnln.mjs';

export class RegistroInvalido extends Error {
  constructor(problemas) {
    super(problemas.map((p) => `${p.erro}: ${p.detalhe}`).join('; '));
    this.name = 'RegistroInvalido';
    this.problemas = problemas;
  }
}

/** O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando. */
export class RegistroAusente extends Error {
  constructor(caminho) {
    super(`Registro não encontrado: ${caminho}. Recupere-o do git ou de um backup. Se ele não existe mais, `
      + 'refaça-o pelos códigos já gravados (refazer). Se o projeto está começando agora, crie um (novo).');
    this.name = 'RegistroAusente';
  }
}

const tiposDoItem = (item) => [item.tipo, ...(item.anteriores ?? [])];

/** JSON numa linha, com espaço depois de ":" e ",": o mesmo texto que a ferramenta em Python grava. */
function emLinha(valor) {
  if (Array.isArray(valor)) return `[${valor.map(emLinha).join(', ')}]`;
  if (valor === null || typeof valor !== 'object') return JSON.stringify(valor);
  return `{${Object.entries(valor).map(([k, v]) => `${JSON.stringify(k)}: ${emLinha(v)}`).join(', ')}}`;
}

/** Registro aberto de um arquivo JSON. Recusa abrir ou gravar um registro com conflito. */
export class Registro {
  static ESPERA_TRAVA = 10_000; // milissegundos

  static #estreando = false;

  #caminho;
  #chave;
  #avisar;
  #dados;

  /** Sem `chave`, usa LNLN_CHAVE do ambiente. `avisar(texto)` recebe os avisos de tipo já ocupado. */
  constructor(caminho, chave, avisar = console.warn) {
    this.#caminho = String(caminho);
    this.#chave = chave ?? process.env.LNLN_CHAVE;
    this.#avisar = avisar;
    if (!Registro.#estreando) this.#ler();
  }

  /** Registro vazio de um projeto que está começando. Recusa se o arquivo já existir. */
  static criar(caminho, chave, avisar) {
    return Registro.#estrear(caminho, chave, avisar, []);
  }

  /**
   * Refaz um registro perdido a partir dos códigos já gravados: pares [classe, código]. Basta um código, ou só os 2
   * primeiros caracteres, de cada tipo que aparece em cada tabela. Não usa a chave.
   *
   * Duas situações dependem do programador; sem a decisão, nada é gravado:
   * - classe com mais de um tipo: `atuais` ({ classe: tipo }) diz qual segue em uso; os outros continuam ocupados por ela;
   * - tipo sorteável em mais de uma classe: com `compartilhar`, elas passam a usar a tabela única.
   */
  static async refazer(caminho, codigos, { atuais = {}, compartilhar = false, chave, avisar } = {}) {
    const escolhidos = new Map(Object.entries(atuais));
    const porClasse = new Map();
    const classesDoTipo = new Map();
    const juntar = (mapa, k, v) => mapa.set(k, (mapa.get(k) ?? new Set()).add(v));
    for (const [classe, valor] of codigos) {
      const codigo = normalizar(valor);
      const r = codigo.length === 2 ? null : validar(codigo);
      if (r && !r.valido) throw new RangeError(`Código inválido em ${classe}: '${valor}' (${r.erro}).`);
      juntar(porClasse, classe, codigo.slice(0, 2));
      juntar(classesDoTipo, codigo.slice(0, 2), classe);
    }
    const repetidos = [...classesDoTipo].filter(([t, c]) => c.size > 1 && !TIPOS_RESERVADOS.includes(t));
    const duvidas = [
      ...[...porClasse].filter(([c, t]) => t.size > 1 && !escolhidos.has(c)).map(([c, t]) => `${c} tem os tipos ${[...t].join(', ')}: escolha o atual`),
      ...[...escolhidos].filter(([c, t]) => !porClasse.get(c)?.has(t)).map(([c, t]) => `${t} não é um tipo de ${c}`),
      ...(compartilhar ? [] : repetidos.map(([t, c]) => `${t} está em ${[...c].join(', ')}: confirme o compartilhamento`)),
    ];
    if (duvidas.length) throw new RangeError(`Falta decidir. ${duvidas.join('; ')}.`);
    const dividem = new Set(repetidos.flatMap(([, c]) => [...c]));
    const itens = [...porClasse].map(([classe, tipos]) => {
      const tipo = escolhidos.get(classe) ?? [...tipos][0];
      const anteriores = [...tipos].filter((t) => t !== tipo);
      return {
        classe,
        tipo,
        ...(TIPOS_RESERVADOS.includes(tipo) && { reservado: true }),
        ...(dividem.has(classe) && { compartilhado: true }),
        ...(anteriores.length > 0 && { anteriores }),
      };
    });
    return Registro.#estrear(caminho, chave, avisar, itens);
  }

  static async #estrear(caminho, chave, avisar, itens) {
    Registro.#estreando = true; // o arquivo ainda não existe; nada é esperado entre estas linhas
    const novo = new Registro(caminho, chave, avisar);
    Registro.#estreando = false;
    await novo.#comTrava(() => {
      if (existsSync(novo.#caminho)) throw new Error(`${novo.#caminho} já existe. Nada foi alterado.`);
      novo.#gravar(itens, true);
    });
    return novo;
  }

  #ler() {
    let texto;
    try {
      texto = readFileSync(this.#caminho, 'utf8');
    } catch (erro) {
      throw erro.code === 'ENOENT' ? new RegistroAusente(this.#caminho) : erro;
    }
    this.#aceitar(JSON.parse(texto));
  }

  /** Só um processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira. */
  async #comTrava(acao) {
    const trava = `${this.#caminho}.trava`;
    const limite = performance.now() + Registro.ESPERA_TRAVA;
    for (;;) {
      try {
        closeSync(openSync(trava, 'wx'));
        break;
      } catch (erro) {
        // No Windows, um arquivo que outro processo está acabando de apagar dá EPERM, e não EEXIST.
        if (erro.code !== 'EEXIST' && !(process.platform === 'win32' && erro.code === 'EPERM')) throw erro;
        if (performance.now() > limite) {
          throw new Error(`Outro processo está registrando tipos. Se não houver nenhum, apague ${trava}.`, { cause: erro });
        }
      }
      await esperar(50);
    }
    try {
      return await acao();
    } finally {
      unlinkSync(trava);
    }
  }

  #aceitar(dados) {
    const problemas = conferirRegistro(dados);
    if (problemas.length) throw new RegistroInvalido(problemas);
    this.#dados = dados;
  }

  #gravar(tipos, hifen) {
    this.#aceitar({ versao: VERSAO, hifen, tipos }); // nada com conflito chega ao arquivo
    const lista = tipos.length ? `[\n${tipos.map((i) => `    ${emLinha(i)}`).join(',\n')}\n  ]` : '[]';
    const provisorio = `${this.#caminho}.novo`;
    writeFileSync(provisorio, `{\n  "versao": "${VERSAO}",\n  "hifen": ${hifen},\n  "tipos": ${lista}\n}\n`);
    renameSync(provisorio, this.#caminho);
  }

  #item(classe) {
    tipoDaClasse(this.#dados, classe); // RangeError se não registrada
    return this.#dados.tipos.find((i) => i.classe === classe);
  }

  // ------------------------------------------------------------ tipos
  /** Tipo atual de cada classe, na ordem do registro. */
  get tipos() {
    return new Map(this.#dados.tipos.map((i) => [i.classe, i.tipo]));
  }

  /** Tipo atual de uma classe registrada; RangeError se ela não estiver no registro. */
  tipo(classe) {
    return tipoDaClasse(this.#dados, classe);
  }

  /** Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe. */
  anteriores(classe) {
    return tiposDoItem(this.#item(classe)).slice(1);
  }

  /** Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca. */
  classes(valor) {
    const tipo = extrairTipo(valor);
    return this.#dados.tipos.filter((i) => tiposDoItem(i).includes(tipo)).map((i) => i.classe);
  }

  /** Verdadeiro se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido). */
  usaTabelaUnica(classe) {
    return usaTabelaUnica(this.#dados, classe);
  }

  /**
   * Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
   *
   * Sem `reservado`, o tipo é sorteado; se o sorteado já tiver dono, avisa e sorteia o próximo. Com `reservado`
   * ('Z6' a 'Z9'), usa esse tipo, que pode já servir a outras classes.
   */
  async registrar(classe, reservado = null) {
    if (reservado !== null && !TIPOS_RESERVADOS.includes(reservado)) {
      throw new RangeError(`${reservado} não é um tipo reservado. Só ${TIPOS_RESERVADOS.join(', ')} podem ser escolhidos.`);
    }
    return this.#comTrava(async () => {
      this.#ler(); // outro processo pode ter gravado desde a abertura
      const atual = this.tipos.get(classe);
      if (atual) {
        if (reservado !== null && reservado !== atual) throw new RangeError(`${classe} já tem o tipo ${atual}, que não pode mudar.`);
        return atual;
      }
      const outras = reservado ? this.classes(reservado) : [];
      if (outras.length) {
        this.#avisar(`Aviso: ${reservado} também é o tipo de ${outras.join(', ')}. A tabela única impede códigos iguais entre elas.`);
      }
      const donos = new Map(this.#dados.tipos.flatMap((i) => tiposDoItem(i).map((t) => [t, i.classe])));
      const tipo = reservado ?? await sortearTipo(classe, donos.keys(), this.#chave, (t) => {
        this.#avisar(`Aviso: ${t} já pertence a ${donos.get(t)}. Sorteando o próximo tipo para ${classe}.`);
      });
      this.#gravar([...this.#dados.tipos, { classe, tipo, ...(reservado && { reservado: true }) }], this.mostraHifen());
      return tipo;
    });
  }

  // ------------------------------------------------------------ códigos
  async gerar(classe) {
    return gerar(this.tipo(classe), this.#chave);
  }

  /** Gera e grava um código, sorteando outro se o banco recusar por repetição. Ver emitir() em lnln.mjs. */
  async emitir(classe, gravar, tentativas = 5) {
    return emitir(this.#dados, classe, this.#chave, gravar, tentativas);
  }

  /** Valida a estrutura. Se o tipo não for da classe (ou, sem classe, de nenhuma), só avisa. */
  validar(valor, classe = null) {
    const itens = classe === null ? this.#dados.tipos : [this.#item(classe)];
    return validar(valor, itens.flatMap(tiposDoItem));
  }

  // ------------------------------------------------------------ exibição
  /**
   * Exibição com ou sem hífen: sem `classe`, muda o padrão geral; com `classe`, só o dela (null volta a seguir o
   * geral). Pode mudar a qualquer momento, porque não altera nenhum código gravado.
   */
  async definirHifen(hifen, classe = null) {
    if (typeof hifen !== 'boolean' && !(hifen === null && classe !== null)) {
      throw new RangeError('Use true ou false; null só para uma classe voltar a seguir o geral.');
    }
    await this.#comTrava(() => {
      this.#ler();
      if (classe === null) {
        this.#gravar(this.#dados.tipos, hifen);
        return;
      }
      const alvo = this.#item(classe);
      const { hifen: _, ...sem } = alvo;
      this.#gravar(this.#dados.tipos.map((i) => (i !== alvo ? i : { ...sem, ...(hifen !== null && { hifen }) })), this.mostraHifen());
    });
  }

  /** O que vale para a classe: a configuração dela ou, se não houver, a geral. */
  mostraHifen(classe = null) {
    return this.#dados.tipos.find((i) => i.classe === classe)?.hifen ?? this.#dados.hifen ?? true;
  }

  /**
   * Código como deve aparecer na tela. Sem `classe`, ela é deduzida do tipo; num tipo com várias classes não há como
   * deduzir, e vale a configuração geral.
   */
  exibir(valor, classe = null) {
    return exibir(valor, this.#dados, classe);
  }
}

// ---------------------------------------------------------------- linha de comando
class UsoIncorreto extends Error {}

function chaveDoEnv(caminho) {
  if (caminho === undefined) return undefined;
  for (const linha of readFileSync(caminho, 'utf8').split(/\r?\n/)) {
    const m = /^(?:export )?\s*LNLN_CHAVE\s*=(.*)$/.exec(linha);
    if (m) return m[1].trim().replace(/^['"]+|['"]+$/g, '');
  }
  return '';
}

function lerCodigos(origem) {
  const linhas = readFileSync(origem === '-' ? 0 : origem, 'utf8').split(/\r?\n/).filter(Boolean)
    .map((linha) => linha.split(',').map((campo) => campo.trim().replace(/^"(.*)"$/, '$1')));
  const ruim = linhas.findIndex((linha) => linha.length !== 2);
  if (ruim >= 0) throw new RangeError(`${origem}, linha ${ruim + 1}: esperado "classe,código".`);
  if (!linhas.length) throw new RangeError(`${origem} está vazio: não há códigos para refazer o registro.`);
  return linhas;
}

function paresAtuais(textos = []) {
  return Object.fromEntries(textos.map((texto) => {
    const [, classe, tipo] = /^([^=]*)=(.*)$/.exec(texto) ?? [];
    if (tipo === undefined) throw new UsoIncorreto('--atual: use classe=tipo, por exemplo pedido=Q9');
    return [classe, tipo];
  }));
}

function descrever(registro, classe) {
  const antes = registro.anteriores(classe);
  const notas = [
    ...(TIPOS_RESERVADOS.includes(registro.tipo(classe)) ? ['reservado'] : []),
    ...(registro.usaTabelaUnica(classe) ? ['tabela única'] : []),
    ...(antes.length ? [`antes: ${antes.join(', ')}`] : []),
  ];
  return [registro.tipo(classe), classe, ...(notas.length ? [`(${notas.join('; ')})`] : []),
    registro.mostraHifen(classe) ? 'com hífen' : 'sem hífen'].join(' ');
}

const COMANDOS = { // opções aceitas, mínimo e máximo de argumentos
  chave: [[], 0, 0],
  novo: [[], 1, 1],
  registrar: [['env', 'reservado'], 2, Infinity],
  refazer: [['atual', 'compartilhar'], 2, 2],
  hifen: [[], 2, Infinity],
  conferir: [[], 1, 1],
  listar: [[], 1, 1],
};
const OPCOES = {
  env: { type: 'string' },
  reservado: { type: 'string' },
  atual: { type: 'string', multiple: true },
  compartilhar: { type: 'boolean' },
};

async function executar(argv, escrever) {
  const [acao, ...resto] = argv;
  if (!Object.hasOwn(COMANDOS, acao ?? '')) throw new UsoIncorreto(`Uso: node registro.mjs ${Object.keys(COMANDOS).join('|')} ... (veja o começo do arquivo)`);
  const [aceitas, minimo, maximo] = COMANDOS[acao];
  const { values: opcoes, positionals: args } = parseArgs({
    args: resto, allowPositionals: true, options: Object.fromEntries(aceitas.map((o) => [o, OPCOES[o]])),
  });
  if (args.length < minimo || args.length > maximo) throw new UsoIncorreto(`${acao}: quantidade de argumentos incorreta (veja o começo do arquivo)`);
  const [arquivo, ...valores] = args;
  if (acao === 'chave') {
    escrever(`LNLN_CHAVE=${novaChave()}`);
    return;
  }
  if (acao === 'novo') {
    await Registro.criar(arquivo);
    escrever(`Registro novo: ${arquivo}. Versione este arquivo junto com o código.`);
    return;
  }
  const registro = acao === 'refazer'
    ? await Registro.refazer(arquivo, lerCodigos(valores[0]), { atuais: paresAtuais(opcoes.atual), compartilhar: opcoes.compartilhar })
    : new Registro(arquivo, chaveDoEnv(opcoes.env));
  if (acao === 'registrar') {
    if (opcoes.reservado && valores.length > 1) throw new RangeError('Com --reservado, informe uma classe por vez.');
    for (const classe of valores) await registro.registrar(classe, opcoes.reservado);
  }
  if (acao === 'hifen') {
    const [valor, ...classes] = valores;
    const escolhas = { sim: true, nao: false, geral: null };
    if (!Object.hasOwn(escolhas, valor)) throw new UsoIncorreto('hifen: use sim, nao ou geral');
    for (const classe of classes.length ? classes : [null]) await registro.definirHifen(escolhas[valor], classe);
  }
  const classes = [...registro.tipos.keys()];
  if (acao === 'conferir') {
    const unica = classes.filter((c) => registro.usaTabelaUnica(c));
    const sorteados = new Set(classes.flatMap((c) => [registro.tipo(c), ...registro.anteriores(c)]).filter((t) => !TIPOS_RESERVADOS.includes(t)));
    escrever(`Registro íntegro: ${sorteados.size} de 230 tipos sorteáveis em uso; classes que usam a tabela única: ${unica.join(', ') || 'nenhuma'}.`);
    return;
  }
  for (const classe of classes) escrever(descrever(registro, classe));
}

/** Código de saída: 0 certo, 1 recusado, 2 comando escrito errado. */
export async function main(argv, escrever = console.log, escreverErro = console.error) {
  try {
    await executar(argv, escrever);
    return 0;
  } catch (erro) {
    const uso = erro instanceof UsoIncorreto || erro.code?.startsWith('ERR_PARSE_ARGS');
    if (erro instanceof TypeError && !uso) throw erro; // defeito do programa, e não do uso
    escreverErro(`Erro: ${erro.message}`);
    return uso ? 2 : 1;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  process.exitCode = await main(process.argv.slice(2));
}
