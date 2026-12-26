# Motor de ID interno: LNLN 1.0.2

[English](README.en.md) · **Português**

Material **didático** e padrão de identificador interno, no meio-termo entre o número sequencial, totalmente
previsível, e o UUID, vasto demais para uma pessoa ler e ditar. São 16 caracteres (19 com hífens), contra 32 de
um UUID (36 com hífens), exibidos como `LNLN-LNLN-LNLN-LNLN` (ex.: `Q9N5-S3F4-V6F3-Z3K5`): o **tipo** da classe (`Q9`), o **verificador** (`N5`) e
três grupos sorteados.

> **O LNLN não elimina IDOR nem BOLA, e não é um sistema de login.** Ele não autentica nem autoriza ninguém. Só
> tira do atacante a lista pronta e obriga a uma busca que pode ser vista e contida, se houver limite de
> requisições e observação. Toda consulta ainda precisa conferir a permissão sobre o registro. É um ID
> interno, para pessoas: nas rotas, use sempre UUID v4. Comece pela
> [seção 10 da especificação](LNLN.md#10-idor-e-bola-o-que-o-identificador-faz-e-o-que-não-faz).

Esta pasta é **independente de projeto e de framework**: não importa nada de fora e pode ser copiada
inteira para outro lugar. A chave (`LNLN_CHAVE`, no `.env`) e o registro de tipos ficam no projeto,
nunca aqui.

A chave só faz projetos diferentes terem tipos diferentes. **Não é uma chave de segurança**: trocá-la ou
perdê-la não afeta nenhum tipo nem código já distribuído. O que não pode ser perdido é o registro.

| Leia | Para |
| :-- | :-- |
| [`LNLN.md`](LNLN.md) | A especificação: IDOR e BOLA, autenticação e autorização, formato, chave, registro de tipos, colisões e comparação com UUID, Snowflake, ULID, IBAN e outros. Também em [PDF](LNLN-1.0.2.pdf) e em [inglês](LNLN.en.md). |
| [`vetores-teste.json`](vetores-teste.json) | Os casos que toda implementação deve reproduzir. |
| [`entradas-teste.json`](entradas-teste.json) | O conjunto padrão de testes: 80.195 entradas e 18 passos do registro, com as respostas esperadas. Serve a qualquer linguagem. |
| [`referencia/exemplo/`](referencia/exemplo) | Consulta segura e teste com dois usuários, em Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart e Swift: é o que evita IDOR. |
| [`IMPLEMENTAR.md`](IMPLEMENTAR.md) | Roteiro e *prompt* para gerar o motor em outra linguagem, com ajuda de uma LLM. |

```
lnln/
├── LNLN.md, LNLN.en.md          especificação 1.0.2, em português e em inglês
├── LNLN-1.0.2.pdf, .en.pdf      o mesmo texto em PDF
├── IMPLEMENTAR.md               roteiro para construir o motor em outra linguagem
├── vetores-teste.json           códigos, erros, tipos por chave e registros
├── entradas-teste.json          80.195 entradas e 18 passos, com as respostas esperadas (5 MB)
├── LICENSE                      MIT: código e vetores de teste
├── LICENSE-CC-BY-4.0.txt        CC BY 4.0: textos e figuras
├── imagens/                     figuras da especificação (SVG gerado); em inglês, em en/
├── analise/resultados.json      números usados no texto e nas figuras
├── ferramentas/
│   ├── escolher_pesos.py        como os 14 pesos foram escolhidos (reprodutível)
│   ├── gerar_vetores.py         gera vetores-teste.json e o Apêndice D da especificação
│   ├── analise.py               capacidade, colisões, detecção, palpites e mercado
│   ├── gerar_figuras.py         desenha imagens/*.svg a partir da análise
│   ├── gerar_ingles.py          traduz as figuras e o Apêndice D para o inglês
│   ├── comparar_motores.py      confere um motor com o entradas-teste.json
│   └── ambiente-de-testes/      instala e remove as ferramentas de cada linguagem (Ubuntu)
└── referencia/
    ├── python/lnln.py           formato, geração e validação (só biblioteca padrão)
    ├── python/registro.py       motor do registro de tipos + linha de comando
    ├── python/test_lnln.py      testes
    ├── javascript/lnln.mjs      implementação para navegador e Node 20+ + lnln.test.mjs
    ├── javascript/registro.mjs  registro de tipos e linha de comando, só para Node + registro.test.mjs
    ├── javascript/*.d.mts       tipos TypeScript + tipos.mts, que os confere
    ├── php/lnln.php             formato, geração e validação + registro.php (registro de tipos) + testar.php
    ├── java/lnln/               Lnln.java (motor), Registro.java e Comando.java (registro) e Json.java + ../Testar.java
    ├── csharp/                  Lnln.cs (motor), Registro.cs e Comando.cs (registro) + Testar.cs
    ├── go/                      lnln.go (motor), registro.go e cmd/registro (registro) + testes
    ├── ruby/                    lnln.rb (motor), registro.rb (registro) + testar.rb
    ├── rust/                    src/lib.rs (motor), src/registro.rs e src/bin/registro.rs (registro) + tests/
    ├── dart/                    lib/lnln.dart (motor), lib/registro.dart e bin/registro.dart (registro) + test/
    ├── swift/                   Sources/LNLN (motor e registro), Sources/registro (linha de comando) + Tests/
    ├── sql/lnln.sql             restrições para PostgreSQL, MySQL/MariaDB e SQLite + test_sql.py
    └── exemplo/                 consulta com o dono e teste com dois usuários (Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart e Swift)
```

## Uso rápido

Os comandos abaixo usam Python. Nas outras linguagens, são os mesmos: troque `python3 …/python/registro.py` por
`node …/javascript/registro.mjs`, `php …/php/registro.php`, `java …/java/lnln/Registro.java` (Java 22+; antes dele, compile com
`javac`), `dotnet run --project …/csharp/lnln.csproj --`, `ruby …/ruby/registro.rb`, dentro de `…/go`, `go run ./cmd/registro`, dentro
de `…/rust`, `cargo run --bin registro --`, dentro de `…/dart`, `dart run lnln:registro` ou,
dentro de `…/swift`, `swift run registro`. O arquivo gravado é idêntico.

Crie a chave do projeto e copie a linha para o `.env`:

```bash
python3 lnln/referencia/python/registro.py chave
```

Comece o registro de tipos. O arquivo `tipos.json` é do projeto e deve ser versionado:

```bash
python3 lnln/referencia/python/registro.py novo tipos.json
```

Registre as classes:

```bash
python3 lnln/referencia/python/registro.py registrar tipos.json pedido cliente --env .env
```

Se o tipo sorteado já tiver dono, o motor avisa e sorteia o próximo. `Z6`, `Z7`, `Z8` e `Z9` são
reservados: não entram no sorteio, mas você pode usá-los quando quiser, inclusive para várias classes. São
a folga para o caso de os 230 tipos sorteáveis se esgotarem. Só o tipo dispensa a chave: os IDs dentro dele
são sorteados com ela, como em qualquer outro. Os códigos deles vão também para a tabela única
(`lnln_emitido`, em `lnln.sql`), para que um código nunca represente duas coisas:

```bash
python3 lnln/referencia/python/registro.py registrar tipos.json sistema --reservado Z9
```

Para conferir o registro, também nos testes automáticos do projeto (falha se houver conflito):

```bash
python3 lnln/referencia/python/registro.py conferir tipos.json
```

Para ver a tabela de tipos já distribuídos:

```bash
python3 lnln/referencia/python/registro.py listar tipos.json
```

Se o registro se perder e não houver cópia, ele pode ser refeito pelos códigos já gravados. O arquivo
`codigos.csv` tem uma linha `classe,tipo` para cada tipo de cada tabela; a consulta está em `lnln.sql`:

```bash
python3 lnln/referencia/python/registro.py refazer tipos.json codigos.csv
```

O banco guarda sempre sem hífen. Na tela, você escolhe um padrão geral e, se quiser, um por classe:

```bash
python3 lnln/referencia/python/registro.py hifen tipos.json nao
```

```bash
python3 lnln/referencia/python/registro.py hifen tipos.json sim pedido
```

Python, com `LNLN_CHAVE` já no ambiente:

```python
from registro import Registro

ids = Registro('tipos.json')               # recusa abrir se um tipo sorteado se repetir
novo = ids.gerar('pedido')                 # ex.: 'Q9N5S3F4V6F3Z3K5'
ids.exibir(novo)                           # como mostrar na página, conforme a configuração
r = ids.validar('q9n5 s3f4 v6f3 z3k5', 'pedido')
r.valido, r.aviso                          # o aviso TIPO_DIFERENTE não invalida: quem decide é a busca
```

JavaScript, no servidor (validar também funciona no navegador, sem a chave):

```js
import { gerar, validar } from './referencia/javascript/lnln.mjs';
const id = await gerar('Q9', process.env.LNLN_CHAVE);
validar(id, 'Q9').valido; // true
```

Regras que valem em qualquer linguagem:

1. Uma chave por projeto, fora do repositório e sem valor padrão.
2. O registro de tipos só cresce. Rode `python lnln/referencia/python/registro.py conferir tipos.json` nos testes.
3. Grave sempre sem hífen: em `CHAR(16)`, o padrão, ou em `BIGINT`, opcional, sempre com `UNIQUE` e `CHECK`.
4. Em caso de colisão, **insira e tente de novo**; nunca consulte antes para inserir depois.
5. Tipo dividido por várias classes usa também a tabela única, na mesma transação.
6. Consulte **sempre** com autorização e filtro de cliente ou empresa. A classe vem da tela de busca, não do código.

## Reproduzir os testes, a análise e as figuras

```bash
cd lnln/referencia/python && python3 -m unittest test_lnln.py
```

```bash
cd lnln/referencia/javascript && node --test
```

```bash
cd lnln/referencia/php && php testar.php
```

Java 22 ou mais novo, que executa o código sem compilar antes:

```bash
cd lnln/referencia/java && java Testar.java
```

C#, que compila para `~/lnln-ferramentas/cache`, fora do projeto:

```bash
cd lnln/referencia/csharp && dotnet run -- testar
```

Go:

```bash
cd lnln/referencia/go && go test ./...
```

Ruby, com o `minitest`, que já vem com a linguagem:

```bash
cd lnln/referencia/ruby && ruby testar.rb
```

Rust. A opção `--target-dir` deixa a compilação fora do projeto:

```bash
cd lnln/referencia/rust && cargo test --target-dir ~/lnln-ferramentas/cache/rust
```

Dart. Os testes criam uma pasta `.dart_tool` de dezenas de MB ao lado do código. Pode apagá-la depois:

```bash
cd lnln/referencia/dart && dart test
```

Swift. Na primeira vez, compila a biblioteca de criptografia, o que leva alguns minutos. A opção `--scratch-path` deixa a compilação fora
do projeto:

```bash
cd lnln/referencia/swift && swift test --scratch-path ~/lnln-ferramentas/cache/swift
```

Tipos TypeScript, só com o compilador:

```bash
cd lnln/referencia/javascript && npx -p typescript tsc --noEmit --strict --target es2022 --module nodenext tipos.mts
```

SQL, no SQLite que vem com o Python. Para PostgreSQL, MySQL e MariaDB, veja o começo de [`test_sql.py`](referencia/sql/test_sql.py):

```bash
cd lnln/referencia/sql && python3 test_sql.py
```

Exemplo com dois usuários (o de TypeScript requer Node 24, que o executa sem compilar; sem ele, só esse é pulado. O de PHP usa a extensão `pdo_sqlite`):

```bash
cd lnln/referencia/exemplo && python3 -m unittest test_loja.py && node --test loja.test.mjs && php testar_loja.php
```

O de Java precisa do driver do SQLite, que não vem com a linguagem. Os dois comandos guardam tudo fora do projeto:

```bash
mkdir -p ~/lnln-ferramentas/cache/java && curl -fLo ~/lnln-ferramentas/cache/sqlite-jdbc.jar https://repo1.maven.org/maven2/org/xerial/sqlite-jdbc/3.55.0.0/sqlite-jdbc-3.55.0.0.jar
```

```bash
cd lnln/referencia/exemplo && javac -encoding UTF-8 -d ~/lnln-ferramentas/cache/java ../java/lnln/*.java ../java/MiniTeste.java *.java && java --enable-native-access=ALL-UNNAMED -cp "$HOME/lnln-ferramentas/cache/java:$HOME/lnln-ferramentas/cache/sqlite-jdbc.jar" TestarLoja
```

O de C# baixa do NuGet o pacote `Microsoft.Data.Sqlite`, da Microsoft. O motor não precisa dele:

```bash
cd lnln/referencia/exemplo && dotnet run --project loja.csproj
```

O de Go baixa o driver `github.com/mattn/go-sqlite3`, que precisa de um compilador C, como o `gcc`. O motor não precisa de nenhum dos
dois:

```bash
cd lnln/referencia/exemplo && go test
```

O de Ruby usa a gem `sqlite3` (`gem install sqlite3`). O motor não precisa dela:

```bash
cd lnln/referencia/exemplo && ruby testar_loja.rb
```

O de Rust usa os *crates* `rusqlite`, que compila o SQLite e precisa de um compilador C, e `uuid`. O motor não precisa deles:

```bash
cd lnln/referencia/exemplo && cargo test --target-dir ~/lnln-ferramentas/cache/rust/loja
```

O de Dart usa o pacote `sqlite3`, que baixa o SQLite pronto e pede o Dart 3.10. O motor não precisa dele:

```bash
cd lnln/referencia/exemplo && dart test testar_loja.dart
```

O de Swift usa o pacote `swift-toolchain-sqlite`, do projeto Swift, que compila o SQLite. O motor não precisa dele:

```bash
cd lnln/referencia/exemplo && swift test --manifest-cache none --scratch-path ~/lnln-ferramentas/cache/swift-loja
```

Análise e figuras:

```bash
cd lnln && python3 ferramentas/analise.py && python3 ferramentas/gerar_figuras.py
```

A análise leva cerca de 30 segundos e regrava `analise/resultados.json`. As figuras saem desse
arquivo, então os números das imagens e do texto têm a mesma origem. Depois, `python3 ferramentas/gerar_ingles.py` atualiza as figuras em inglês.

## Construir o motor em outra linguagem

Cada linguagem precisa de **um só motor**, que serve a todos os frameworks dela. Os frameworks não são necessários para testá-lo.

| Linguagem | Motor aqui | Para testar | Frameworks e linguagens atendidos | Sorteio seguro | HMAC-SHA256 |
| :-- | :-: | :-- | :-- | :-- | :-- |
| Python | **sim** | Python 3 | Django, Flask, FastAPI | `secrets` | `hmac` |
| JavaScript | **sim** | Node 20+ | TypeScript (com arquivo de tipos), Express, NestJS, Next.js, React, Vue, Angular, React Native | `crypto.getRandomValues` | Web Crypto |
| SQL | **sim** (só restrições) | PostgreSQL, MySQL, MariaDB ou SQLite | qualquer linguagem que use o banco | não se aplica | não se aplica |
| PHP | **sim** | PHP 8.1+, de 64 bits | Laravel, Symfony, CodeIgniter, WordPress | `random_bytes` | `hash_hmac` |
| Java | **sim** | JDK 17+ | Kotlin, Scala, Spring Boot, Quarkus, Ktor, Android | `SecureRandom` | `javax.crypto.Mac` |
| C# | **sim** | SDK do .NET 10 (o motor serve ao .NET 8+) | F#, VB.NET, ASP.NET Core, Blazor, .NET MAUI | `RandomNumberGenerator` | `HMACSHA256` |
| Go | **sim** | Go 1.23+ | `net/http`, Gin, Echo, Fiber, Chi | `crypto/rand` | `crypto/hmac` |
| Ruby | **sim** | Ruby 3.2+ | Ruby on Rails, Sinatra | `SecureRandom` | `OpenSSL::HMAC` |
| Rust | **sim** | rustc e Cargo 1.85+ | Axum, Actix Web, Rocket, Warp, Leptos, Yew, Dioxus, Tauri | *crate* `getrandom` | *crates* `hmac` e `sha2` |
| Dart | **sim** | SDK do Dart 3.6+ | Flutter | `Random.secure()` | pacote `crypto` |
| Swift | **sim** | Swift 6.0+ | SwiftUI, Vapor | `SystemRandomNumberGenerator` | CryptoKit ou `swift-crypto` |

**Instalar tudo de uma vez (opcional, só no Ubuntu 26.04).** A pasta [`ferramentas/ambiente-de-testes/`](ferramentas/ambiente-de-testes/LEIA-ME.md) traz um instalador
e um desinstalador das ferramentas da coluna "Para testar", exceto o MariaDB. São cerca de 5,1 GB, e nada muda sem a sua confirmação:

```bash
cd lnln && ferramentas/ambiente-de-testes/instalar.sh --verificar
```

```bash
cd lnln && ferramentas/ambiente-de-testes/instalar.sh
```

```bash
cd lnln && ferramentas/ambiente-de-testes/desinstalar.sh
```

O passo a passo, com um *prompt* pronto para uma LLM, está no [`IMPLEMENTAR.md`](IMPLEMENTAR.md).

**Para o motor ser aceito como compatível:**

1. Cumpra todos os requisitos da seção 14.1 do [`LNLN.md`](LNLN.md): validação, geração e registro de tipos.
2. Escreva um teste que leia o [`vetores-teste.json`](vetores-teste.json) e reproduza **todos** os casos. Faça também os outros testes da seção 14.2.
3. Passe no [`entradas-teste.json`](entradas-teste.json) sem nenhuma diferença. Os pontos em que cada linguagem costuma falhar estão no
   [`IMPLEMENTAR.md`](IMPLEMENTAR.md#em-cada-linguagem).
4. Inclua um exemplo de consulta que filtra pelo dono e o teste com dois usuários. Sem autorização, um ID bem gerado continua exposto
   a IDOR. O modelo está em [`referencia/exemplo/`](referencia/exemplo).

## Estado da verificação

| Item | Situação |
| :-- | :-- |
| Python (`test_lnln.py`: formato, chave e registro) | 37 testes passam (Python 3.14) |
| JavaScript (`node --test`) | 27 testes passam (Node 22 e 24): 12 do motor e 15 do registro de tipos |
| PHP (`testar.php`) | 23 testes passam (PHP 8.5): 10 do motor e 13 do registro de tipos. O 8.1, o mínimo previsto, ainda não foi testado |
| Java (`Testar.java`) | 26 testes passam (Java 25): 12 do motor e 14 do registro de tipos. Compila para o 17, o mínimo previsto, mas não foi executado nele |
| C# (`dotnet run -- testar`) | 25 testes passam (.NET 10): 11 do motor e 14 do registro de tipos. Compila para o .NET 8 com C# 12, o mínimo previsto, mas não foi executado nele |
| Go (`go test ./...`) | 24 testes passam (Go 1.26 e 1.23, o mínimo previsto): 9 do motor e 15 do registro de tipos |
| Ruby (`testar.rb`) | 24 testes passam (Ruby 3.3): 9 do motor e 15 do registro de tipos. O mínimo previsto, 3.2, não foi executado |
| Rust (`cargo test`) | 26 testes passam (Rust 1.93): 9 do motor, 16 do registro de tipos e 1 da documentação. O mínimo previsto, 1.85, não foi executado |
| Dart (`dart test`) | 24 testes passam (Dart 3.14): 9 do motor e 15 do registro de tipos. O mínimo previsto, 3.6, não foi executado |
| Swift (`swift test`) | 25 testes passam (Swift 6.1, no Linux): 10 do motor e 15 do registro de tipos. Não foi executado em iPhone nem Mac |
| JavaScript, PHP, Java, C#, Go, Ruby, Rust, Dart e Swift conferidos com o `entradas-teste.json` (`comparar_motores.py`) | em cada um, 80.195 entradas no motor e 18 passos no registro, sem diferença; a lista está no Apêndice C do [`LNLN.md`](LNLN.md#apêndice-c-o-conjunto-padrão-de-testes) |
| Requisitos da seção 14.1 da especificação | os 17 cumpridos em cada uma das dez linguagens: 15 provados por teste e 2 (V3 e G2) conferidos na leitura do código |
| TypeScript (`*.d.mts`) | compila em modo estrito no TypeScript 5.0 e 6.0, para Node, *bundlers* e navegador, inclusive os usos que o compilador deve recusar |
| Exemplo com dois usuários | os mesmos 6 testes passam em Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart e Swift |
| SQL (`test_sql.py`): SQLite 3.46, PostgreSQL 18, MySQL 8.4 e MariaDB 11.8 | as entradas que cabem ao banco, sem divergência do motor em Python; veja abaixo |
| Instalador do ambiente de testes | instalação executada no Ubuntu 26.04; remoção só em simulação |

### SQL

O SQL não é um motor, e sim as restrições que o banco aplica, e fica só com elas: gerar e sortear no banco exigiria enviar a chave
nas consultas, e o SQLite não permite criar funções em SQL.

O banco não responde como um motor: ele aceita ou recusa uma gravação. Por isso, compara-se **o que cada banco aceitou** com o que o
motor em Python considera certo, usando as mesmas entradas. "Igual" vale para SQLite 3.46, PostgreSQL 18, MySQL 8.4 e MariaDB 11.8.

| Operação | O que o SQL faz | Entradas | Resultado |
| :-- | :-- | --: | :-: |
| Validar | o `CHECK` só guarda a forma canônica de um código certo | 8.631 textos distintos | igual |
| Validar com tipo | o `CHECK` recusa outro tipo, quando essa parte é usada | 873 códigos | igual |
| Validar por função | `lnln_valido`, só no PostgreSQL | 13.502 | igual |
| Extrair o tipo | `substr` do código gravado | 1.500 códigos | igual |
| Gerar | não gera; aceita todos os gerados pelo motor | 1.501 códigos | igual |
| Forma compacta | não converte; recusa inteiros fora da faixa | 3.005 inteiros | igual |
| Sortear o tipo | não sorteia; recusa tipo malformado, tipo com dono e nome de classe inválido | 350 tipos e 218 nomes | igual |
| Conferir o registro | restrições de `lnln_tipo` e consulta de conferência | 867 registros | igual |
| Passos do registro | registrar, recusar repetição e troca, reservado em duas classes, hífen por classe, listar e refazer | 122 classes | igual |
| Colisão | `UNIQUE`, tabela única e chave estrangeira | próprios | igual |
| Normalizar, formatar, sugerir correção, nome do erro | **não existe em SQL**: fica no motor da aplicação | — | — |

Ficaram de fora os registros com estrutura inválida, que não há como escrever em colunas, e o padrão geral do hífen, que não tem coluna
em `lnln_tipo`.

## Autor e licença

Copyright (c) 2026 **Oscar Neris** ([osnrjr](https://github.com/osnrjr)).

| O que | Licença |
| :-- | :-- |
| Código e dados: `referencia/`, `ferramentas/`, `analise/`, `vetores-teste.json` e `entradas-teste.json` | [MIT](LICENSE) |
| Textos e figuras: `LNLN.md`, `README.md`, as versões em inglês e em PDF, `IMPLEMENTAR.md` e `imagens/` | [CC BY 4.0](LICENSE-CC-BY-4.0.txt) |

As duas permitem usar, modificar e distribuir, inclusive para fins comerciais. No código, mantenha o aviso de autoria e
a licença. No texto e nas figuras, cite o autor, indique a licença e informe se houve mudança.

Produzido com auxílio de inteligência artificial; os modelos estão na seção 16 do [`LNLN.md`](LNLN.md#16-uso-de-inteligência-artificial).

Para citar: Neris, O. (2026). *LNLN: identificador interno legível por pessoas*, versão 1.0.2.
