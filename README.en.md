# Internal ID engine: LNLN 1.0.2

**English** · [Português](README.md)

**Teaching** material and a standard for an internal identifier, in the middle ground between the sequential number, which is fully
predictable, and the UUID, which is too long for a person to read and dictate. It has 16 characters (19 with hyphens), against 32 for a UUID (36
with hyphens), displayed as `LNLN-LNLN-LNLN-LNLN` (e.g. `Q9N5-S3F4-V6F3-Z3K5`): the **type** of the class (`Q9`), the **check pair** (`N5`)
and three random groups.

> **LNLN does not eliminate IDOR or BOLA, and it is not a login system.** It does not authenticate or authorize anyone. It only takes the
> ready-made list away from the attacker and forces a search that can be seen and contained, if there is rate limiting and observation. Every
> query still needs to check the permission on the record. It is an internal ID, for people: in routes, always use UUID v4. Start with
> [section 10 of the specification](LNLN.en.md#10-idor-and-bola-what-the-identifier-does-and-does-not-do).

This folder is **independent of project and framework**: it imports nothing from outside and can be copied whole to another place. The key
(`LNLN_CHAVE`, in `.env`) and the type registry stay in the project, never here.

The key only makes different projects have different types. **It is not a security key**: changing or losing it does not affect any type or code
already assigned. What must not be lost is the registry.

**Language.** The specification, this page and the figures are in English. The code, its comments, its messages and the
[`IMPLEMENTAR.md`](IMPLEMENTAR.md) guide are in Portuguese. The names that belong to the format, such as `LNLN_CHAVE` and `tipos.json`, are
the same in every language; [section 3 of the specification](LNLN.en.md#3-conventions) says what each one means.

| Read | For |
| :-- | :-- |
| [`LNLN.en.md`](LNLN.en.md) | The specification: IDOR and BOLA, authentication and authorization, format, key, type registry, collisions and comparison with UUID, Snowflake, ULID, IBAN and others. Also in [PDF](LNLN-1.0.2.en.pdf) and in the [Portuguese original](LNLN.md). |
| [`vetores-teste.json`](vetores-teste.json) | The cases every implementation must reproduce. |
| [`entradas-teste.json`](entradas-teste.json) | The standard test set: 80,195 inputs and 18 registry steps, with the expected answers. It works for any language. |
| [`referencia/exemplo/`](referencia/exemplo) | Safe query and test with two users, in Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart and Swift: this is what prevents IDOR. |
| [`IMPLEMENTAR.md`](IMPLEMENTAR.md) | Guide and *prompt* for generating the engine in another language with the help of an LLM (in Portuguese). |

```
lnln/
├── LNLN.md, LNLN.en.md          specification 1.0.2, in Portuguese and in English
├── LNLN-1.0.2.pdf, .en.pdf      the same text in PDF
├── IMPLEMENTAR.md               guide to building the engine in another language
├── vetores-teste.json           codes, errors, types per key and registries
├── entradas-teste.json          80,195 inputs and 18 steps, with the expected answers (5 MB)
├── LICENSE                      MIT: code and test vectors
├── LICENSE-CC-BY-4.0.txt        CC BY 4.0: texts and figures
├── imagens/                     figures of the specification (generated SVG); English ones in en/
├── analise/resultados.json      numbers used in the text and in the figures
├── ferramentas/
│   ├── escolher_pesos.py        how the 14 weights were chosen (reproducible)
│   ├── gerar_vetores.py         generates vetores-teste.json and Appendix D of the specification
│   ├── analise.py               capacity, collisions, detection, guesses and known check digits
│   ├── gerar_figuras.py         draws imagens/*.svg from the analysis
│   ├── gerar_ingles.py          translates the figures and Appendix D into English
│   ├── comparar_motores.py      checks an engine against entradas-teste.json
│   └── ambiente-de-testes/      installs and removes the tools of each language (Ubuntu)
└── referencia/
    ├── python/lnln.py           format, generation and validation (standard library only)
    ├── python/registro.py       type registry engine + command line
    ├── python/test_lnln.py      tests
    ├── javascript/lnln.mjs      implementation for the browser and Node 20+ + lnln.test.mjs
    ├── javascript/registro.mjs  type registry and command line, Node only + registro.test.mjs
    ├── javascript/*.d.mts       TypeScript types + tipos.mts, which checks them
    ├── php/lnln.php             format, generation and validation + registro.php (type registry) + testar.php
    ├── java/lnln/               Lnln.java (engine), Registro.java and Comando.java (registry) and Json.java + ../Testar.java
    ├── csharp/                  Lnln.cs (engine), Registro.cs and Comando.cs (registry) + Testar.cs
    ├── go/                      lnln.go (engine), registro.go and cmd/registro (registry) + tests
    ├── ruby/                    lnln.rb (engine), registro.rb (registry) + testar.rb
    ├── rust/                    src/lib.rs (engine), src/registro.rs and src/bin/registro.rs (registry) + tests/
    ├── dart/                    lib/lnln.dart (engine), lib/registro.dart and bin/registro.dart (registry) + test/
    ├── swift/                   Sources/LNLN (engine and registry), Sources/registro (command line) + Tests/
    ├── sql/lnln.sql             constraints for PostgreSQL, MySQL/MariaDB and SQLite + test_sql.py
    └── exemplo/                 query with the owner and test with two users (Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart and Swift)
```

## Quick start

The commands below use Python. In the other languages they are the same: replace `python3 …/python/registro.py` with
`node …/javascript/registro.mjs`, `php …/php/registro.php`, `java …/java/lnln/Registro.java` (Java 22+; before that, compile with `javac`),
`dotnet run --project …/csharp/lnln.csproj --`, `ruby …/ruby/registro.rb`, inside `…/go`, `go run ./cmd/registro`, inside `…/rust`,
`cargo run --bin registro --`, inside `…/dart`, `dart run lnln:registro` or, inside `…/swift`, `swift run registro`. The file written is
identical.

The command names are in Portuguese: `chave` (key), `novo` (new), `registrar` (register), `conferir` (check), `listar` (list), `refazer`
(rebuild) and `hifen` (hyphen), with `sim` (yes) and `nao` (no).

Create the project key and copy the line into `.env`:

```bash
python3 lnln/referencia/python/registro.py chave
```

Start the type registry. The `tipos.json` file belongs to the project and must be versioned:

```bash
python3 lnln/referencia/python/registro.py novo tipos.json
```

Register the classes (here, `pedido` is order and `cliente` is customer; use your own names):

```bash
python3 lnln/referencia/python/registro.py registrar tipos.json pedido cliente --env .env
```

If the type drawn already has an owner, the engine warns and draws the next one. `Z6`, `Z7`, `Z8` and `Z9` are reserved: they do not enter
the draw, but you can use them whenever you want, even for several classes. They are the slack in case the 230 drawable types run out. Only
the type dispenses with the key: the IDs within it are drawn with the key, as with any other. Their codes also go into the single table
(`lnln_emitido`, in `lnln.sql`), so that a code never represents two things:

```bash
python3 lnln/referencia/python/registro.py registrar tipos.json sistema --reservado Z9
```

To check the registry, also in the project's automated tests (it fails if there is a conflict):

```bash
python3 lnln/referencia/python/registro.py conferir tipos.json
```

To see the table of types already assigned:

```bash
python3 lnln/referencia/python/registro.py listar tipos.json
```

If the registry is lost and there is no copy, it can be rebuilt from the codes already stored. The `codigos.csv` file has one
`classe,tipo` (class, type) line for each type in each table; the query is in `lnln.sql`:

```bash
python3 lnln/referencia/python/registro.py refazer tipos.json codigos.csv
```

The database always stores without hyphens. On screen, you choose a general default and, if you wish, one per class:

```bash
python3 lnln/referencia/python/registro.py hifen tipos.json nao
```

```bash
python3 lnln/referencia/python/registro.py hifen tipos.json sim pedido
```

Python, with `LNLN_CHAVE` already in the environment:

```python
from registro import Registro

ids = Registro('tipos.json')               # refuses to open if a drawn type repeats
novo = ids.gerar('pedido')                 # generate, e.g. 'Q9N5S3F4V6F3Z3K5'
ids.exibir(novo)                           # how to show it on the page, according to the setting
r = ids.validar('q9n5 s3f4 v6f3 z3k5', 'pedido')
r.valido, r.aviso                          # the TIPO_DIFERENTE warning does not invalidate: the search decides
```

JavaScript, on the server (validation also works in the browser, without the key):

```js
import { gerar, validar } from './referencia/javascript/lnln.mjs';
const id = await gerar('Q9', process.env.LNLN_CHAVE);
validar(id, 'Q9').valido; // true
```

Rules that apply in any language:

1. One key per project, outside the repository and with no default value.
2. The type registry only grows. Run `python lnln/referencia/python/registro.py conferir tipos.json` in the tests.
3. Always store without hyphens: in `CHAR(16)`, the default, or in `BIGINT`, optional, always with `UNIQUE` and `CHECK`.
4. In case of a collision, **insert and try again**; never query first and insert later.
5. A type shared by several classes also uses the single table, in the same transaction.
6. **Always** query with authorization and a filter by customer or company. The class comes from the search screen, not from the code.

## Reproducing the tests, the analysis and the figures

```bash
cd lnln/referencia/python && python3 -m unittest test_lnln.py
```

```bash
cd lnln/referencia/javascript && node --test
```

```bash
cd lnln/referencia/php && php testar.php
```

Java 22 or newer, which runs the code without compiling it first:

```bash
cd lnln/referencia/java && java Testar.java
```

C#, which compiles to `~/lnln-ferramentas/cache`, outside the project:

```bash
cd lnln/referencia/csharp && dotnet run -- testar
```

Go:

```bash
cd lnln/referencia/go && go test ./...
```

Ruby, with `minitest`, which comes with the language:

```bash
cd lnln/referencia/ruby && ruby testar.rb
```

Rust. The `--target-dir` option keeps the build outside the project:

```bash
cd lnln/referencia/rust && cargo test --target-dir ~/lnln-ferramentas/cache/rust
```

Dart. The tests create a `.dart_tool` folder of tens of MB next to the code. You can delete it afterwards:

```bash
cd lnln/referencia/dart && dart test
```

Swift. The first time, it compiles the cryptography library, which takes a few minutes. The `--scratch-path` option keeps the build outside
the project:

```bash
cd lnln/referencia/swift && swift test --scratch-path ~/lnln-ferramentas/cache/swift
```

TypeScript types, with the compiler only:

```bash
cd lnln/referencia/javascript && npx -p typescript tsc --noEmit --strict --target es2022 --module nodenext tipos.mts
```

SQL, on the SQLite that comes with Python. For PostgreSQL, MySQL and MariaDB, see the beginning of
[`test_sql.py`](referencia/sql/test_sql.py):

```bash
cd lnln/referencia/sql && python3 test_sql.py
```

Example with two users (the TypeScript one requires Node 24, which runs it without compiling; without it, only that one is skipped. The PHP
one uses the `pdo_sqlite` extension):

```bash
cd lnln/referencia/exemplo && python3 -m unittest test_loja.py && node --test loja.test.mjs && php testar_loja.php
```

The Java one needs the SQLite driver, which does not come with the language. Both commands keep everything outside the project:

```bash
mkdir -p ~/lnln-ferramentas/cache/java && curl -fLo ~/lnln-ferramentas/cache/sqlite-jdbc.jar https://repo1.maven.org/maven2/org/xerial/sqlite-jdbc/3.55.0.0/sqlite-jdbc-3.55.0.0.jar
```

```bash
cd lnln/referencia/exemplo && javac -encoding UTF-8 -d ~/lnln-ferramentas/cache/java ../java/lnln/*.java ../java/MiniTeste.java *.java && java --enable-native-access=ALL-UNNAMED -cp "$HOME/lnln-ferramentas/cache/java:$HOME/lnln-ferramentas/cache/sqlite-jdbc.jar" TestarLoja
```

The C# one downloads Microsoft's `Microsoft.Data.Sqlite` package from NuGet. The engine does not need it:

```bash
cd lnln/referencia/exemplo && dotnet run --project loja.csproj
```

The Go one downloads the `github.com/mattn/go-sqlite3` driver, which needs a C compiler such as `gcc`. The engine needs neither:

```bash
cd lnln/referencia/exemplo && go test
```

The Ruby one uses the `sqlite3` gem (`gem install sqlite3`). The engine does not need it:

```bash
cd lnln/referencia/exemplo && ruby testar_loja.rb
```

The Rust one uses the *crates* `rusqlite`, which compiles SQLite and needs a C compiler, and `uuid`. The engine does not need them:

```bash
cd lnln/referencia/exemplo && cargo test --target-dir ~/lnln-ferramentas/cache/rust/loja
```

The Dart one uses the `sqlite3` package, which downloads a ready-made SQLite and requires Dart 3.10. The engine does not need it:

```bash
cd lnln/referencia/exemplo && dart test testar_loja.dart
```

The Swift one uses the Swift project's `swift-toolchain-sqlite` package, which compiles SQLite. The engine does not need it:

```bash
cd lnln/referencia/exemplo && swift test --manifest-cache none --scratch-path ~/lnln-ferramentas/cache/swift-loja
```

Analysis and figures:

```bash
cd lnln && python3 ferramentas/analise.py && python3 ferramentas/gerar_figuras.py
```

The analysis takes about 30 seconds and rewrites `analise/resultados.json`. The figures come from that file, so the numbers in the images and
in the text have the same origin. Afterwards, `python3 ferramentas/gerar_ingles.py` updates the English figures.

## Building the engine in another language

Each language needs **a single engine**, which serves all of its frameworks. The frameworks are not needed to test it.

| Language | Engine here | To test | Frameworks and languages served | Secure randomness | HMAC-SHA256 |
| :-- | :-: | :-- | :-- | :-- | :-- |
| Python | **yes** | Python 3 | Django, Flask, FastAPI | `secrets` | `hmac` |
| JavaScript | **yes** | Node 20+ | TypeScript (with a types file), Express, NestJS, Next.js, React, Vue, Angular, React Native | `crypto.getRandomValues` | Web Crypto |
| SQL | **yes** (constraints only) | PostgreSQL, MySQL, MariaDB or SQLite | any language that uses the database | not applicable | not applicable |
| PHP | **yes** | PHP 8.1+, 64-bit | Laravel, Symfony, CodeIgniter, WordPress | `random_bytes` | `hash_hmac` |
| Java | **yes** | JDK 17+ | Kotlin, Scala, Spring Boot, Quarkus, Ktor, Android | `SecureRandom` | `javax.crypto.Mac` |
| C# | **yes** | .NET 10 SDK (the engine works on .NET 8+) | F#, VB.NET, ASP.NET Core, Blazor, .NET MAUI | `RandomNumberGenerator` | `HMACSHA256` |
| Go | **yes** | Go 1.23+ | `net/http`, Gin, Echo, Fiber, Chi | `crypto/rand` | `crypto/hmac` |
| Ruby | **yes** | Ruby 3.2+ | Ruby on Rails, Sinatra | `SecureRandom` | `OpenSSL::HMAC` |
| Rust | **yes** | rustc and Cargo 1.85+ | Axum, Actix Web, Rocket, Warp, Leptos, Yew, Dioxus, Tauri | `getrandom` *crate* | `hmac` and `sha2` *crates* |
| Dart | **yes** | Dart SDK 3.6+ | Flutter | `Random.secure()` | `crypto` package |
| Swift | **yes** | Swift 6.0+ | SwiftUI, Vapor | `SystemRandomNumberGenerator` | CryptoKit or `swift-crypto` |

**Installing everything at once (optional, Ubuntu 26.04 only).** The [`ferramentas/ambiente-de-testes/`](ferramentas/ambiente-de-testes/LEIA-ME.md)
folder (guide in Portuguese) carries an installer and an uninstaller for the tools in the "To test" column, except MariaDB. They take about 5.1 GB, and nothing
changes without your confirmation:

```bash
cd lnln && ferramentas/ambiente-de-testes/instalar.sh --verificar
```

```bash
cd lnln && ferramentas/ambiente-de-testes/instalar.sh
```

```bash
cd lnln && ferramentas/ambiente-de-testes/desinstalar.sh
```

The step-by-step guide, with a ready-made *prompt* for an LLM, is in [`IMPLEMENTAR.md`](IMPLEMENTAR.md) (in Portuguese).

**For the engine to be accepted as compatible:**

1. Fulfill all the requirements in section 14.1 of [`LNLN.en.md`](LNLN.en.md): validation, generation and type registry.
2. Write a test that reads [`vetores-teste.json`](vetores-teste.json) and reproduces **all** the cases. Also do the other tests in section
   14.2.
3. Pass [`entradas-teste.json`](entradas-teste.json) without any difference. The points where each language usually fails are in
   [`IMPLEMENTAR.md`](IMPLEMENTAR.md#em-cada-linguagem).
4. Include an example of a query that filters by the owner and the test with two users. Without authorization, a well-generated ID remains
   exposed to IDOR. The model is in [`referencia/exemplo/`](referencia/exemplo).

## Verification status

| Item | Status |
| :-- | :-- |
| Python (`test_lnln.py`: format, key and registry) | 37 tests pass (Python 3.14) |
| JavaScript (`node --test`) | 27 tests pass (Node 22 and 24): 12 for the engine and 15 for the type registry |
| PHP (`testar.php`) | 23 tests pass (PHP 8.5): 10 for the engine and 13 for the type registry. 8.1, the intended minimum, has not been tested yet |
| Java (`Testar.java`) | 26 tests pass (Java 25): 12 for the engine and 14 for the type registry. It compiles for 17, the intended minimum, but has not been run on it |
| C# (`dotnet run -- testar`) | 25 tests pass (.NET 10): 11 for the engine and 14 for the type registry. It compiles for .NET 8 with C# 12, the intended minimum, but has not been run on it |
| Go (`go test ./...`) | 24 tests pass (Go 1.26 and 1.23, the intended minimum): 9 for the engine and 15 for the type registry |
| Ruby (`testar.rb`) | 24 tests pass (Ruby 3.3): 9 for the engine and 15 for the type registry. The intended minimum, 3.2, has not been run |
| Rust (`cargo test`) | 26 tests pass (Rust 1.93): 9 for the engine, 16 for the type registry and 1 for the documentation. The intended minimum, 1.85, has not been run |
| Dart (`dart test`) | 24 tests pass (Dart 3.14): 9 for the engine and 15 for the type registry. The intended minimum, 3.6, has not been run |
| Swift (`swift test`) | 25 tests pass (Swift 6.1, on Linux): 10 for the engine and 15 for the type registry. It has not been run on iPhone or Mac |
| JavaScript, PHP, Java, C#, Go, Ruby, Rust, Dart and Swift checked against `entradas-teste.json` (`comparar_motores.py`) | in each one, 80,195 inputs in the engine and 18 steps in the registry, with no difference; the list is in Appendix C of [`LNLN.en.md`](LNLN.en.md#appendix-c-the-standard-test-set) |
| Requirements in section 14.1 of the specification | all 17 fulfilled in each of the ten languages: 15 proven by test and 2 (V3 and G2) checked by reading the code |
| TypeScript (`*.d.mts`) | compiles in strict mode on TypeScript 5.0 and 6.0, for Node, *bundlers* and the browser, including the uses the compiler must refuse |
| Example with two users | the same 6 tests pass in Python, JavaScript, TypeScript, PHP, Java, C#, Go, Ruby, Rust, Dart and Swift |
| SQL (`test_sql.py`): SQLite 3.46, PostgreSQL 18, MySQL 8.4 and MariaDB 11.8 | the inputs that apply to the database, with no divergence from the Python engine; see below |
| Test environment installer | installation run on Ubuntu 26.04; removal only simulated |

### SQL

SQL is not an engine but the constraints the database applies, and it stays with those only: generating and drawing in the database would
require sending the key in the queries, and SQLite does not allow creating functions in SQL.

The database does not answer like an engine: it accepts or refuses a write. What is compared, therefore, is **what each database accepted**
with what the Python engine considers correct, using the same inputs. "Equal" applies to SQLite 3.46, PostgreSQL 18, MySQL 8.4 and MariaDB
11.8.

| Operation | What SQL does | Inputs | Result |
| :-- | :-- | --: | :-: |
| Validate | `CHECK` only stores the canonical form of a correct code | 8,631 distinct texts | equal |
| Validate with type | `CHECK` refuses another type, when that part is used | 873 codes | equal |
| Validate by function | `lnln_valido`, PostgreSQL only | 13,502 | equal |
| Extract the type | `substr` of the stored code | 1,500 codes | equal |
| Generate | does not generate; accepts all those generated by the engine | 1,501 codes | equal |
| Compact form | does not convert; refuses integers out of range | 3,005 integers | equal |
| Draw the type | does not draw; refuses a malformed type, a type with an owner and an invalid class name | 350 types and 218 names | equal |
| Check the registry | constraints of `lnln_tipo` and a checking query | 867 registries | equal |
| Registry steps | register, refuse repetition and change, a reserved type in two classes, hyphen per class, list and rebuild | 122 classes | equal |
| Collision | `UNIQUE`, single table and foreign key | own | equal |
| Normalize, format, suggest a correction, name of the error | **does not exist in SQL**: it stays in the application's engine | — | — |

Left out were the registries with an invalid structure, which cannot be written in columns, and the general hyphen default, which has no
column in `lnln_tipo`.

## Author and license

Copyright (c) 2026 **Oscar Neris** ([osnrjr](https://github.com/osnrjr)).

| What | License |
| :-- | :-- |
| Code and data: `referencia/`, `ferramentas/`, `analise/`, `vetores-teste.json` and `entradas-teste.json` | [MIT](LICENSE) |
| Texts and figures: `LNLN.md`, `README.md`, their English versions and PDFs, `IMPLEMENTAR.md` and `imagens/` | [CC BY 4.0](LICENSE-CC-BY-4.0.txt) |

Both allow use, modification and distribution, including for commercial purposes. In the code, keep the copyright notice and the license. In
the text and figures, credit the author, indicate the license and state whether changes were made.

Produced with the help of artificial intelligence; the models are listed in section 16 of
[`LNLN.en.md`](LNLN.en.md#16-use-of-artificial-intelligence).

To cite: Neris, O. (2026). *LNLN: a human-readable internal identifier*, version 1.0.2.
