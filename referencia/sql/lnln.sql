-- Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
-- SPDX-License-Identifier: MIT
-- LNLN 1.0.2: garantias no banco de dados (referência).
-- O formato DEVE ser imposto também no armazenamento: validações de aplicação não cobrem
-- importações, scripts e gravações diretas. Armazene SEMPRE a forma canônica (16 caracteres,
-- maiúsculas, sem hífen); a máscara LNLN-LNLN-LNLN-LNLN é só de exibição.
--
-- Os três bancos conferem o verificador com uma única soma (especificação, seção 7.3):
--   (Σ peso × código ASCII do caractere + 25) mod 233 = 0
-- Os pesos 224 e 232 são os do próprio par verificador (−9 e −1 módulo 233). O 25 já desconta
-- os códigos ASCII de base (64 para letras, 48 para números). O par Z9 nunca é um verificador
-- e é excluído à parte.

-- ---------------------------------------------------------------- PostgreSQL
CREATE OR REPLACE FUNCTION lnln_valido(id text, tipo text DEFAULT NULL)
RETURNS boolean
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT id COLLATE "C" ~ '^([A-Z][1-9]){8}$'
     AND substr(id, 3, 2) <> 'Z9'
     AND (tipo IS NULL OR substr(id, 1, 2) = tipo)
     AND (46 * ascii(substr(id, 1, 1)) + 63 * ascii(substr(id, 2, 1)) + 224 * ascii(substr(id, 3, 1)) + 232 * ascii(substr(id, 4, 1))
     + 167 * ascii(substr(id, 5, 1)) + 195 * ascii(substr(id, 6, 1)) + 57 * ascii(substr(id, 7, 1)) + 178 * ascii(substr(id, 8, 1))
     + 204 * ascii(substr(id, 9, 1)) + 198 * ascii(substr(id, 10, 1)) + 104 * ascii(substr(id, 11, 1)) + 17 * ascii(substr(id, 12, 1))
     + 225 * ascii(substr(id, 13, 1)) + 218 * ascii(substr(id, 14, 1)) + 118 * ascii(substr(id, 15, 1)) + 202 * ascii(substr(id, 16, 1)) + 25) % 233 = 0;
$$;

-- Exemplo: tabela de pedidos com tipo Q9. A estrutura é obrigatória no CHECK; o tipo é recomendado. Se a classe
-- tiver códigos de mais de um tipo, use só lnln_valido(id_interno), sem o segundo argumento.
-- ALTER TABLE pedido
--   ADD COLUMN id_interno char(16) COLLATE "C" UNIQUE,
--   ADD CONSTRAINT chk_pedido_id_interno CHECK (lnln_valido(id_interno, 'Q9'));

-- ---------------------------------------------------------------- MySQL 8.0.16+ / MariaDB 10.2+
-- ALTER TABLE pedido
--   ADD COLUMN id_interno CHAR(16) CHARACTER SET ascii COLLATE ascii_bin NULL UNIQUE,
--   ADD CONSTRAINT chk_pedido_id_interno CHECK (
--     id_interno REGEXP '^([A-Z][1-9]){8}$'
--     AND SUBSTRING(id_interno, 1, 2) = 'Q9'      -- tipo: recomendado, não obrigatório
--     AND SUBSTRING(id_interno, 3, 2) <> 'Z9'
--     AND (46 * ASCII(SUBSTRING(id_interno, 1, 1)) + 63 * ASCII(SUBSTRING(id_interno, 2, 1)) + 224 * ASCII(SUBSTRING(id_interno, 3, 1)) + 232 * ASCII(SUBSTRING(id_interno, 4, 1))
--          + 167 * ASCII(SUBSTRING(id_interno, 5, 1)) + 195 * ASCII(SUBSTRING(id_interno, 6, 1)) + 57 * ASCII(SUBSTRING(id_interno, 7, 1)) + 178 * ASCII(SUBSTRING(id_interno, 8, 1))
--          + 204 * ASCII(SUBSTRING(id_interno, 9, 1)) + 198 * ASCII(SUBSTRING(id_interno, 10, 1)) + 104 * ASCII(SUBSTRING(id_interno, 11, 1)) + 17 * ASCII(SUBSTRING(id_interno, 12, 1))
--          + 225 * ASCII(SUBSTRING(id_interno, 13, 1)) + 218 * ASCII(SUBSTRING(id_interno, 14, 1)) + 118 * ASCII(SUBSTRING(id_interno, 15, 1)) + 202 * ASCII(SUBSTRING(id_interno, 16, 1)) + 25) % 233 = 0
--   );

