# LNLN: a human-readable internal identifier

```
Version: 1.0.2                                                December 26, 2026
Category: informational, for study and internal use
Status: final version
Author: Oscar Neris (https://github.com/osnrjr)
Repository: https://github.com/osnrjr/lnln
License: CC BY 4.0 (text and figures); MIT (code and test vectors); section 17
```

Translated from the Portuguese original, [`LNLN.md`](LNLN.md). If the two texts differ, the Portuguese one prevails.

## Abstract

This document has a **teaching** purpose. It uses a common problem, the sequential number exposed in screens, links and APIs, to
explain IDOR and BOLA, and proposes an identifier that sits in the **middle ground** between two extremes: the sequential number,
which is fully predictable, and the UUID, which is too long for a person to read and dictate.

An **LNLN** has 16 characters (19 with hyphens), against 32 for a UUID (36 with hyphens), in four groups of four that alternate
letter and number: `LNLN-LNLN-LNLN-LNLN` (example: `Q9N5-S3F4-V6F3-Z3K5`). The first group says **what** the code identifies (`Q9`)
and carries a **check pair** against typing errors (`N5`). The other three are random.

> **LNLN does not eliminate IDOR or BOLA.** Both flaws are caused by missing authorization, and no identifier fixes that, not even a
> UUID. What a random identifier does is take the ready-made list away from the attacker: instead of adding 1, they have to search a
> large space. That search becomes **visible** and can be **contained**, provided the system has a minimum of observability and rate
> limiting.

LNLN is an **internal ID**: the code people use to refer to a record. It is not a page address, a login or a permission. Section 1.4
says where to use it, and section 10 explains authentication and authorization and gives the minimum set required of anyone who
adopts it.

The type of each class and the random part of each code start from a **project key**, kept in `.env`. It exists only so that
different projects do not repeat the same types, and it **is not a security key**. A **type registry** records what has already been
assigned and prevents a drawn type from belonging to two classes.

## Contents

