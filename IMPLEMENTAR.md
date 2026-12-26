# Como construir o motor em outra linguagem

Este roteiro serve para criar um motor LNLN numa linguagem que ainda não tem um, com ou sem a ajuda de uma LLM (ChatGPT, Claude, Gemini e
outras). As regras estão no [`LNLN.md`](LNLN.md); aqui está só o caminho. Se os dois textos divergirem, vale a especificação.

**Antes de começar, veja se já não existe.** Um motor atende a linguagem inteira, com todos os frameworks dela. A lista está no
[`README.md`](README.md#construir-o-motor-em-outra-linguagem).

## A regra principal

**Uma LLM escreve o motor em minutos, mas quem diz que ele está certo são os testes.** Ela pode produzir um código que parece correto,
passa em alguns casos e erra em outros. Também pode afirmar que testou sem ter testado. Por isso:

- rode você mesmo os comandos de teste e leia o resultado;
- não aceite teste alterado para passar: os casos vêm do `vetores-teste.json` e do `entradas-teste.json`, que ninguém edita;
- leia o código nos pontos que nenhum teste alcança (passo 5).

**Nunca envie a uma LLM a chave de um projeto real.** Para desenvolver, use a `chave_de_teste` do `vetores-teste.json`, que é pública.

## O que o motor tem

| Parte | O que faz | Onde roda |
| :-- | :-- | :-- |
| **Motor** | normaliza, valida, exibe, gera e converte | servidor; no navegador ou no aplicativo, só validar e exibir |
| **Registro de tipos** | as sete operações sobre o `tipos.json` | servidor |
| **Linha de comando** | as mesmas operações, para o programador | máquina de desenvolvimento |
| **Testes** | os da seção 14.2 da especificação | desenvolvimento |
| **Exemplo com Ana e Bruno** | consulta que filtra pelo dono e o teste que prova isso | desenvolvimento |

A última linha é a que ensina a evitar IDOR e BOLA. Um motor perfeito não corrige um sistema que não confere a permissão.

## Passo a passo

### 1. Prepare

- Instale a linguagem e o Python 3, que roda a ferramenta de conferência. Sem ele, leia o `entradas-teste.json` no teste da própria linguagem.
- Verifique se a biblioteca padrão traz: HMAC-SHA256, gerador criptograficamente seguro, inteiros exatos de 64 bits e leitor de JSON que
  mantenha a ordem dos campos.
- Se faltar HMAC ou sorteio seguro, use um pacote conhecido e mantido. **Não escreva a própria criptografia.** Um leitor de JSON pequeno
  pode ser escrito, desde que tenha teste.

### 2. Peça o código

Com uma ferramenta que lê os arquivos e executa comandos, abra a pasta do projeto e use o texto abaixo. Num chat comum, envie também o
`LNLN.md`, o `vetores-teste.json` e um motor pronto de linguagem parecida, e rode os testes você mesmo. Troque os trechos entre `< >`.

```text
Crie o motor LNLN em <linguagem, versão mínima> na pasta referencia/<linguagem>/.

LEIA ANTES
- LNLN.md inteiro. É a única fonte das regras; a seção 14.1 lista os requisitos V1 a R6, e a 14.2, os testes.
- vetores-teste.json: os casos que o motor reproduz.
- entradas-teste.json: o conjunto padrão, com as respostas esperadas. Tem 5 MB: leia só o começo, e use-o inteiro nos testes.
- IMPLEMENTAR.md: o contrato dos programas de comparação e os erros comuns.
- referencia/<linguagem parecida>/: modelo de organização. Escreva no estilo próprio de <linguagem>, sem traduzir linha a linha.

ENTREGUE, NESTA ORDEM
1. Motor: normalizar, formatar, validar, extrair tipo e dados, forma compacta, sugerir correção, criar chave, gerar e sortear tipo.
2. Registro de tipos: as sete operações da seção 5.6, mais gerar, validar, exibir e emitir por classe.
3. Linha de comando do registro e programa de comparação, conforme o contrato do IMPLEMENTAR.md.
4. Testes: leem o vetores-teste.json do próprio arquivo e cobrem os testes próprios da seção 14.2.
5. Exemplo com Ana e Bruno em referencia/exemplo/, com o esquema.sql que já existe, sem framework, e os seis testes da seção 14.2.

REGRAS
- Use só a biblioteca padrão. Se faltar HMAC, sorteio seguro ou acesso ao banco do exemplo, use um pacote conhecido e justifique.
- Não escreva criptografia própria nem use gerador de números comum no lugar do seguro.
- Não altere a especificação, o vetores-teste.json, o entradas-teste.json, o esquema.sql, as ferramentas nem os outros motores.
- Não mude, pule nem afrouxe um teste para ele passar. Se a especificação parecer errada ou ambígua, pare e pergunte.
- A chave nunca aparece em mensagem de erro, registro ou teste, salvo a chave_de_teste, que é pública.
- Compile e guarde pacotes fora da pasta do projeto.

SÓ TERMINE QUANDO
- todos os testes passarem;
- as duas comparações derem 0 diferenças;
- o teste 1 do exemplo falhar numa cópia em que o dono foi retirado da consulta.
Mostre os comandos executados e a saída de cada um. Se não puder executar algo, diga o que ficou sem testar.
```

### 3. Confira com o conjunto padrão

O [`entradas-teste.json`](entradas-teste.json) traz 80.195 entradas e 18 passos do registro, com as respostas esperadas. A lista está no
Apêndice C do [`LNLN.md`](LNLN.md#apêndice-c-o-conjunto-padrão-de-testes), e a ferramenta abaixo faz a conferência:

```bash
cd ferramentas && python3 comparar_motores.py --motor "<comando do programa de comparação>"
```

```bash
cd ferramentas && python3 comparar_motores.py --registro "<comando da linha de comando do registro>"
```

As duas precisam terminar com **0 diferenças**. Se houver alguma, a ferramenta mostra a entrada, a resposta esperada e a que veio. Devolva isso à LLM assim:

```text
A conferência com o entradas-teste.json deu estas diferenças: <cole a saída>.
Explique primeiro a causa, citando a seção da especificação. Depois corrija o motor, e não o teste, e rode de novo todos os testes.
```

### 4. Teste o teste

Numa cópia do exemplo, retire o `AND dono = ?` da consulta certa e rode os testes. O primeiro **deve falhar**. Se passar, ou o teste não
prova nada, ou o programa antigo foi executado: em linguagem compilada, force uma nova compilação.

### 5. Leia o que nenhum teste mostra

| Confira no código | Por quê |
| :-- | :-- |
| O sorteio usa o gerador seguro do sistema | um gerador comum passa em todos os testes e é previsível |
| Validar não pede a chave nem consulta o banco | o motor precisa funcionar no navegador e no aplicativo |
| A nova tentativa acontece só quando a unicidade recusa | repetir em qualquer erro esconde defeitos |
| Toda consulta do exemplo tem o dono, exceto a errada de propósito | é o que evita IDOR |
| Os pacotes usados existem, são conhecidos e estão com a versão fixada | LLMs às vezes inventam nomes de pacotes, e alguém pode publicar algo malicioso com esse nome |

### 6. Registre o resultado

Acrescente a linguagem ao [`README.md`](README.md), com o comando de teste, o resultado, a versão em que testou e o que não testou. O motor está
pronto quando:

1. está completo em `referencia/<linguagem>/`, sem pacote externo ou com ele justificado. O registro pode ficar em arquivo separado, para que o
   navegador ou o aplicativo leve só a validação;
2. o teste lê o `vetores-teste.json`, sem copiar os casos, e reproduz todos;
3. as duas conferências do passo 3 terminam com 0 diferenças;
4. os testes próprios da seção 14.2 da especificação existem e passam;
5. cada um dos 17 requisitos foi provado por teste ou, no V3 e no G2, conferido na leitura do código;
6. o exemplo com Ana e Bruno passa nos seis testes, e falha sem o dono.

## O arquivo de entradas

| Parte do `entradas-teste.json` | Conteúdo |
| :-- | :-- |
| `operacoes` | para cada operação, uma lista de `[argumentos, resposta esperada]` |
| `registro.arquivos_iniciais` | nome e texto dos arquivos que existem na pasta antes do primeiro passo |
| `registro.passos` | `argumentos` da linha de comando, código de `saida`, `texto` da saída padrão e `arquivos` criados ou alterados; os outros ficam como estavam |

Os passos dependem um do outro: são dados em ordem, na mesma pasta.

## Contrato dos programas de comparação

### Programa do motor

Lê da entrada padrão um JSON com `{operação: [argumentos, ...]}` e escreve `{operação: [resposta, ...]}`, em UTF-8 e na mesma ordem. Uma
entrada recusada pelo motor responde `"ERRO"`. Qualquer outra falha deve interromper o programa: é defeito, e não recusa.

| Operação | Argumentos | Resposta |
| :-- | :-- | :-- |
| `normalizar` | texto ou nulo | texto |
| `formatar` | texto ou nulo, com hífen (`true` ou `false`) | texto |
| `validar` | texto ou nulo | `[válido, erro ou nulo, canônico ou "", aviso ou nulo]` |
| `validar_com_tipo` | texto ou nulo, tipo esperado (texto ou lista) | igual a `validar` |
| `extrair_tipo`, `extrair_dados` | texto ou nulo | texto |
| `para_inteiro` | texto ou nulo | inteiro, **escrito como texto** |
| `de_inteiro` | inteiro, escrito como texto | código canônico |
| `candidatos_correcao` | texto ou nulo | lista de códigos, na ordem das posições e dos caracteres |
| `gerar` | tipo, chave, sorteio em hexadecimal | código canônico |
| `sortear_tipo` | classe, lista de tipos ocupados, chave | `[tipo, lista dos tipos em que houve desvio]` |
| `conferir_registro` | conteúdo de um registro | lista com os nomes dos erros, na ordem em que aparecem |
| `tipos_sorteaveis` | nenhum | lista dos 230 tipos, de `A1` a `Z5` |

### Linha de comando do registro

| Comando | Opções |
| :-- | :-- |
| `chave` | |
| `novo <arquivo>` | |
| `registrar <arquivo> <classe>...` | `--env <arquivo .env>`, `--reservado <Z6 a Z9>` |
| `hifen <arquivo> sim\|nao\|geral [classe]...` | |
| `listar <arquivo>` e `conferir <arquivo>` | |
| `refazer <arquivo> <códigos.csv>` | `--atual <classe>=<tipo>`, `--compartilhar` |

O programa sai com `0` se deu certo, `1` se foi recusado e `2` se o comando foi escrito errado. O resultado vai para a saída padrão, e
avisos e erros, para a saída de erros. A comparação exige o mesmo código de saída, o mesmo texto na saída padrão e arquivos **idênticos
byte a byte**; as mensagens de erro podem ter outra redação. O modelo é o [`registro.py`](referencia/python/registro.py).

## Erros comuns

Todos apareceram ou foram evitados nos motores deste projeto. Os de cada linguagem vêm
logo depois.

| Erro | Consequência | Como evitar |
| :-- | :-- | :-- |
| Passar para maiúsculas antes de filtrar | `ı` e `ſ` viram `I` e `S`, e um código errado é aceito | retirar primeiro tudo o que não é ASCII |
| Maiúsculas conforme o idioma do computador | em turco, `i` não vira `I`, e um código certo é recusado | conversão só ASCII |
| Expressão regular que casa por linha ou aceita quebra no fim | um texto com quebra de linha escondida passa | exigir o texto inteiro |
| Ponto flutuante na conta do HMAC ou na forma compacta | códigos diferentes, só em parte dos casos | inteiros de 64 bits e resto calculado byte a byte |
| JSON que perde a ordem dos campos | o `tipos.json` muda sem motivo e deixa de ser idêntico | leitor que mantém a ordem |
| JSON que confunde `true` com `1` | um registro errado é aceito | conferir o tipo do valor |
| Comparação de textos por equivalência visual | letras parecidas de outro alfabeto contam como iguais | comparar bytes |
| Texto com bytes inválidos | o programa para em vez de recusar | trabalhar com bytes |
| Consultar se o código existe antes de gravar | duas gravações ao mesmo tempo passam pela consulta | gravar e deixar a unicidade do banco recusar |
| Trocar o arquivo sem trava | um cadastro apaga o outro | travar, reler, conferir e só então gravar |

### Em cada linguagem

Pontos em que a linguagem costuma falhar num requisito, confirmados ao construir o motor dela:

| Linguagem | V1 Normalização | V6 e G3 Conta exata | G2 Acaso e HMAC |
| :-- | :-- | :-- | :-- |
| PHP | retirar antes de `strtoupper`; em `preg_match`, `$` aceita uma quebra de linha no fim: usar `\z` | exige PHP de 64 bits | `random_bytes`; `hash_hmac` com saída binária |
| Java | `toUpperCase(Locale.ROOT)`: em turco, `i` não vira `I` | `long`; `byte` tem sinal: usar `b & 0xff` no HMAC | `SecureRandom`, nunca `Random`; `javax.crypto.Mac` |
| C# | `ToUpperInvariant`, pelo mesmo motivo; em `Regex`, `$` aceita uma quebra de linha no fim: usar `\z` | `long` | `RandomNumberGenerator`, nunca `Random`; `HMACSHA256` |
| Go | percorrer bytes, e não *runes*; um `map` perde a ordem dos campos do `tipos.json` | `int64` ou `uint64` | `crypto/rand`, nunca `math/rand`; `crypto/hmac` |
| Ruby | `upcase(:ascii)`, sobre bytes: texto que não é UTF-8 interrompe o programa; `^` e `$` casam em cada linha: usar `\A` e `\z` | inteiros sem limite | `SecureRandom`, nunca `rand`; `OpenSSL::HMAC` |
| Rust | filtrar com `is_ascii_alphanumeric` antes de `to_ascii_uppercase`; cortar um texto no meio de um caractere acentuado interrompe o programa | `i64` ou `u64` | `getrandom`; `hmac` e `sha2` |
| Dart | filtrar só ASCII antes de `toUpperCase` | `BigInt`: na web, `int` só é exato até 2⁵³ | `Random.secure`; HMAC no pacote `crypto` |
| Swift | trabalhar com bytes UTF-8: `"K"` é igual ao sinal de kelvin, letra com acento separado é um caractere só, e `\r\n` também | `Int64` | `SystemRandomNumberGenerator`; HMAC no `swift-crypto`, que nos sistemas da Apple repassa ao CryptoKit |

### Pacotes externos

O Java não traz leitor de JSON: o motor inclui um pequeno, com teste próprio, para não depender de biblioteca.

O Rust é a exceção à regra de não depender de pacotes, porque a biblioteca padrão dele não traz HMAC, sorteio seguro nem JSON.
Escrever criptografia própria seria pior. O motor usa quatro, e o `Cargo.lock` fixa a versão deles e dos pacotes de que dependem:

| Pacote | Para quê | Por que este |
| :-- | :-- | :-- |
| `hmac` e `sha2` | HMAC-SHA256 | são do projeto RustCrypto, a escolha usual para isso em Rust |
| `getrandom` | sorteio | só repassa o gerador seguro do sistema operacional |
| `serde_json` | `tipos.json` | leitor de JSON mais usado; com `preserve_order`, mantém a ordem dos campos |

O Dart também não traz HMAC. O motor usa um só pacote, o `crypto`, mantido pela equipe do Dart, com a versão fixada no `pubspec.lock`.
O motor também foi comparado compilado para a web (JavaScript), sem diferença em 77.160 entradas. Ficou de fora só a conferência do
registro, que usa arquivos e é do servidor.

O Swift usa um só pacote no motor, o `swift-crypto`, da Apple, com a versão fixada no `Package.resolved`. O leitor de JSON é próprio, com
teste: o do Foundation perde a ordem dos campos e, no Linux, confunde `true` com 1. Nada foi executado em iPhone nem Mac.

No registro (R3), cada motor usa o meio da sua linguagem para impedir dois cadastros ao mesmo tempo e para trocar o arquivo de uma vez. No
Windows, o comportamento pode variar.

## Usar o motor num projeto

Este roteiro cria o motor. Para adotá-lo num sistema, siga o Apêndice B do [`LNLN.md`](LNLN.md) e comece pela autorização e pelo
teste com dois usuários.