-- ---------------------------------------------------------------- SQLite
-- CREATE TABLE pedido (
--   id_interno TEXT UNIQUE CHECK (
--     id_interno GLOB '[A-Z][1-9][A-Z][1-9][A-Z][1-9][A-Z][1-9][A-Z][1-9][A-Z][1-9][A-Z][1-9][A-Z][1-9]'
--     AND substr(id_interno, 1, 2) = 'Q9'         -- tipo: recomendado, não obrigatório
--     AND substr(id_interno, 3, 2) <> 'Z9'
--     AND (46 * unicode(substr(id_interno, 1, 1)) + 63 * unicode(substr(id_interno, 2, 1)) + 224 * unicode(substr(id_interno, 3, 1)) + 232 * unicode(substr(id_interno, 4, 1))
--          + 167 * unicode(substr(id_interno, 5, 1)) + 195 * unicode(substr(id_interno, 6, 1)) + 57 * unicode(substr(id_interno, 7, 1)) + 178 * unicode(substr(id_interno, 8, 1))
--          + 204 * unicode(substr(id_interno, 9, 1)) + 198 * unicode(substr(id_interno, 10, 1)) + 104 * unicode(substr(id_interno, 11, 1)) + 17 * unicode(substr(id_interno, 12, 1))
--          + 225 * unicode(substr(id_interno, 13, 1)) + 218 * unicode(substr(id_interno, 14, 1)) + 118 * unicode(substr(id_interno, 15, 1)) + 202 * unicode(substr(id_interno, 16, 1)) + 25) % 233 = 0
--   )
-- );

-- ---------------------------------------------------------------- Forma compacta (BIGINT, 8 bytes)
-- Guarda só o tipo e os sorteados; a aplicação recalcula o verificador ao exibir (para_inteiro e
-- de_inteiro). Cada tipo ocupa uma faixa de 234^6 = 164170508913216 inteiros, a partir de
-- índice do par × 234^6. Sem conferir o tipo, a faixa é BETWEEN 0 AND 38415899085692543. Exemplo para Q9 (índice 152):
-- CREATE TABLE pedido_compacto (
--   id_interno BIGINT UNIQUE CHECK (id_interno BETWEEN 24953917354808832 AND 25118087863722047)
-- );

-- ---------------------------------------------------------------- Tabela única de códigos emitidos
-- UNIQUE vale dentro de uma tabela. Entre tabelas, os códigos já diferem pelo tipo, menos quando duas classes
-- têm o MESMO tipo. Nesses casos (reservados Z6 a Z9 e classes com "compartilhado"), todo código entra também
-- aqui, na mesma transação e antes da tabela da classe. A chave primária recusa um código que já seja de
-- outra classe, e o sistema sorteia outro. Classes com tipo só delas não usam esta tabela.
-- Em MySQL/MariaDB, use CHARACTER SET ascii COLLATE ascii_bin; no PostgreSQL, COLLATE "C" em id_interno.
-- CREATE TABLE lnln_emitido (
--   id_interno CHAR(16) NOT NULL PRIMARY KEY,
--   classe VARCHAR(100) NOT NULL
-- );
-- Na tabela de cada classe que divide um tipo, a chave estrangeira impede pular essa etapa:
--   FOREIGN KEY (id_interno) REFERENCES lnln_emitido (id_interno)
--
-- Se os códigos já existiam antes de o tipo ser dividido, procure os repetidos e depois inclua todos
-- (INTERSECT requer MySQL 8.0.31+ ou MariaDB 10.3+):
--   SELECT id_interno FROM pedido INTERSECT SELECT id_interno FROM cliente;
--   INSERT INTO lnln_emitido (id_interno, classe) SELECT id_interno, 'pedido' FROM pedido WHERE id_interno IS NOT NULL;