1. [Purpose](#1-purpose)
2. [Why 1.0.2](#2-why-102)
3. [Conventions](#3-conventions)
4. [Format](#4-format)
5. [Project key and type registry](#5-project-key-and-type-registry)
6. [Generating the identifier](#6-generating-the-identifier)
7. [Check pair](#7-check-pair)
8. [Validation and error detection](#8-validation-and-error-detection)
9. [Uniqueness and collisions](#9-uniqueness-and-collisions)
10. [IDOR and BOLA: what the identifier does and does not do](#10-idor-and-bola-what-the-identifier-does-and-does-not-do)
11. [Storage, display and input](#11-storage-display-and-input)
12. [Comparison with known formats](#12-comparison-with-known-formats)
13. [Versioning](#13-versioning)
14. [Implementations](#14-implementations)
15. [References](#15-references)
16. [Use of artificial intelligence](#16-use-of-artificial-intelligence)
17. [Author and license](#17-author-and-license)

[Appendix A: proofs](#appendix-a-proofs) · [Appendix B: adoption in a project](#appendix-b-adoption-in-a-project) ·
[Appendix C: the standard test set](#appendix-c-the-standard-test-set) · [Appendix D: test vectors](#appendix-d-test-vectors)

---

## 1. Purpose

### 1.1 The problem used as a lesson

A sequential number is short, but it gives away the next one: whoever receives order `1042` tries `1043`. It also shows how many
records exist. If the system does not check permission, adding 1 is enough to read someone else's data, and a simple program walks
through the whole table.

The sequential number is not the flaw. With correct authorization, order `1043` is denied and nothing leaks. The problem is that it
**leaves no margin for error**: a single forgotten route exposes everything, in order, and each access looks like a normal query.

A UUID removes the predictability, but it has 32 characters (36 with hyphens), does not say what it identifies and does not flag
typing errors. It is excellent between machines and poor over the telephone.

### 1.2 The middle ground

| | Sequential | **LNLN** | UUID v4 | UUID v7 |
| :-- | :-: | :-: | :-: | :-: |
| Characters displayed | few | **16** (19 with hyphens) | 32 (36 with hyphens) | 32 (36 with hyphens) |
| Bytes in the database | 4 or 8 | **16** (8 as an integer, optional) | 16 | 16 |
| Random part | none | **47 bits** | 122 bits | up to 74 bits |
| Finding a record by guessing | immediate | laborious and visible | infeasible | infeasible |
| Reading by people | easy | **medium** | hard | hard |
| Shows how many records exist | yes | no | no | no |
| Shows when it was created | the order | no | no | yes |
| Says what the code identifies | no | **yes** | no | no |
| Flags typing errors | no | **yes** | no | no |
| **Eliminates IDOR and BOLA** | **no** | **no** | **no** | **no** |

The last row is the most important one. A UUID does not fix missing authorization either: what it offers is a search space so large
that searching blindly stops being practical. LNLN uses the same principle in a **smaller** space, and therefore depends more on rate
limiting and observation. That is the price of readability.

Readability is **medium**, not easy: 16 characters are still more than an order number. What helps is the split into four short
groups, the fixed alternation of letter and number, which settles confusions such as `O` and `0`, and the check pair, which flags the
mistake on the spot.

### 1.3 Why study and adopt it

LNLN is recommended as **study material** and as a **minimally acceptable starting point** for systems that show sequential numbers
today:

- **it teaches with a concrete case:** predictability, search space, authentication and authorization appear in code that can be read
  in a few minutes;
- **it changes little in the system:** the primary key stays the same, and people start to see the LNLN instead of the number
  (section 11.2);
- **it reduces the damage of an oversight:** a route without authorization is still a serious flaw, but it is no longer an open list;
- **it gives a signal to watch:** whoever searches for codes misses a lot, and the misses show (section 10.5);
- **it remains usable by people**, which keeps anyone from going back to the sequential number out of convenience.

"Minimally acceptable" applies to the whole set in section 10.6, and **not** to swapping the identifier alone. Replacing the number
with an LNLN and stopping there leaves the flaw where it was, only harder to find.

### 1.4 Where to use it: an internal ID, for people

Each identifier has its place, depending on who reads it:

| Identifier | Who uses it | Where it appears |
| :-- | :-- | :-- |
| Sequential key | the database | **nowhere** outside it |
| UUID v4 | programs | routes, internal links and APIs: `/orders/<uuid>/` |
| **LNLN** | **people** | screens, receipts, customer service and the search field |

Example: the customer reads `Q9N5-S3F4-V6F3-Z3K5` over the telephone, the agent types the code in the search field, the system checks
the agent's permission and opens the order page, whose address carries the UUID.

- Routes, links and APIs **MUST** identify the record by UUID v4. An LNLN **MUST NOT** appear in the path or in the parameters of the
  address. Nobody needs to read an address, so the larger search space is worth more there.
- A search by LNLN **MUST** send it in the request body, so that it does not end up in histories and access logs. The reason is
  privacy: not leaving in plain sight who looked for what. This does not protect access to the record.
- **Internal does not mean secret.** The code circulates on paper, in messages and in conversation. Every field that receives it is
  therefore an input to protect, with the set in section 10.6.

### 1.5 Goals and limits

**Goals**

- raise awareness of IDOR and BOLA and show where the real fix lies;
- **be read, dictated and typed by people**: this is the main gain, with short groups, alternating letter and number and a warning on
  typing errors;
- not be deducible from another code, unlike the sequential number;
- make guessing laborious and noticeable;
- avoid recurring collisions in internal databases;
- not depend on a language, framework, database or project.

**Out of scope**

- eliminating IDOR and BOLA (section 10);
- serving as a login, session, password, token or proof of possession;
- defining the project's permission system: this document only requires that one exists;
- replacing the UUID in routes and APIs (section 1.4);
- saving space in the database: the LNLN is one more column, next to the UUID (section 11.1);
- sorting by date: use a creation date field;
- identifying billions of records per type.

---

## 2. Why 1.0.2

Versions 1.0.0 and 1.0.1 were internal construction stages and were not published. Version 1.0.2 is the **starting point** of the
standard.

| Version | What it established |
| :-- | :-- |
| 1.0.0 | A 14-character code with embedded type and check digits, 2 numbers each. |
| 1.0.1 | The same calculation, with the L (letter) and N (number) notation and the comparison with other formats. |
| **1.0.2** | 16 characters in four equal groups; type and check pair in the first one; a key per project and a type registry. |

![From construction to 1.0.2](imagens/en/02-evolucao.svg)

*Figure 1: what changed in the design and in the result.*

Each choice in 1.0.2 has a reason:

- **A letter and number pair, instead of two numbers.** That gives 234 combinations against 81. It almost triples the types and
  reduces the acceptance of made-up codes from 1 in 81 to 1 in 234.
- **16 characters, instead of 14.** With 14, the new pairs would leave only 0.7 trillion codes per type (234⁵). With 16, there are
  164.2 trillion (234⁶).
- **Letter and number always alternating.** Swapping two neighbors breaks the format, with no calculation. There are also never two
  letters in a row, which prevents words from forming.
- **Type and check pair in the first group.** The type is read at once and allows filtering by the start of the code. The other three
  groups are entirely random, so the last 4 characters make a good short reference. IBAN uses the same idea: country and 2 check
  digits in the first 4 characters.
- **A 2-character check, instead of 4.** With 4, only 0.7 trillion codes per type would remain. The gain would appear only where the
  database is not consulted.
- **A key per project.** Without it, every project would give the same types to the same classes (section 5).

The cost is 2 more characters to type. Also, because the groups are alike, the position does not notice two groups swapped with each
other: that error is left to the check pair alone.

---

## 3. Conventions

The words **MUST**, **MUST NOT**, **SHOULD**, **SHOULD NOT**, **RECOMMENDED** and **MAY**, in bold and capitals, follow BCP 14
([RFC 2119], [RFC 8174]).

| Term | Definition |
| :-- | :-- |
| **L** | An uppercase letter from `A` to `Z` (26 symbols). |
| **N** | A number from `1` to `9` (9 symbols). `0` does not exist, so that it is not confused with `O`. |
| **LN pair** | A letter followed by a number: 234 combinations, from `A1` to `Z9`. |
| **Pair index** | `9 × (letter − 1) + (number − 1)`, with A = 1: from 0 (`A1`) to 233 (`Z9`). Example: in `Q9`, `Q` is the 17th letter, and the index is `9 × 16 + 8 = 152`. |
| **Class** | What the system identifies: an entity, an object, a model, a table. |
| **Type** | The LN pair that represents the class (positions 1 and 2). |
| **Drawable type** | One of the 230 pairs from `A1` to `Z5`, assigned by drawing. |
| **Reserved type** | `Z6`, `Z7`, `Z8` or `Z9`: outside the draw, used when the developer chooses it. It can serve several classes. |
| **Check pair** | The LN pair calculated from the other 14 characters (positions 3 and 4). |
| **Random characters** | The remaining 12 characters (positions 5 to 16). |
| **Data** | The type and the random characters, in that order: 14 characters. |
| **Canonical form** | The 16 uppercase characters, without hyphens. |
| **Type registry** | The project's table that links each class to the type it received. |
| **`‖`** | Joins two texts, one after the other: `"A" ‖ "1"` gives `"A1"`. It is not the logical "or". |
| **Project key** | 32 random bytes drawn once per project, in the `LNLN_CHAVE` variable. It is not a security key. |

**Names kept in Portuguese.** The names below are part of the format and are the same in every implementation. They stay as
they are in any language:

| Name | Meaning |
| :-- | :-- |
| `LNLN_CHAVE` | the variable that holds the project key (*chave*) |
| `LNLN-1.0.2\|tipo\|` and `LNLN-1.0.2\|id\|` | the start of the messages used to draw a type (*tipo*) and an ID |
| `tipos.json` | the type registry file |
| `versao`, `tipos`, `hifen` | version, types, hyphen |
| `classe`, `tipo` | class, type |
| `reservado`, `compartilhado`, `anteriores` | reserved, shared, previous types |
| `TAMANHO_INVALIDO`, `FORMATO_INVALIDO`, `VERIFICADOR_INVALIDO` | invalid length, format, check pair |
| `TIPO_DIFERENTE` | the type is not the expected one (a warning) |
| `TIPO_DUPLICADO`, `TIPO_RESERVADO`, `TIPO_INVALIDO` | duplicate, reserved, invalid type |
| `CLASSE_DUPLICADA`, `CLASSE_INVALIDA` | duplicate, invalid class |
| `ESTRUTURA_INVALIDA` | invalid registry structure |

The class names in the examples are also those of the test vectors: `pedido` (order), `cliente` (customer), `produto` (product),
`pagamento` (payment), `vendas.nota_fiscal` (sales invoice), `reserva` (booking), `chamado` (support ticket), `voucher`, `sistema` (system) and `um`, `dois`, `tres` (one, two, three). A
project uses whatever names it wants, in any language, within the rule in section 5.3.

---

## 4. Format

![Anatomy of an LNLN](imagens/en/01-anatomia.svg)

*Figure 2: anatomy of the identifier.*

| Position | 1–2 | 3–4 | 5–16 |
| :-- | :-: | :-: | :-: |
| Role | type | check pair | random |
| Example | `Q9` | `N5` | `S3F4V6F3Z3K5` |

An odd position is always a letter and an even position is always a number. The common confusions (`O` and `0`, `I` and `1`, `S` and
`5`, `B` and `8`, `Z` and `2`) are settled by the position.

The same rule in ABNF ([RFC 5234]), a formal notation for describing formats. In it, `6pair` means six pairs in a row, and `%x41-5A`
is the range from `A` to `Z` in the ASCII table. Those who prefer can go straight to the regular expression just below:

```abnf
canonical = type check 6pair
display   = type check 3( "-" 2pair )
type      = pair           ; "Z6" to "Z9" are reserved (section 5.5)
check     = pair           ; calculated; never "Z9"
pair      = L N
L         = %x41-5A        ; A–Z
N         = %x31-39        ; 1–9
```

Regular expression of the canonical form:

```
^([A-Z][1-9]){8}$
```

![The 234 pairs](imagens/en/03-pares-ln.svg)

*Figure 3: the letter and number pairs, with the four reserved types.*

---

## 5. Project key and type registry

### 5.1 What the key is for

The type is derived from the class name. Without something of the project's own in that calculation, `pedido` would receive the same
type in every system that adopted this document. The key is that difference: each project gets its own types.

Generating the codes also goes through the key (section 6), but that does not make them more unpredictable: the unpredictability comes
only from the random bytes supplied by the operating system.

![From the key to the code](imagens/en/04-chave-e-registro.svg)

*Figure 4: how the key leads to the type and to the code. The two rows of types were generated with the public test keys.*

**The key is not a security key.** It does not authenticate, authorize, sign or encrypt anything. No guarantee in this document
depends on keeping it secret:

| Guarantee | Where it comes from |
| :-- | :-- |
| Each project has its own distribution of types | **from the key** |
| A drawn type does not belong to two classes | from the type registry (section 5.4) |
| The next code is unpredictable | from 16 random bytes supplied by the operating system for each code (section 6) |
| A code does not represent two things | from the uniqueness constraints in the database (section 9) |
| Only those allowed see the record | from the system's authorization (section 10) |

Anyone who knows the key can calculate which type a class name tends to receive. They cannot predict codes, and the type already
appears in every issued code.

### 5.2 Rules for the key

- The project **MUST** define `LNLN_CHAVE` with 32 bytes from a cryptographically secure generator, written as 64 hexadecimal digits,
  uppercase or lowercase: `^[0-9A-Fa-f]{64}$`. A key with a space or any other character **MUST** be refused.
- Each project **MUST** have its own key and **MUST NOT** copy it from another one.
- Without a valid key, drawing and generation **MUST** fail. There **MUST NOT** be a default value, because it would make every project
  repeat the same types.
- The key **SHOULD** live only in `.env`, outside the repository. The reason is not secrecy: if versioned, it would be copied along with
  the code to the next project. `.env.example` carries only the name, without a value.
- The key **MUST NOT** be the same as that of any security function, such as the framework's secret key, and **MUST NOT** be used to
  sign, encrypt or authenticate.
- The key **MUST NOT** appear in error messages. It is not secret, but this avoids scattering it across logs and protects anyone who has
  put a real secret there by mistake.
- Validating a code **MUST NOT** require the key. A browser or another system checks the code without it.
- The test key published in the vectors **MUST NOT** be used in any system.

**Changing, losing or disclosing the key.** Nothing already assigned changes, because the key only takes part in the drawing. The
validity of a code is checked in the code itself (section 8.1):

| | Effect |
| :-- | :-- |
| Types already registered | none: those in the registry apply |
| Codes already issued | none: they remain valid |
| New classes | drawn with the new key, without repeating any type in the registry |
| New codes | generated with the new key, in the same types |
| Collision between new and old codes | still blocked by the `UNIQUE` constraint (section 9.1) |

What needs a backup is the **registry**, not the key. Section 5.7 deals with losing it.

### 5.3 Drawing the type

`HMAC` is HMAC-SHA256 ([RFC 2104]) with the 32 bytes of the key. The text is encoded in UTF-8 and the result is read as a 256-bit
integer, most significant byte first. Appendix D.1 shows the calculation with numbers.

```
input: key, class, registry
if the class is already in the registry: return the type it has and stop
for t = 0, 1, 2, …
    n    ← HMAC(key, "LNLN-1.0.2|tipo|" ‖ class ‖ "|" ‖ t)
    type ← pair with index (n mod 230)
    if the type is free in the registry: record class → type and stop
    if it already has an owner: warn and go on to the next t
```

- `t` is written in decimal. The index goes from 0 to 229, from `A1` to `Z5`, so a reserved type is never drawn.
- The class name **MUST** follow `^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$`, such as `pedido` or `vendas.pedido`.
- When the 230 run out, the engine **MUST** fail. It **MUST NOT** resort to the reserved types on its own: that decision belongs to the
  developer (section 5.5).
- The first attempt (`t = 0`) depends only on the key and the name. The order of registration matters when that type is already taken:
  with 18 classes, the chance that this has happened to at least one of them is about 50%.
- Two people registering different classes on separate branches may draw the same type, because neither sees the other's registry. When
  that happens, the check in section 5.6 reports it.

### 5.4 The registry: what has already been assigned

The registry is the table of types in use. It is what **prevents** the collision. The warning in section 5.3 only reports that there
was a detour.

By default, it is a JSON file in the project, versioned together with the code:

```json
{
  "versao": "1.0.2",
  "hifen": true,
  "tipos": [
    {"classe": "pedido", "tipo": "Q9", "hifen": false},
    {"classe": "cliente", "tipo": "A2"},
    {"classe": "sistema", "tipo": "Z9", "reservado": true}
  ]
}
```

- Once written, the registry is the **only source** of the type. The system **MUST NOT** recalculate the type from the key in order to
  interpret a code.
- A class **MUST** have a single **current** type, the one it uses to generate. Those it had before, because the registry was lost
  (section 5.7), stay in the `anteriores` field and remain taken.
- A drawable type **MUST** belong to a single class. The only exception is a rebuilt registry in which it already appeared in several:
  all of them receive the mark `"compartilhado": true` (section 5.7). Reserved types can serve several classes.
- The `hifen` field is optional and concerns display only (section 11.4). It is the only part of the registry that can change after
  being written.
- The registry only grows. A type **MUST NOT** be changed, removed or reused, not even after the class ceases to exist. The only
  exception is an entry that conflicted with one from another branch and has not issued any code yet (section 5.6).
- Assigning a type **MUST** be an exclusive operation: lock, reread the registry, choose, write and release. Without the lock, two
  simultaneous registrations could erase each other. Each implementation chooses how to guarantee this.
- The type describes the class, not the state: `pedido`, not `pedido_pago` (paid order).
- Registering a class is a development step. The running system only reads the registry.
- All environments of the project use the same registry. The key **MAY** be different in each one.
- A project that has already assigned types by other means **MUST** include them in the registry before drawing the first new type.

**Registry in the database.** A project **MAY** keep the registry in a table, with a uniqueness constraint on the current type of each
class and on the drawn types. The `lnln_tipo` model is in [`lnln.sql`](referencia/sql/lnln.sql). The implementations in this project
work with the file; with the table, writing is up to whoever adopts it.

### 5.5 Reserved types

Of the 234 pairs, **230 are drawable** (`A1` to `Z5`) and **4 are reserved**: `Z6`, `Z7`, `Z8` and `Z9`. Using the reserved types **is
not forbidden**: they just do not enter the draw. They are the project's slack in case the 230 run out, and the developer **MAY** use
them earlier, if they wish.

| | Drawable, `A1` to `Z5` | Reserved, `Z6` to `Z9` |
| :-- | :-- | :-- |
| How the type is assigned | drawn with the project key | registered directly, by the developer's choice |
| How the ID is generated within the type | **drawn with the project key** | **drawn with the project key** |
| Classes per type | only one | **one or several** |
| Mark in the registry | none | `"reservado": true` |
| Where the code is written | in the class table | in the class table **and in the single table** (section 9.2) |

- The mark **MUST** be present. Without it, the check refuses the registry, so that a reserved type does not slip in by mistake in a
  manual edit.
- When giving out a reserved type that already serves another class, the engine **SHOULD** warn, but **MUST NOT** prevent it.
- Once assigned, the type of the class does not change, as with any other.
- Only the choice of the type dispenses with the key. Once the type is defined, each ID **MUST** be drawn with `LNLN_CHAVE`, within the
  234⁶ codes of that type, as in section 6. Without the key, it is possible to register the class under a reserved type, but it **MUST
  NOT** be possible to generate codes for it.
- Validation is the same as for any other type.
- Classes that use the same reserved type share the same space of codes. Therefore, every code of a reserved type **MUST** also go into
  the single table, **from the very first one**, even if it still has only one class. When the second class arrives, the codes of the
  first will already be there.

### 5.6 Mandatory check

The engine **MUST** check the entire registry when opening it and before writing it, and **MUST** refuse a registry with any problem:

| Error | What happened |
| :-- | :-- |
| `TIPO_DUPLICADO` | The same drawable type, current or previous, belongs to two classes that do not all have the mark `"compartilhado": true` (section 5.7). |
| `CLASSE_DUPLICADA` | The same class appears more than once. |
| `TIPO_RESERVADO` | A class uses `Z6` to `Z9` without the mark, or the mark is on an ordinary type. |
| `TIPO_INVALIDO` | The type is not an LN pair. |
| `CLASSE_INVALIDA` | The class name breaks the rule in section 5.3. |
| `ESTRUTURA_INVALIDA` | The file or an item departs from the structure below. |

**Structure of the registry.** A field that is not in the table is refused:

| Where | Field | Required | Accepted value |
| :-- | :-- | :-: | :-- |
| Root | `versao` | yes | `"1.0.2"` |
| Root | `tipos` | yes | list of items, which may be empty |
| Root | `hifen` | no | `true` or `false` |
| Item | `classe` | yes | text, under the rule in section 5.3 |
| Item | `tipo` | yes | text, with an LN pair |
| Item | `hifen` | no | `true` or `false` |
| Item | `reservado` | no | only `true`; otherwise, the field is absent |
| Item | `compartilhado` | no | only `true`; otherwise, the field is absent |
| Item | `anteriores` | no | list of texts with at least one type, without repetition and without the current type |

**Order of the errors.** Errors are reported in the order of the items:

- An error in the root gives only `ESTRUTURA_INVALIDA`, and the items are not checked. An item with the wrong structure gives that error
  and is not compared with the others.
- In each item, the order is `CLASSE_INVALIDA`, `CLASSE_DUPLICADA`, `TIPO_RESERVADO` and, for the current type and each previous one,
  `TIPO_INVALIDO` and `TIPO_DUPLICADO`.
- `TIPO_RESERVADO` looks only at the current type, and only if it is an LN pair.
- `TIPO_DUPLICADO` compares classes with different names. The same class repeated with the same type gives only `CLASSE_DUPLICADA`.

The check **SHOULD** also run in the project's automated tests. That is where a conflict appears between two branches that registered
different classes with the same type. In that case, the class that has not issued any code yet is removed from the file, by hand, and
registered again. If both have already issued codes, they **MUST NOT** be removed: the type becomes shared (sections 5.7 and 9.2).

The engine **MUST** offer, in any language, these seven operations on the registry:

| Operation | What it does |
| :-- | :-- |
| Create the key | shows a new key for `.env` (section 5.2) |
| Start | creates the empty registry; refuses if the file already exists |
| Register | gives a type to each new class, by drawing or by choosing a reserved one (sections 5.3 and 5.5) |
| Set the display | with or without hyphens, in general or per class (section 11.4) |
| List | shows the class, the type and the marks |
| Check | fails if there is any error from the table above |
| Rebuild | recomposes a lost registry from the stored codes (section 5.7) |

The file is the same in every language. A project **MAY** start the registry with one implementation and continue with another.

### 5.7 Lost registry

Without the file, the engine has no way of knowing whether the project is just starting or the registry has disappeared. It **MUST**
therefore stop and ask for a decision, and **MUST NOT** start a new registry on its own. The ways out, in this order:

1. **Recover** the registry from the repository or from a backup. It comes back whole, and nothing else is needed.
2. **Rebuild** it from the codes already stored, if the registry no longer exists anywhere. The first 2 characters of the codes in each
   table are the types of the class. The key is not needed.
3. **Create a new one**, if there is neither a registry nor any codes. With no stored codes, there is nothing to collide with.

The Rebuild operation receives pairs of class and code. In place of the code, the first 2 characters are enough, and one of each type
found in the table suffices. It **MUST** refuse an invalid code and **MUST NOT** write over a registry that already exists. A reserved
type receives the `reservado` mark, even if it is in several classes; the `compartilhado` mark is only for drawable types.

When rebuilding, the engine points out what depends on the developer and **MUST NOT** write anything while any doubt remains:

| What the class table shows | Result |
| :-- | :-- |
| A single type | goes back into the registry |
| More than one type, because of an earlier loss | the developer says which one remains in use; the others go into `anteriores` |
| A drawable type that is also in another class | the developer confirms; the classes receive the `compartilhado` mark and start using the single table |
| No codes | the class is registered again, by drawing |

Rebuilding is **RECOMMENDED**, and not a condition for the system to work. The old codes remain valid, unique and findable without the
registry. What stops is the assignment of new types and the generation of codes.

### 5.8 The degree of strictness and its reasons

The rules in this document are strict when **assigning** and tolerant when **reading**:

| Moment | Rule | Reason |
| :-- | :-- | :-- |
| Assigning a new type | strict: a drawn type never repeats | It is cheap to guarantee: it happens once per class. An error here follows every later code. |
| Writing a code | strict: valid structure and unique code | It is the last barrier. A wrong or repeated code in the database has no simple fix. |
| Reading, typing and searching | tolerant: the structure decides, and the type only warns | Refusing by type would block real codes after a loss of the registry, with no security gain. |
| Missing registry | stop and ask | Going on silently could repeat types. Blocking everything would prevent even reading what already exists. |

**Why the type does not invalidate.** The type is an indication of the class, not a proof. If a registry is lost and `pedido`, which was
`Q9`, receives `B3`, both types come to coexist in the same table, and every code remains correct. A strict rule would refuse the old
ones, which exist and are legitimate.

**Why this does not weaken security.** The type is written in the code itself, and the check pair calculation is public. Anyone wishing
to get past that check would only need to use a code of the right type. What protects the record is authorization, and the difficulty of
guessing a code is the same (section 10). What is lost is conformity: a customer code typed on the orders screen is no longer refused at
once; it receives a warning and is not found in the search.

**Why not a single table for everything.** It would guarantee uniqueness even without the registry, but it would cost one more write per
record and store each code twice. With different types, two codes are never equal. The single table is only needed where the type
repeats.

---

## 6. Generating the identifier

```
input: key, type (read from the registry, whether drawn or reserved)
rnd    ← 16 bytes from the operating system's secure generator
n      ← HMAC(key, "LNLN-1.0.2|id|" ‖ type ‖ "|" ‖ rnd in lowercase hexadecimal) mod 234⁶
random ← n in base 234, with 6 digits, from most to least significant;
         each digit is the LN pair with the same index
code   ← type ‖ check(type ‖ random) ‖ random
```

- The type **MUST** be an uppercase LN pair (`^[A-Z][1-9]$`). A lowercase or malformed type **MUST** be refused, not corrected.
- The random bytes **MUST** come from a cryptographically secure generator, provided by the operating system, and **MUST NOT** be stored.
- Among the random characters, `Z9` is an ordinary pair.
- The code **MUST NOT** be derived from personal data, the date or the primary key.
- Once issued, the code **MUST NOT** change or be reused.

---

## 7. Check pair

### 7.1 Calculation

Each letter is worth its order in the alphabet (`A` = 1 … `Z` = 26) and each number has its own value. The 14 data characters are
multiplied by the weights below, in the order of positions 1, 2 and 5 to 16:

```
WEIGHTS = (46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202)

r     ← (Σ WEIGHTS[i] × value(data[i])) mod 233
check ← pair with index r
```

![Calculating the check pair](imagens/en/05-calculo-verificador.svg)

*Figure 5: the calculation for the example.*

The modulus is 233 because it is the **largest prime number** that fits in the 234 pairs. The remainders go from 0 (`A1`) to 232
(`Z8`), so `Z9` is never issued as a check pair. This has nothing to do with the reserved types: `Z6`, `Z7` and `Z8` are ordinary check
pairs.

### 7.2 The weights are the same in every project

The weights and the modulus **MUST NOT** be changed or derived from the key. This way, any implementation validates any code, including
in the browser and in database constraints.

Hiding them would not bring security either. The calculation is linear. With 13 codes of the same type, provided they are independent of
one another, one can find the 12 weights of the random characters and the fixed share of that type, which is already enough to build
valid codes of it. With 14, of varied types, one can find all the weights.

The weights were chosen among 2,000 candidates drawn with a fixed seed. The set kept was the one that lets through the fewest of the
errors that mathematics cannot eliminate. The procedure is in [`escolher_pesos.py`](ferramentas/escolher_pesos.py).

### 7.3 Checking with a single sum

For database constraints, the same test fits in one calculation. With the weights 224 and 232 in positions 3 and 4:

```
(Σ weight[i] × value(character[i]) + 10) mod 233 = 0,   and the pair in positions 3 and 4 is not "Z9"
```

The `+ 10` comes from the index of the check pair, which is subtracted from the sum. With letter L and number N:

```
−[9 × (L − 1) + (N − 1)] = −9L − N + 10 ≡ 224L + 232N + 10 (mod 233)
```

In a database, it is common to use the ASCII code of the character instead of its value. The calculation is the same, and the constant
goes from 10 to 25.

---

## 8. Validation and error detection

### 8.1 Order

The validator **MUST** normalize the input (section 11.3), apply the steps in this order and report the first error:

| # | Step | Error |
| :-: | :-- | :-- |
| 1 | It has 16 characters | `TAMANHO_INVALIDO` |
| 2 | Letters and numbers are in the right positions | `FORMATO_INVALIDO` |
| 3 | The check pair matches | `VERIFICADOR_INVALIDO` |

Once the three steps are passed, the code is **valid**. If the screen expects a class and the registry is available, the validator
**SHOULD** compare the type and, if it is another one, return the warning `TIPO_DIFERENTE`. The warning **MUST NOT** invalidate the code
or prevent the search (reasons in section 5.8). The previous types of the class count as its own.

The expected type **MAY** be a single one or a list. The comparison only happens with a valid code; with an invalid one, the error of the
step applies. With an empty list, the warning is always `TIPO_DIFERENTE`. A lowercase or malformed expected type is a mistake of the
program, not of the person typing: the validator **MUST** refuse it.

The check pair is recalculated from the other 14 characters of the code itself, with the same weights in every project. No step
therefore consults the database or requires the key, and all of them can run while the person types. Validating in the browser **MUST
NOT** replace validation on the server.

**Valid does not mean existing, nor allowed.** These are three different questions:

| Question | Who answers |
| :-- | :-- |
| Is the code well formed and free of typing errors? | the code itself, through the steps above |
| Does it exist, and does it belong to this class? | the search in the class table |
| May the person asking see it? | the system's authorization (section 10) |

The converse is guaranteed: **every existing code is valid**, even if it was generated with an earlier key. The `CHECK` constraint only
lets a valid code into the database, and `UNIQUE` does not let the same code in twice. Neither of them uses the key.

### 8.2 What each barrier catches

![Two barriers](imagens/en/06-camadas.svg)

*Figure 6: the position blocks a good part of the errors with no calculation; the check pair gets the rest.*

These are detected **always**, by proof (Appendix A):

- any error in a single character;
- any two characters swapped with each other, neighbors or not;
- one character skipped and an extra one typed at another point.

Two wrong characters get through in 0.08% of cases. Two swapped groups get through in 0.43%.

### 8.3 Comparison with known check digits

![Known check digits](imagens/en/07-verificadores-mercado.svg)

*Figure 7: errors that go unnoticed when the format does not help.*

In the table, the error replaces a letter with a letter or a number with a number, and only the check can report it. That is why LNLN's
two wrong characters appear as 0.32%, and not as the 0.08% of section 8.2, which counts any typing error: there, the position blocks the
rest.

| Check | 1 wrong character | 2 neighbors swapped | 2 wrong characters | Made-up code |
| :-- | --: | --: | --: | --: |
| Luhn, cards | 0% | 2.2% | 11.1% | 10.0% |
| EAN-13, barcode | 0% | 11.1% | 11.1% | 10.0% |
| Crockford, modulo 37 | 0% | 0% | 2.8% | 2.7% |
| Brazilian IBAN, modulo 97 | 0% | 0% | 0.93% | 1.03% |
| CPF (Brazilian taxpayer number), modulo 11 | 0.18% | 0.15% | 0.32% | 1.0% |
| **LNLN, modulo 233** | **0%** | **0%** | **0.32%** | **0.43%** |

The values are exact, by counting every case, except those for CPF, which are simulated. In CPF, a remainder below 2 becomes 0, and that
is why some simple errors get through. In IBAN, the `BR` prefix is fixed and was left out of the errors.

The check pair is a filter against mistakes, not a protection. Every accepted code **MUST** still be looked up in the database, with
authorization.

---

## 9. Uniqueness and collisions

### 9.1 Rule

Uniqueness **MUST** be guaranteed by the database, with a `UNIQUE` constraint. The system **MUST** insert and, if the constraint
refuses, generate another code and try again. The **RECOMMENDED** limit is 5 attempts. The system **MUST NOT** query first and insert
later: two simultaneous requests would both get past the query.

If a transaction is already open, each attempt **MUST** sit in a savepoint (`SAVEPOINT`), and the refusal undoes only back to it. In some
databases, such as PostgreSQL, a refused insert invalidates the whole transaction: without the savepoint, the new attempt would fail, and
undoing everything would erase what the system had already done.

### 9.2 One code, one thing: the single table

A code **MUST NOT** represent two things. The `UNIQUE` constraint applies within one table, and each class usually has its own. It
compares the 16 characters, and the type is part of them:

| Situation | Can the code repeat? |
| :-- | :-- |
| Same table, same type | no: `UNIQUE` refuses it |
| Same table, with the class having changed type | no: the start is different, and `UNIQUE` covers both |
| Different tables, different types | no: the start is different |
| Different tables, **same type** | **yes**, if nothing else is done |

The last case exists in reserved types used by several classes and in types marked as `compartilhado`. With 1 million records in each of
two tables, the chance of there being any equal code between them is 0.6%; with 100 thousand, 0.006%. It is small, but not zero, and the
effect would be one code leading to two records.

For these types, the project **MUST** keep a **single table** of issued codes, with the code as primary key and the class it belongs to.
The `lnln_emitido` model is in [`lnln.sql`](referencia/sql/lnln.sql). Writing follows these steps:

```
1. generate the code
2. in the same transaction: insert into the single table and then into the class table
3. if either insert is refused because the code is repeated: undo only those two and go back to step 1
```

- Both writes **MUST** be in the same transaction. This way, no code is left in only one of them.
- The class table **SHOULD** have a foreign key to the single table, so that the step is not skipped. The two columns **MUST** have the
  same form, text or integer (section 11.1): between different forms, the foreign key does not work and the codes cannot be compared.
- The database does not scan the table: the primary key is a sorted index, and the lookup goes straight to the point where the code would
  be. It compares only the characters, whatever the class.
- The single table also answers which class a code belongs to when its type repeats.
- If the type came to be shared when codes already existed, all the existing ones **MUST** enter the single table before new ones are
  generated. A code that is already repeated shows up at that moment, and the project chooses which of the two records gets another one.
- Classes with a type of their own do not need the single table.

### 9.3 How often it happens

Each type has 234⁶ = **164,170,508,913,216** codes.

| Records of the same type | Chance that some collision has already occurred | Expected retries, in total |
| --: | --: | --: |
| 100 thousand | 0.003% | 0.00003 |
| 1 million | 0.30% | 0.003 |
| 10 million | 26.3% | 0.3 |
| 15.1 million | 50% | 0.7 |
| 100 million | ≈ 100% | 30 |

Even with 100 million records, there are about 30 retries over the entire life of the system.

### 9.4 Comparison

![Chance of collision](imagens/en/08-colisoes.svg)

*Figure 8: how many codes each format issues before a collision becomes likely.*

| Format | Records for a 50% chance of some collision |
| :-- | :-- |
| Locator of 6 letters or numbers (36⁶) | 55 thousand |
| **LNLN, per type** | **15.1 million** |
| UUID v7, generated in the same millisecond, with 74 random bits | 162 billion |
| ULID, generated in the same millisecond | 1.3 trillion |
| UUID v4 | 2.7 × 10¹⁸ |
| NanoID with 21 characters | 1.1 × 10¹⁹ |

The formula is that of the birthday paradox, checked by simulation in a smaller space: in 1,000 rounds at the 50% point, a collision
occurred in 50.9%.

---

## 10. IDOR and BOLA: what the identifier does and does not do

### 10.1 What they are

IDOR (*Insecure Direct Object Reference*) and BOLA (*Broken Object Level Authorization*, the first item in the
[OWASP API Security Top 10]) describe the same problem: the system hands over or changes a record just because someone supplied its
identifier.

Three ingredients are needed, according to [OWASP][OWASP IDOR]:

1. an **object**, such as an order or a document;
2. a **reference** to it, be it a number, UUID, LNLN or file name;
3. the **lack of a check** on who may access it.

LNLN only touches the second. **The flaw is in the third**, and that is the only place where it is fixed.

### 10.2 Authentication is not authorization

| | Authentication | Authorization |
| :-- | :-- | :-- |
| Question | **Who are you?** | **May you do this, with this record?** |
| Example | login with a password, code on the phone | Ana may see Ana's order, and not Bruno's |
| When it happens | on entry; afterwards, the session proves it | **on every access, for each record** |
| Usual HTTP response on failure | `401` | `403`, or `404` so as not to reveal that the record exists |
| Who provides it | the login system | the system's rules |
| Does LNLN do it? | **no** | **no** |

In a hospital, the front desk checks the ID of whoever comes in: that is authentication. It does not give the person the right to open
any patient's chart: that is authorization. The chart number only says **which** folder. LNLN is that number.

IDOR almost always happens with an **authenticated** person. Ana signed in with the correct password, and the system forgot to ask
whether the order was Ana's. That is why "the page requires login" does not answer the question.

### 10.3 The same flaw, with any identifier

The query below is vulnerable with a sequential number, with an LNLN and with a UUID:

```sql
-- WRONG: hands the record to whoever knows the code
SELECT * FROM orders WHERE code = :code;
```

The fix is not in the order code. It is in the second condition:

```sql
-- RIGHT: only finds what belongs to the person asking
SELECT * FROM orders WHERE code = :code AND customer_id = :session_customer;
```

- `:session_customer` **MUST** come from the session, on the server. If it comes from the URL, the form or the request body, the attacker
  chooses it, and the flaw remains.
- The rule applies to **every** operation that receives a code: view, change, delete, export, download an attachment and run an
  administrative action.
- When permission depends not on the owner but on a team, company or position, the condition changes, not the requirement.

### 10.4 What the identifier adds: search space

Unable to deduce the next code, the attacker is left with trying at random:

![Guesses until a hit](imagens/en/09-tentativas.svg)

*Figure 9: guesses needed with 1 million records, on a logarithmic scale.*

The table shows the average time to hit **some** existing record, according to the speed the system allows:

| Records of the type | Guesses, on average | 10 per second | 1,000 per second | 100 thousand per second |
| --: | --: | --: | --: | --: |
| 10 thousand | 16.4 billion | 52 years | 190 days | 1.9 days |
| 100 thousand | 1.64 billion | 5.2 years | 19 days | 4.6 hours |
| 1 million | 164 million | 190 days | **1.9 days** | **27 minutes** |

The calculation assumes an attacker who knows the format, the type and how the check pair is calculated. Being public, the check pair
**does not count** as a barrier. The more records there are, the easier it is to hit one.

The time is an average, not a guaranteed period: the chance of a hit is 10% at about one tenth of it and 50% at about 70%.

Read the table from left to right: **the same code that holds out for years falls in hours when nothing limits the attempts.** LNLN alone
is not enough even to make it difficult. What it does is make the attack bulky enough to be noticed and blocked.

### 10.5 Limiting and observing: what makes the search visible

With a sequential number, reading a thousand records of others takes about a thousand requests, all with a normal response. With LNLN,
reaching **one** takes, on average, 164 million misses in a table of 1 million. The contrast is only worth something if someone counts
the misses.

**Minimum limit.** Screens and APIs that receive codes **MUST** limit attempts per user and per origin. As an order of magnitude, at 10
misses per minute, a single origin would take 31 years to hit one record among 1 million. With a thousand origins at the same time it
would be 11 days. The limit per origin alone does not contain a distributed attack, and therefore it **MUST** be accompanied by an alert
on the total number of failures.

**Minimum observation.** The system **MUST** log, with date, user, origin and route:

| Event | What it usually indicates |
| :-- | :-- |
| Code with `VERIFICADOR_INVALIDO` | a typing mistake; in large volume, it is also a search |
| Code that is **valid but nonexistent** | **guessing**, when it repeats: an ordinary mistake rarely gets past the check pair |
| Existing code, **without permission** | a code that leaked or was passed on, or someone testing the authorization |

This is where the check pair helps: it separates those who got one letter wrong from those who are generating codes. An isolated case
proves nothing, because the record may have been deleted. Repetition is the signal.

The internal log distinguishes the three events, but the **response to the person asking** **SHOULD** be the same for an invalid code, a
nonexistent one and one without permission. If the last two differ, the response itself confirms which codes exist. The response for an
invalid code reveals nothing, because the calculation is public, but it is included in the rule so that there is only one response. The
warning about a typing error belongs to the screen, before sending.

**What none of this notices.** Whoever already has someone else's code, seen on a receipt, in an email or in a link, hits it on the first
attempt. There is no volume to notice. Only authorization blocks that case.

### 10.6 The minimum acceptable set

A system follows this document when it fulfills the five items, in **every** input that receives an identifier: route with a UUID, search
by LNLN, form, API and import. The first one is what fixes IDOR and BOLA; the others reduce the damage and give warning.

| # | Item | Role |
| :-: | :-- | :-- |
| 1 | Authorization checked on the server, on every access to a record | **fixes the flaw** |
| 2 | Automated test that tries to open another person's record | keeps the flaw from coming back |
| 3 | No sequential number exposed: UUID v4 in routes and LNLN for people (section 1.4) | takes away the ready-made list |
| 4 | Limit on attempts | makes the search slow |
| 5 | Log and alert for nonexistent codes and denied accesses | makes the search visible |

Whoever can only do one **MUST** do the first. Item 3 without item 1 **MUST NOT** be presented as protection.

**The test in item 2** fits in any language and any framework:

```
1. create Ana and Bruno
2. create an order of Bruno's and keep its UUID and LNLN
3. sign in as Ana
4. with the UUID, try to view, change and delete Bruno's order; with the LNLN, search for it
5. the test passes if all four responses are refusals and the order is unchanged
6. sign in as Bruno: the order must open by UUID and appear in the search by LNLN
```

Step 4 uses the **real** identifiers, on purpose: the test assumes they have already leaked. Step 6 confirms that the refusal came from
the permission, and not from a broken route.

### 10.7 Other rules

- A code **MUST NOT** grant access by itself. [RFC 9562] says the same of UUIDs: they must not be used as a credential, whose mere
  possession grants access.
- In a search by LNLN, the class **MUST** come from the screen or from the single table, and **MUST NOT** be deduced from the type in the
  code. A generic search that chose the table by the type could open the wrong table and check the wrong permission.
- Links that give access without a login **MUST** use a token of their own, long and with an expiry date.
- The code shows the type to anyone who knows the registry. If not even that may appear, use a UUID.

---

## 11. Storage, display and input

### 11.1 Storage

The default is text, in `CHAR(16)`. The same code **MAY** be stored as an integer, if there is a reason to. The form applies to the whole
column, with a fixed size in all of its records:

| Form | Column | What is stored | Size of the data | When to use |
| :-- | :-- | :-- | --: | :-- |
| Canonical text | `CHAR(16)` ASCII | `Q9N5S3F4V6F3Z3K5` | 16 bytes | **Default**: readable in the database, no conversion and easy to search by its start. |
| Compact integer | `BIGINT` | `25069123430590216` | 8 bytes | Optional: in very large tables, when the cost of the column must be reduced. |

Text takes one byte per character. The integer fits in half of that because each letter and number pair becomes a single value, from 0 to
233, and because the check pair is not stored. The conversion loses nothing. Each database may add a small cost of its own.

- Both forms **MUST** have the constraints `UNIQUE`, which guarantees uniqueness, and `CHECK`, which guarantees the structure.
  Validations in the application do not cover imports or direct writes.
- For text, `CHECK` verifies the positions and the sum in section 7.3. For the integer, which does not store the check pair, it verifies
  only the range: from 0 to 234⁷ − 1 or, for one type, from `index × 234⁶` to `(index + 1) × 234⁶ − 1`.
- The text column **MUST** distinguish uppercase from lowercase, with a binary or ASCII collation. Some databases do not distinguish them
  by default, and the regular expression in section 4 would accept lowercase.
- Including the type in the `CHECK` is **RECOMMENDED**: it prevents an import from writing the code of one class into the table of another.
  If the class has codes of more than one type, remove that part.
- If the project's tool creates `VARCHAR(16)`, the result is equivalent, provided that the `CHECK` constraint exists, because it is what
  guarantees the exact 16 characters, and that the column distinguishes uppercase from lowercase.
- Writing is **always without hyphens**. The form with hyphens **MUST NOT** be stored, whatever the display setting.
- LNLN **adds** 16 bytes per record (8 as an integer), plus the index, because it lives alongside the UUID. That is the cost of having a
  code that people can read.

The compact integer holds the type and the random characters. The check pair is recalculated on reading:

```
integer = index(type) × 234⁶ + (random characters read in base 234)
```

The largest value fits in 56 bits, and `BIGINT` has 64. Use an exact 64-bit integer: the value can exceed 2⁵³, the limit beyond which
floating point rounds. The risk is real in languages that store every number as floating point and in many JSON readers. In those cases,
transmit the integer as text.

The ready-made constraints are in [`lnln.sql`](referencia/sql/lnln.sql).

### 11.2 Relation to the primary key

The LNLN is a column of its own, next to the primary key, and does not replace it:

| Current primary key | What to do |
| :-- | :-- |
| UUID v4 | Keep it, including in routes, and add the LNLN for people. |
| Sequential | Keep it for relationships only. Add a UUID v4 for routes and the LNLN for people. |

The sequential primary key **MUST NOT** appear in screens, links or APIs. If it does, the LNLN loses its purpose.

### 11.3 Display and input

- Display the code in a monospaced font, with a copy button, with or without hyphens according to section 11.4.
- As a short reference between people, use the **last 4** characters. The start repeats among records of the same type.
- Before validation, the input **MUST** be normalized in two steps, in this order: remove everything that is not an ASCII letter or number
  (`A`–`Z`, `a`–`z` and `0`–`9`) and convert what is left to uppercase. This way, lowercase, spaces, hyphens and any symbol typed by
  mistake do no harm.
- The order matters: in some languages, conversion to uppercase turns `ſ` into `S` and `ß` into `SS`.
- `0` is kept so that it is refused as an error, and not silently discarded. A null input counts as empty text.
- The system **MAY** suggest valid codes one character away, checking them in the database, but **MUST NOT** correct on its own. A
  suggestion replaces a single character with another of the same kind, letter for letter or number for number, in the order of the
  positions and of the alphabet. There are suggestions only when the error is `VERIFICADOR_INVALIDO`; in the other cases, the list is
  empty.

### 11.4 Deployment setting: display with or without hyphens

The hyphen appears at three moments, and only one of them is configurable:

| Moment | Rule | Configurable |
| :-- | :-- | :-: |
| **Input** (what the person types or pastes) | accepts with and without hyphens | no |
| **Writing** (what goes to the database) | always without hyphens | no |
| **Display** (what the page shows) | with hyphens by default; can be switched to no hyphens | **yes** |

Each deployment chooses the display. The implementation **MUST** provide two fields for this:

| Field | Where it is in the registry | Values | If missing |
| :-- | :-- | :-- | :-- |
| **General** | `hifen`, in the root | `true` or `false` | `true`: with hyphens |
| **Individual** | `hifen`, in the class | `true` or `false` | follows the general one |

The individual setting prevails over the general one, both ways: with the general one set to no hyphens, a class can show hyphens, and
vice versa. In the example in section 5.4, the project shows hyphens, except in `pedido`:

| Class | General | Individual | On screen | In the database |
| :-- | :-: | :-: | :-- | :-- |
| `pedido` | with | without | `Q9N5S3F4V6F3Z3K5` | `Q9N5S3F4V6F3Z3K5` |
| `cliente` | with | not set | `A2C1-Z2D6-Q6H8-Z5Q8` | `A2C1Z2D6Q6H8Z5Q8` |

- The setting **MUST** affect the display only. Writing, searching, comparing and uniqueness always use the canonical form, without
  hyphens.
- The input **MUST** accept both forms, whatever display is chosen.
- The setting **MAY** change at any time. No stored code is altered.
- If the screen does not supply the class, the engine looks for it by the type in the code, among the current and previous types. If only
  one class has that type, its setting applies. If none or more than one has it, the general one applies.
- In a type with several classes, reserved or shared, each class has its own setting, and the screen **MUST** supply the class.
- **RECOMMENDED**: with hyphens where people read, dictate or type; without hyphens where space is short or the code is copied into
  another system.

With the registry in the database, the individual field is the `hifen` column of `lnln_tipo`, where `NULL` follows the general one. The
general one stays in the project's configuration.

---

## 12. Comparison with known formats

![Capacity of the formats](imagens/en/10-espaco-amostral.svg)

*Figure 10: capacity, length of the text and space in the database.*

| Format | Composition | Characters, without hyphens (with) | Bytes | Sorts by date | Type | Check |
| :-- | :-- | --: | --: | :-: | :-: | :-: |
| Sequential | counter | few | 4 or 8 | yes | no | no |
| **LNLN** | type + 47 random bits + check pair | **16** (19) | **16** or 8 | no | **yes** | **yes** |
| TSID | 42 bits of time + 22 of node or random | 13 | 8 | yes | no | no |
| Snowflake | 41 bits of time + 10 of node + 12 of sequence | up to 19 | 8 | yes | no | no |
| NanoID | 126 random bits | 21 | 21 | no | no | no |
| ULID | 48 bits of time + 80 random | 26 | 16 | yes | no | no |
| KSUID | 32 bits of time + 128 random | 27 | 20 | yes | no | no |
| UUID v7 ([RFC 9562]) | 48 bits of time + up to 74 random (fewer, if some of them become a counter) | 32 (36) | 16 | yes | no | no |
| UUID v4 ([RFC 9562]) | 122 random bits | 32 (36) | 16 | no | no | no |

The "Bytes" column considers the usual way of storing each one: binary for UUID, ULID and KSUID, integer for Sequential, TSID and
Snowflake, and text for NanoID. For LNLN, it is 16 as text or 8 as an integer.

**Use LNLN** as an internal ID, in databases with up to tens of millions of records per type, when people read, dictate or type the code.

**Use another format** when:

- nobody needs to read, dictate or type the code: UUID v4 has a much larger search space and comes ready-made in almost every language;
- it is not possible to limit attempts or observe misses: UUID v4;
- there are billions of records per type, or generation in many databases that will later be merged: UUID v7 or v4;
- the creation order needs to be in the code itself: UUID v7, ULID or Snowflake;
- the code has to be impossible to guess by itself, without authorization: a token with at least 128 random bits.

---

## 13. Versioning

- This is the final text of version 1.0.2. The format, the weights, the modulus, the HMAC messages and the four reserved types are frozen.
- A change that alters issued codes, or the way they are validated, **MUST** receive a new major version and produce codes that can be
  told apart from the current ones.
- The 14-character codes issued during construction are not LNLN 1.0.2. Their length tells them apart. The system that issued them **MAY**
  keep accepting them with the old validator.

---

## 14. Implementations

### 14.1 Requirements

An implementation **MUST** fulfill all the requirements in this table, in any language. The complete rule is in the section indicated; the
table only summarizes it, to serve as a checklist.

| Part | Requirement | Section |
| :-- | :-- | :-: |
| **Validation** | **V1** Removes what is not an ASCII letter or number and only then converts to uppercase; keeps `0`. | 11.3 |
| | **V2** Applies the three steps in order and reports the first error, with the defined name. | 8.1 |
| | **V3** Validates without the key and without consulting the database. | 5.2 and 8.1 |
| | **V4** Treats a type other than the expected one as a warning, never as an error. | 5.8 and 8.1 |
| | **V5** Displays with or without hyphens; always writes and compares without them. | 11.4 |
| | **V6** If it offers the compact form, uses exact 64-bit integers. | 11.1 |
| **Generation** | **G1** Fails without a valid key, with no default value, and does not show the key in the error message. | 5.2 |
| | **G2** Takes the random bytes from the system's cryptographically secure generator and does not store them. | 6 |
| | **G3** Calculates the HMAC and the remainder by 234⁶ without rounding. | 6 |
| | **G4** Checks the entire registry before using the type and reports when the class requires the single table. | 5.6 and 9.2 |
| | **G5** Inserts and, only if uniqueness refuses, draws another code. Other database errors are not treated as a collision. | 9.1 |
| **Registry** | **R1** Draws the type from the key and the class name. If it already has an owner, warns and goes on to the next; once the 230 run out, fails. | 5.3 |
| | **R2** Uses a reserved type only by the developer's choice and warns when it already serves another class. | 5.5 |
| | **R3** Locks, rereads, checks and only then writes. No registry with a conflict reaches the file. | 5.4 and 5.6 |
| | **R4** Without the file, stops and gives guidance. Does not start another one on its own. | 5.7 |
| | **R5** Rebuilds the registry from the codes, without the key, and does not write while there is any doubt. | 5.7 |
| | **R6** Offers the seven registry operations. | 5.6 |

- A system **MAY** take only the validation part to the browser or to the app. That is partial use of the engine, not a complete
  implementation.
- Every implementation **MUST** reproduce all the vectors in Appendix D. The test **SHOULD** read them from
  [`vetores-teste.json`](vetores-teste.json), which carries the same cases, instead of copying them.
- The vectors do **not** prove **V3**, **G1**, **G2**, **G5** or **R2** to **R6**. A predictable generator, for example, passes all of
  them. Those requirements call for the other tests in section 14.2 or for reading the code.
- **G3** does not require big integers: the remainder can be calculated byte by byte, with `r ← (r × 256 + byte) mod 234⁶`. The largest
  intermediate value is about 4.2 × 10¹⁶, which fits in 64 bits but exceeds 2⁵³, the exact limit of 64-bit floating point.
- A correct engine does not replace the minimum set in section 10.6, which belongs to the system that uses it.

### 14.2 Reference tests

The tests below apply to any implementation. Each group proves what the previous one does not reach, and only the whole set covers the 17
requirements in section 14.1:

| Requirement | 1. Vectors | 2. Inputs | 3. Registry | 4. Own tests |
| :-- | :-: | :-: | :-: | :-: |
| V1 Normalization | ● | ● | | |
| V2 Order and names of the errors | ● | ● | | |
| V3 Validation without key or database | | | | reading |
| V4 A different type is only a warning | ● | ● | | |
| V5 Display | ● | ● | ● | |
| V6 Compact form | ● | ● | | |
| G1 Key required and never shown | | ● | | ● |
| G2 Secure randomness | | | | reading |
| G3 HMAC and exact calculation | ● | ● | | |
| G4 Registry checked before use | ● | ● | ● | ● |
| G5 Collision | | | | ● |
| R1 Drawing the type | ● | ● | ● | |
| R2 Reserved only by choice | | | ● | ● |
| R3 Lock, check and write | | | ● | ● |
| R4 Missing registry | | | ● | |
| R5 Rebuild | | | ● | |
| R6 Seven operations | | | ● | ● |

`●`: the group proves the requirement, in whole or in part. "Reading": no test shows it; it is checked in the code.

**Standard set.** [`entradas-teste.json`](entradas-teste.json) carries groups 2 and 3 ready-made, with the expected answers, and is
described in Appendix C. Using it is **RECOMMENDED**. Another set will do if it covers the same situations: what matters is the coverage,
not the quantity. The answers come from one of the implementations; if they diverge from this document, this document prevails.

**1. Vectors.** All the cases in Appendix D. This is mandatory (section 14.1). With several valid codes, the test **MUST** also replace
each character with every other one in the alphabet and with `0`, and swap each pair of positions with different characters. No altered
code may get through (section 8.2).

**2. Varied inputs.** The vectors are few and known. An implementation **SHOULD** therefore also receive thousands of random inputs and
give the expected answer to all of them, including when refusing. The seed of the draw **SHOULD** be fixed, so that a failure can be
repeated. The inputs cover:

| What is tested | Inputs | Requirement |
| :-- | :-- | :-: |
| Normalizing, validating, displaying and extracting the type | correct codes; with one character replaced, extra or missing; in lowercase and with spaces; cut at any point; empty and null; random text with line breaks, accents, emoji and look-alike letters from other alphabets (`ı`, `ſ`, `Ａ`) | V1, V2 and V5 |
| Validating with an expected type | the right type, another type, a list, an empty list and a malformed type | V4 |
| Compact form | round trip, and the limits: −1, 0, 1, 234⁷ − 1 and 234⁷ | V6 |
| Generating | key and random bytes supplied, so that the result repeats; key missing, short or not hexadecimal; random bytes of the wrong size; invalid type | G1 and G3 |
| Drawing the type | valid and invalid names, with none, some and all of the 230 types taken | R1 |
| Checking the registry | correct registries and with each error in section 5.6, alone and combined | G4 |

**3. Registry in a file.** A sequence with all the operations in section 5.6, including those that must be refused: starting over an
existing registry, changing the type of a class, opening a missing file or one with a conflict, and rebuilding with doubts. A refusal does
not alter the file. It proves R1 to R6, as well as the display (V5) and the check (G4), except for what is in group 4. Two implementations
with the same key and the same steps arrive at the same types.

**4. Own tests.** Comparing answers does not reach these points. Each implementation **MUST** test them or, for the last two, check them by
reading the code:

| What is checked | Requirement |
| :-- | :-: |
| The key does not appear in any error message. | G1 |
| Generating by class reports when the single table is needed. | G4 |
| Choosing a reserved type already used by another class produces a warning. | R2 |
| Creating the key gives 64 hexadecimal digits. | R6 |
| If uniqueness refuses, another code is drawn, with a limit on attempts; any other database error is passed on the first time. | G5 |
| Two processes register classes at the same time, and no entry is lost. Nothing with a conflict reaches the file. | R3 |
| Validation does not use the key or the database. | V3 |
| The random bytes come from the system's cryptographically secure generator. | G2 |

**5. Two users.** A published implementation **SHOULD** carry an example of the minimum set (section 10.6) with Ana and Bruno. The tests
assume that Ana already knows the real identifiers of Bruno's order:

| # | Test | What it teaches |
| :-: | :-- | :-- |
| 1 | Ana cannot view, change, delete or find in the search Bruno's order. | Authorization is in every query. |
| 2 | Bruno can do all of that. | The refusal came from the permission, not from a defect. |
| 3 | In a deliberately wrong query, without the owner, Ana sees the order. | This is how IDOR happens, even with a UUID. |
| 4 | Another person's code, a nonexistent one and an invalid one give the same response; the internal log tells them apart. | Do not reveal what exists and, even so, observe. |
| 5 | After the limit of misses, Ana is blocked, and Bruno, on the same network, is not. | Limit per user, without punishing whoever is nearby. |
| 6 | A repeated code calls for another draw; an invalid code does not. | A collision is not just any database error. |

**The test also needs to be tested.** Remove the owner from the correct query, in a copy: if test 1 still passes, it proves nothing.

### 14.3 Files in this project

**This document is enough to build and check an implementation.** It carries the rules, the requirements and the mandatory vectors. The
files below accompany it to make the work easier and add no rule:

| File | Contents |
| :-- | :-- |
| [`vetores-teste.json`](vetores-teste.json) | The vectors in Appendix D, to be read by a program. |
| [`entradas-teste.json`](entradas-teste.json) | Standard set of varied inputs and registry steps, with the expected answers. |
| [`referencia/`](referencia) | Reference implementations, database constraints and an example of the minimum set with two users. |
| [`ferramentas/`](ferramentas) | Choice of the weights, vectors, analysis and figures. |

The available languages, the commands and the tested versions are in [`README.en.md`](README.en.md). The guide to building a new
implementation is in [`IMPLEMENTAR.md`](IMPLEMENTAR.md), in Portuguese.

### 14.4 Status of the implementations

This section is informational and describes the situation in December 2026.

| Item | Result |
| :-- | :-- |
| Complete implementations | ten, each in one programming language |
| Requirements in section 14.1 | all 17 fulfilled in every one: 15 proven by test and 2 (V3 and G2) checked by reading the code |
| Vectors in Appendix D | reproduced in every one |
| Standard set in Appendix C | 80,195 inputs and 18 registry steps in each one, with no difference |
| Example with two users | the six tests pass in every one |
| Database constraints | checked in four relational databases |

---

## 15. References

- [RFC 2119] and [RFC 8174]: key words for requirement levels (BCP 14).
- [RFC 2104]: HMAC. SHA-256: FIPS 180-4.
- [RFC 5234] (ABNF): notation for describing text formats.
- [RFC 9562]: UUID. The security section recommends not assuming that UUIDs are hard to guess.
- [RFC 9110]: HTTP semantics, with the codes `401`, `403` and `404`.
- ISO 13616: IBAN. ISO/IEC 7064: check character systems. ISO/IEC 7812: cards (Luhn).
- [OWASP API Security Top 10], 2023 edition, API1: *Broken Object Level Authorization*.
- [OWASP IDOR]: prevention guide, which treats a complex identifier as an additional layer and the access check as indispensable.
- [Crockford Base32](https://www.crockford.com/base32.html), [ULID](https://github.com/ulid/spec),
  [KSUID](https://github.com/segmentio/ksuid), [NanoID](https://github.com/ai/nanoid).

[RFC 2104]: https://www.rfc-editor.org/rfc/rfc2104
[RFC 2119]: https://www.rfc-editor.org/rfc/rfc2119
[RFC 5234]: https://www.rfc-editor.org/rfc/rfc5234
[RFC 8174]: https://www.rfc-editor.org/rfc/rfc8174
[RFC 9110]: https://www.rfc-editor.org/rfc/rfc9110
[RFC 9562]: https://www.rfc-editor.org/rfc/rfc9562
[OWASP IDOR]: https://cheatsheetseries.owasp.org/cheatsheets/Insecure_Direct_Object_Reference_Prevention_Cheat_Sheet.html
[OWASP API Security Top 10]: https://owasp.org/API-Security/editions/2023/en/0xa1-broken-object-level-authorization/

---

## 16. Use of artificial intelligence

The text, the figures and the code of this project were produced with the help of artificial intelligence models:

| Provider | Models |
| :-- | :-- |
| Anthropic | Claude Opus 5.5 and Claude Opus 5.6 |
| Google | Gemini 3.8 Flash, Gemini 4 Neon and Gemini 4 Carbon |

The author set the goals, made the decisions and is responsible for the content. The implementations were checked by the tests in section
14.2. Whoever adopts LNLN should run the tests and review the code before using it.

---

## 17. Author and license

Copyright (c) 2026 **Oscar Neris** (<https://github.com/osnrjr>).

| Part of this document | License |
| :-- | :-- |
| Text and figures | Creative Commons Attribution 4.0 International (CC BY 4.0) |
| Code excerpts and test vectors (Appendix D) | MIT |

**CC BY 4.0.** It allows copying, translating and adapting, including for commercial purposes. You must credit the author, indicate the
license and state whether changes were made. Full text: <https://creativecommons.org/licenses/by/4.0/legalcode.en>.

**MIT.** It allows use in any system, including commercial ones, provided the notice below accompanies the copies:

```
MIT License

Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

To cite: Neris, O. (2026). *LNLN: a human-readable internal identifier*, version 1.0.2.

---

## Appendix A: proofs

A valid code satisfies `Σ wᵢ·vᵢ + 10 ≡ 0 (mod 233)` over the 16 positions, with the weights in section 7.1 and with 224 and 232 in
positions 3 and 4. This comes from writing the remainder as `9(letter − 1) + (number − 1)`: the weights of the check pair are −9 ≡ 224 and
−1 ≡ 232. The 16 weights are all different and lie between 1 and 232.

In this appendix, the *kind* of a character is letter or number.

**A.1 One wrong character.** If the kind changes, the position reports it. If it does not, the sum varies by `w·(v′ − v)`, with
`0 < |v′ − v| ≤ 25`. Since 233 is prime and divides neither factor, the sum is no longer zero. ∎

**A.2 Two different characters swapped with each other.** If one is a letter and the other a number, the position reports it. If they are
of the same kind, the sum varies by `(wᵢ − wⱼ)·(vⱼ − vᵢ)`. Both factors are nonzero and smaller than 233 in absolute value: the weights are
different and lie between 1 and 232, and the values are different and lie between 1 and 26. Since 233 is prime, the product is not a
multiple of it. ∎

**A.3 One character skipped and another inserted at a different point.** Between the two points, at least one character moves by one place.
Since the kinds alternate, it lands in a position of the other kind and the format reports it. ∎

**A.4 Why two errors cannot be eliminated.** Take one letter position and one number position, with any weights. There are 26 × 9 = 234
combinations of values for only 233 remainders, so two of them give the same remainder. The weights can only reduce those cases, and were
chosen for that. ∎

---

## Appendix B: adoption in a project

This project carries neither a key nor a registry: both belong to whoever adopts it. The commands are in [`README.en.md`](README.en.md).

1. Choose an implementation that fulfills section 14.1 and copy it into the project.
2. Create the key and write it in `.env`. In `.env.example`, leave only `LNLN_CHAVE=`.
3. Start the project's registry, `tipos.json`, and version the file together with the code.
4. Register the classes.
5. Include the registry check in the automated tests.
6. Add the column, with `UNIQUE` and `CHECK`, and generate the codes of the records that already exist.
7. If you use reserved types, also create the single table (section 9.2).
8. Remove the sequential key from wherever it appears: LNLN on screens and receipts, UUID v4 in routes, links and APIs (section 1.4).
9. Fulfill the minimum set in section 10.6. Start with the authorization and the test with two users: without them, the previous steps only
   swap the identifier.

Example of a search:

```http
POST /api/orders/search HTTP/1.1
Authorization: Bearer …
Content-Type: application/json

{"code": "Q9N5-S3F4-V6F3-Z3K5"}
```

1. Normalize and validate the structure. The class comes from the search chosen: `orders`.
2. Look it up in `orders` by the code **and** by the customer or company of the person asking.
3. Check the permission on the record found and return the UUID, which leads to the order page.
4. On any failure, respond `404` with the same body.

---

## Appendix C: the standard test set

This appendix is informational. It describes the [`entradas-teste.json`](entradas-teste.json) of version 1.0.2, mentioned in section 14.2.
The quantities are those of that file: what is required is the coverage, not the number.

There are **80,195 inputs** and **18 steps** of the registry, with the expected answer for each. They were drawn with a fixed seed.

### C.1 Texts

The text operations use the same list of 9,002 inputs:

| Input | How many | Example |
| :-- | --: | :-- |
| Nothing and empty text | 2 | null, `""` |
| Correct codes | 1,500 | `Q9N5S3F4V6F3Z3K5` |
| One character replaced by a letter, a number or a strange character | 1,500 | `Q9N5S3F4V6F3Z3K6` |
| Start in lowercase and a space in the middle | 1,500 | `q9n5s 3F4V6F3Z3K5` |
| One extra character | 1,500 | `Q9N5-S3F4V6F3Z3K5` |
| Cut code, from 0 to 16 characters | 1,500 | `Q9N5S3F` |
| Random text, from 0 to 23 characters | 1,500 | `aZ_ 3ß1` |

Strange characters: `0`, space, `-`, `_`, `.`, line break, tab, `ſ`, `ß`, `ı`, `İ`, `é`, `Ç`, double-width `１` and `Ａ`, and one emoji.

In validation, the expected answers are:

| Answer | Texts | Requirement |
| :-- | --: | :-: |
| Valid | 3,851 | V1 and V2 |
| `TAMANHO_INVALIDO` | 4,030 | V2 |
| `FORMATO_INVALIDO` | 606 | V2 |
| `VERIFICADOR_INVALIDO` | 515 | V2 |
| **Total** | **9,002** | |

### C.2 Engine operations

| Operation | Inputs | Cases | Requirement |
| :-- | :-- | --: | :-: |
| Normalize | the 9,002 texts | 9,002 | V1 |
| Format | the texts, with and without hyphens | 18,004 | V5 |
| Validate | the texts | 9,002 | V1 and V2 |
| Validate with expected type | 1,500 texts × 6 expected types: a right one, a list, lowercase, empty, reserved and an empty list | 9,000 | V4 |
| Extract the type | the texts | 9,002 | V1 |
| Extract the data | the texts | 9,002 | V2 |
| Convert to integer | the texts | 9,002 | V6 |
| Convert from integer | 1,500 at random and the limits: −1, 0, 1, 234⁷ − 1 and 234⁷ | 1,505 | V6 |
| Suggest a correction | the first 1,500 texts after the correct codes | 1,500 | — |
| Generate | 1,500 combinations of type, key and random bytes; and 7 special ones: type `Q0`, lowercase type, empty key, non-hexadecimal key, 15 random bytes, uppercase key and key with a space | 1,507 | G1 and G3 |
| Draw the type | 211 class names × 3 keys, with 0 to 230 types taken; includes invalid names, a 200-letter name and a full registry | 633 | R1 |
| Check the registry | 3,000 random registries and the 35 in the vectors | 3,035 | G4 |
| List the drawable types | — | 1 | R1 |
| **Total** | | **80,195** | |

The random registries mix: a repeated, empty or uppercase class; a repeated, reserved, malformed or non-text type; right and wrong
`reservado` and `compartilhado` marks; `anteriores` empty, repeated or belonging to another type; invalid `hifen`; unknown field and wrong
version.

### C.3 Registry steps

They are taken one after another. Steps 16 to 18 use other files in the same folder. At each step, the exit code, the text shown and **all
the files** are compared, byte by byte. The error messages may be worded differently.

| # | Step | Must | Requirement |
| :-: | :-- | :-- | :-: |
| 1 | start a registry | accept | R6 |
| 2 | start another one over it | refuse | R4 |
| 3 | register 120 classes | accept, going around the types already taken | R1 |
| 4 | register a class that already exists | keep the type | R1 |
| 5 | register an invalid name | refuse | R1 |
| 6 | register a class with the reserved `Z9` | accept | R2 |
| 7 | register another class with the same `Z9` | accept | R2 |
| 8 | change the type of a class to `Z8` | refuse | R2 |
| 9 | turn hyphens off in general | accept | V5 and R6 |
| 10 | turn hyphens on in two classes | accept | V5 and R6 |
| 11 | one of them follows the general setting again | accept | V5 and R6 |
| 12 | change the hyphen of a class that does not exist | refuse | R6 |
| 13 | list | show everything | R6 |
| 14 | check | accept | G4 |
| 15 | check a file that does not exist | refuse | R4 |
| 16 | rebuild with doubts | refuse without writing | R5 |
| 17 | rebuild with the decisions made | accept | R5 |
| 18 | check a registry with a conflict | refuse | R3 and G4 |

---

## Appendix D: test vectors

These are the mandatory cases of section 14.1. [`vetores-teste.json`](vetores-teste.json) carries the same cases, to be read by a program.
If the two diverge, this document prevails.

<!-- from here to the end, text generated by ferramentas/gerar_ingles.py -->

### D.1 A step-by-step calculation

The test key is public. Never use it in a system:

```
key = 3a1911daf5efc677b4d4a0f934e7adcb80b2f83a7ab253158423c2655e256d37
```

**The type of the class `pedido`**, with an empty registry (section 5.3):

```
message  = LNLN-1.0.2|tipo|pedido|0
HMAC     = 255d4a689e4be20457924601e18b8f59f940610d471efc7faee0ca1739ab6a24
index    = HMAC mod 230 = 152
type     = Q9
```

**A code of that type**, with fixed random bytes, for the test only (sections 6 and 7):

```
random bytes = 000102030405060708090a0b0c0d0e0f
message      = LNLN-1.0.2|id|Q9|000102030405060708090a0b0c0d0e0f
HMAC         = a0a7ddd2b5c0fb164c7e8895532d2b44cd650f340a5a80bed1dad538545bf148
n            = HMAC mod 234⁶ = 115206075781384
digits       = 164, 48, 194, 47, 227, 94
random       = S3F4V6F3Z3K5
sum          = Σ WEIGHTS[i] × value(data[i]) = 21324
r            = sum mod 233 = 121
check        = N5
code         = Q9N5S3F4V6F3Z3K5   (on screen: Q9N5-S3F4-V6F3-Z3K5)
```

### D.2 Drawing the type

With the test key. "Taken" are the types already in the registry:

| Class | Taken | Type |
| :-- | :-- | :-- |
| `pedido` | — | `Q9` |
| `cliente` | Q9 | `A2` |
| `produto` | Q9, A2 | `E5` |
| `pagamento` | Q9, A2, E5 | `P9` |
| `vendas.nota_fiscal` | Q9, A2, E5, P9 | `I1` |
| `reserva` | Q9, A2, E5, P9, I1 | `B6` |
| `chamado` | Q9, A2, E5, P9, I1, B6 | `I8` |
| `voucher` | Q9, A2, E5, P9, I1, B6, I8 | `M4` |
| `pedido` | Q9 | `B9` |

With another key and an empty registry, the types change. Key `d99557f27965992438257d21984b53b558217446e4d6fd87fa1e6f8f73d369a7`:

| Class | Type |
| :-- | :-- |
| `pedido` | `B3` |
| `cliente` | `H3` |
| `produto` | `J8` |
| `pagamento` | `M1` |

### D.3 Generation

| Type | Random bytes | Code |
| :-- | :-- | :-- |
| `Q9` | `000102030405060708090a0b0c0d0e0f` | `Q9N5S3F4V6F3Z3K5` |
| `E5` | `469121adbee6af9d9284b55bbd87702b` | `E5N9N9W7J1L2Z2U8` |
| `E5` | `dbf063629925f54a2553149e182cda6d` | `E5Y8K9U6G4G5M2K4` |
| `Q9` | `86a86bb989d4b587c34d018b4beba19e` | `Q9F1B1E3R2A6P5L7` |
| `E5` | `2d5a3dbc478675ca14ef8a60c77b0771` | `E5E4A1W7Q6R9D8L6` |
| `P9` | `5dbc9582bcd6c7200c9fbe15bd6169cf` | `P9T2G5O8L4L7I3N9` |
| `Q9` | `98d695b01b050b2f9e3cfc9b88e34993` | `Q9F5D3U8T4Z2I3Z4` |
| `M4` | `5c7ffce55d384480801f62d6759cd638` | `M4L9F7C1R5C5U7B3` |
| `E5` | `7ac7a37de283009f8c8d7a693b9f52a1` | `E5L3J1I3L5J8L3E1` |
| `M4` | `075298abc5cf881177ac163f2ca07d9c` | `M4C9C6G7L8O1D2I1` |
| `Z9` | `000102030405060708090a0b0c0d0e0f` | `Z9N2C5K9F6A3T1K6` |

### D.4 Valid codes

| Code | Sum | Remainder | Compact form |
| :-- | :-- | :-- | :-- |
| `Q9N5S3F4V6F3Z3K5` | 21324 | 121 | 25069123430590216 |
| `U9Z8B2Z8U5V4O3J2` | 18406 | 232 | 30871769464448722 |
| `D8A1P3N5L2L8M3M2` | 15378 | 0 | 5678278296618673 |
| `A1O3A1A1A1A1A1A1` | 1992 | 128 | 0 |
| `Z6V7A1A1A1A1A1A1` | 3457 | 195 | 37759217050039680 |
| `Z9D7Z9Z9Z9Z9Z9Z9` | 33585 | 33 | 38415899085692543 |
| `V7Z2R6D7B4X7X7H5` | 19798 | 226 | 32124198517474585 |
| `H9U4F8L3J4K5O4D1` | 13697 | 183 | 11692892369786733 |
| `K7O2B8J5X1I8U5J3` | 18068 | 127 | 15771851694912071 |
| `L9X4D6C2I2W2A9P4` | 13025 | 210 | 17588753034011310 |
| `P6Y6A7M6P7L2I5J8` | 16298 | 221 | 22988421358999288 |
| `D9C9C9O8A9H3K4G6` | 13540 | 26 | 5764607848902065 |
| `B8C5Z9Y3X2M7E1K3` | 18662 | 22 | 2790853351346828 |
| `Q5E4G6O5R1B6M5D2` | 14252 | 39 | 24339020467776796 |
| `A7F3X2D4Z9P9U4P1` | 22415 | 47 | 1131045334601265 |
| `M4L3Q4T3F7U2K9P6` | 18508 | 101 | 18326578600338044 |
| `J7I6D9G8S5L2I9V3` | 18484 | 77 | 14307574717277903 |
| `Z3X9Z4Q8T7F6P3N9` | 22816 | 215 | 37427121533788631 |
| `S3W6K5W9V9S9F3S4` | 20241 | 203 | 26990532465367467 |
| `K7W9T4T3W7B9Q9G8` | 21409 | 206 | 15882965669075137 |
| `D6F8N7V6P5K3F5D7` | 16362 | 52 | 5340334480540755 |
| `I4M4Z5B2L4J6Y2D8` | 18984 | 111 | 12473482054418692 |
| `F9M1L3K5O9G8B3Y5` | 15719 | 108 | 8772180445822702 |
| `E7H6S9O1M1C1X5T6` | 19873 | 68 | 7014809707987478 |
| `V5O5D3N5U8S8J6C6` | 17372 | 130 | 31705619327872799 |
| `D5M1X2D4R4L4A6N8` | 16418 | 108 | 5235307068551398 |
| `T3J4J5F4R3X6P1G5` | 17326 | 84 | 28461278540735176 |
| `I9K9C5F1J7I3M3V6` | 14777 | 98 | 13149211585908254 |
| `Q1D4R2S5W4H6K5G7` | 18437 | 30 | 23749097406284544 |
| `H9A4A6T9H2S1C9H1` | 12818 | 3 | 11660151559894875 |
| `V8G4A4B7N8Z4V7X8` | 21959 | 57 | 32179571071727956 |
| `P5C8H5M9V4U6D9E5` | 17733 | 25 | 22867057088504266 |
| `O5J5H8J5P7Q3H6H6` | 17094 | 85 | 21391533658008140 |
| `G3L2I3D6F8C4W3L8` | 15944 | 100 | 9245562279118414 |
| `X5I5L2O6J3I7U5H1` | 16386 | 76 | 34710529552375311 |
| `M2V8D2A3H7Z1V4K4` | 16040 | 196 | 17914236698834985 |
| `R3H3L1Z5T2S8P6S5` | 20336 | 65 | 25516574440699378 |
| `E9V3I3X6I5A6R2W7` | 16967 | 191 | 7276056158299236 |
| `J1X5R1T1D1M5D7E9` | 12327 | 211 | 13405666525427870 |
| `R3B7P2S5M2U6F8H1` | 15626 | 15 | 25542343331253747 |
| `S7O9D1T5V2H5O7W8` | 19240 | 134 | 27600115375019041 |

### D.5 Invalid codes

| Input | Error | Reason |
| :-- | :-- | :-- |
| — | `TAMANHO_INVALIDO` | empty |
| `Q9N5-S3F4-V6F3-Z3K` | `TAMANHO_INVALIDO` | 15 characters |
| `Q9N5-S3F4-V6F3-Z3K5X` | `TAMANHO_INVALIDO` | 17 characters |
| `K12W-F22M-T5R-Q7L` | `TAMANHO_INVALIDO` | 14 characters (format of the construction versions) |
| `Q9N5-S3F4-V6F3-Z3K0` | `FORMATO_INVALIDO` | the number 0 does not belong to the alphabet |
| `Q9N5-SSF4-V6F3-Z3K5` | `FORMATO_INVALIDO` | letter S in the place of a number |
| `9QN5S3F4V6F3Z3K5` | `FORMATO_INVALIDO` | neighbors swapped: letter and number out of position |
| `Q9N53F4V6F3Z3K5K` | `FORMATO_INVALIDO` | one letter skipped: the rest shifts by one position |
| `Q9N5S3F4V6F3M3K5` | `VERIFICADOR_INVALIDO` | one wrong letter |
| `Q9N5S3F4F6V3Z3K5` | `VERIFICADOR_INVALIDO` | two letters swapped with each other |
| `Q9N5-V6F3-S3F4-Z3K5` | `VERIFICADOR_INVALIDO` | groups 2 and 3 swapped with each other |
| `M9N5S3F4V6F3Z3K5` | `VERIFICADOR_INVALIDO` | type changed without recalculating the check pair |
| `Q9Z9S3F4V6F3Z3K5` | `VERIFICADOR_INVALIDO` | the pair Z9 is never issued as a check pair |
| `Q9N5ſ3F4V6F3Z3K5` | `TAMANHO_INVALIDO` | ſ (U+017F) is not the letter S: it is removed, not converted |
| `Q9N5ß3F4V6F3Z3K5` | `TAMANHO_INVALIDO` | ß (U+00DF) does not become SS: it is removed |

### D.6 Normalization and expected type

| Input, in quotes | Code |
| :-- | :-- |
| `" q9n5 s3f4-v6f3-z3k5 "` | `Q9N5S3F4V6F3Z3K5` |

| Input | Expected type | Warning |
| :-- | :-- | :-- |
| `Q9N5S3F4V6F3Z3K5` | `"Q9"` | — |
| `Q9N5S3F4V6F3Z3K5` | `["A2", "Q9"]` | — |
| `Q9N5S3F4V6F3Z3K5` | `"A2"` | `TIPO_DIFERENTE` |
| `Q9N5S3F4V6F3Z3K5` | `[]` | `TIPO_DIFERENTE` |

### D.7 Checking the registry

| Registry | Errors |
| :-- | :-- |
| `{"versao": "1.0.2", "tipos": []}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}, {"classe": "cliente", "tipo": "A2"}]}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}, {"classe": "cliente", "tipo": "Q9"}]}` | `TIPO_DUPLICADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}, {"classe": "pedido", "tipo": "A2"}]}` | `CLASSE_DUPLICADA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}, {"classe": "pedido", "tipo": "Q9"}]}` | `CLASSE_DUPLICADA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}, {"classe": "sistema", "tipo": "Z9", "reservado": true}]}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Z6"}, {"classe": "cliente", "tipo": "Z9"}]}` | `TIPO_RESERVADO`<br>`TIPO_RESERVADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "reservado": true}]}` | `TIPO_RESERVADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "reservado": false}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "Z9", "reservado": true}, {"classe": "dois", "tipo": "Z9", "reservado": true}]}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "Z9", "reservado": true}, {"classe": "um", "tipo": "Z8", "reservado": true}]}` | `CLASSE_DUPLICADA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "A0"}, {"classe": "cliente", "tipo": "1A"}]}` | `TIPO_INVALIDO`<br>`TIPO_INVALIDO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "Pedido", "tipo": "Q9"}, {"classe": "", "tipo": "A2"}]}` | `CLASSE_INVALIDA`<br>`CLASSE_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido"}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "hifen": false}, {"classe": "cliente", "tipo": "A2"}], "hifen": true}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "hifen": "nao"}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}], "hifen": null}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}], "outro": 1}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "anteriores": ["B3", "Z9"]}, {"classe": "cliente", "tipo": "A2"}]}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "anteriores": ["B3"]}, {"classe": "cliente", "tipo": "B3"}]}` | `TIPO_DUPLICADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "anteriores": ["Q9"]}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "anteriores": []}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "anteriores": ["b3"]}]}` | `TIPO_INVALIDO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "B3", "compartilhado": true}, {"classe": "dois", "tipo": "B3", "compartilhado": true}]}` | none |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "B3", "compartilhado": true}, {"classe": "dois", "tipo": "B3"}]}` | `TIPO_DUPLICADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "B3", "compartilhado": true}, {"classe": "dois", "tipo": "B3", "compartilhado": true}, {"classe": "tres", "tipo": "B3"}]}` | `TIPO_DUPLICADO` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "B3", "compartilhado": false}]}` | `ESTRUTURA_INVALIDA` |
| `{"versao": "1.0.1", "tipos": []}` | `ESTRUTURA_INVALIDA` |

### D.8 Display

| Registry | Input | Class supplied | How it appears |
| :-- | :-- | :-- | :-- |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}]}` | `Q9N5S3F4V6F3Z3K5` | — | `Q9N5-S3F4-V6F3-Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9"}], "hifen": false}` | `Q9N5-S3F4-V6F3-Z3K5` | — | `Q9N5S3F4V6F3Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "hifen": true}], "hifen": false}` | `Q9N5S3F4V6F3Z3K5` | — | `Q9N5-S3F4-V6F3-Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "pedido", "tipo": "Q9", "hifen": false}], "hifen": true}` | `Q9N5S3F4V6F3Z3K5` | `pedido` | `Q9N5S3F4V6F3Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "Z9", "reservado": true, "hifen": false}, {"classe": "dois", "tipo": "Z9", "reservado": true}]}` | `Z9H7S3F4V6F3Z3K5` | `um` | `Z9H7S3F4V6F3Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "Z9", "reservado": true, "hifen": false}, {"classe": "dois", "tipo": "Z9", "reservado": true}]}` | `Z9H7S3F4V6F3Z3K5` | `dois` | `Z9H7-S3F4-V6F3-Z3K5` |
| `{"versao": "1.0.2", "tipos": [{"classe": "um", "tipo": "Z9", "reservado": true, "hifen": false}, {"classe": "dois", "tipo": "Z9", "reservado": true}]}` | `Z9H7S3F4V6F3Z3K5` | — | `Z9H7-S3F4-V6F3-Z3K5` |