-- ---------------------------------------------------------------- Refazer um registro perdido
-- Uma consulta por tabela dá as linhas "classe,tipo" que o comando "registro.py refazer" recebe:
--   SELECT DISTINCT 'pedido', substr(id_interno, 1, 2) FROM pedido WHERE id_interno IS NOT NULL;

-- ---------------------------------------------------------------- Registro de tipos no banco (opcional)
-- Use quando o registro não fica num arquivo versionado. Uma linha por classe e tipo: a classe tem um só tipo
-- atual, e os que ela já teve continuam ocupados com atual = FALSE. Um tipo sorteado (A1 a Z5) pertence a uma
-- só classe. Os reservados (Z6 a Z9) e os marcados como compartilhados podem se repetir: neles a coluna
-- calculada tipo_exclusivo fica nula, e UNIQUE não compara nulos. Ao marcar um tipo como compartilhado, marque
-- todas as classes que o usam: a tabela não consegue exigir isso, e a consulta de conferência, no fim, acusa.
-- Requer PostgreSQL 12+, MySQL 8.0.16+, MariaDB 10.2+ ou SQLite 3.31+.
-- As colunas são VARCHAR porque o MariaDB não aceita coluna calculada a partir de CHAR.
-- Em MySQL/MariaDB, use CHARACTER SET ascii COLLATE ascii_bin nas colunas de texto.
-- A regra do nome da classe muda em cada banco. O modelo traz a do SQLite; nos outros, troque a linha dela por:
--   PostgreSQL:    CHECK (classe COLLATE "C" ~ '^[a-z][a-z0-9_]*([.][a-z][a-z0-9_]*)*$'),
--   MySQL/MariaDB: CHECK (classe REGEXP '^[a-z][a-z0-9_]*([.][a-z][a-z0-9_]*)*$' AND classe NOT REGEXP '[^a-z0-9_.]'),
-- CREATE TABLE lnln_tipo (
--   classe VARCHAR(100) NOT NULL,
--   tipo VARCHAR(2) NOT NULL,
--   atual BOOLEAN NOT NULL DEFAULT TRUE,
--   reservado BOOLEAN NOT NULL DEFAULT FALSE,
--   compartilhado BOOLEAN NOT NULL DEFAULT FALSE,
--   hifen BOOLEAN NULL,                 -- exibição na tela; NULL = segue o padrão geral do projeto
--   classe_atual VARCHAR(100) GENERATED ALWAYS AS (CASE WHEN atual THEN classe ELSE NULL END) STORED UNIQUE,
--   tipo_exclusivo VARCHAR(2) GENERATED ALWAYS AS (CASE WHEN reservado OR compartilhado THEN NULL ELSE tipo END) STORED UNIQUE,
--   PRIMARY KEY (classe, tipo),
--   CHECK ((tipo IN ('Z6', 'Z7', 'Z8', 'Z9')) = reservado),
--   CHECK (classe GLOB '[a-z]*' AND classe NOT GLOB '*[^a-z0-9_.]*' AND classe NOT GLOB '*.[^a-z]*' AND classe NOT GLOB '*.'),
--   CHECK (length(tipo) = 2 AND substr(tipo, 1, 1) BETWEEN 'A' AND 'Z' AND substr(tipo, 2, 1) BETWEEN '1' AND '9')
-- );
-- Conferência: tipos que pertencem a mais de uma classe sem que todas estejam marcadas. Deve vir vazia.
-- SELECT tipo FROM lnln_tipo WHERE NOT reservado
--   GROUP BY tipo HAVING COUNT(*) > 1 AND SUM(CASE WHEN compartilhado THEN 1 ELSE 0 END) < COUNT(*);

-- ---------------------------------------------------------------- Inserção sem condição de corrida
-- Não faça "SELECT EXISTS" seguido de INSERT. Insira e, se a restrição UNIQUE falhar,
-- gere outro identificador e tente de novo (limite de tentativas, ex.: 5), dentro de transação.
