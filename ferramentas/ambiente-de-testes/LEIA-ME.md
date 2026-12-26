# Ambiente de testes do LNLN

Instala, no **Ubuntu 26.04** (inclusive no WSL), o necessário para testar o motor em todas as linguagens, e remove tudo depois. É
opcional: em outro sistema, ou para uma linguagem só, instale o que a tabela do [`README.md`](../../README.md) indica.

**Estado:** instalação executada no Ubuntu 26.04; remoção testada só com comandos simulados.

## O que é instalado

| Linguagem | Ferramenta | Espaço aproximado |
| :-- | :-- | --: |
| Python | `python3` | já vem no Ubuntu |
| JavaScript | Node | 85 MB |
| SQL | SQLite, MySQL e PostgreSQL | 210 MB |
| PHP | PHP CLI, com SQLite | 25 MB |
| Java | JDK | 353 MB |
| C# | SDK do .NET 10 | 565 MB |
| Go | Go | 236 MB |
| Ruby | Ruby | 33 MB |
| Rust | rustc e Cargo | 333 MB |
| Dart | SDK do Dart, sem Flutter | 746 MB |
| Swift | Swift | 2.528 MB |
| **Total** | | **cerca de 5,1 GB** |

Reserve 8 GB livres, por causa dos downloads (1,3 GB) e dos arquivos de compilação. Os frameworks que cada motor atende estão no
README; nenhum é instalado, porque o teste do motor não precisa deles.

## Como usar

Na pasta do projeto:

1. **Verificar**, sem senha e sem mudar nada:

   ```bash
   ferramentas/ambiente-de-testes/instalar.sh --verificar
   ```

2. **Instalar ou atualizar.** Pede a senha do `sudo`, mostra a situação de cada ferramenta e só continua com a sua confirmação:

   ```bash
   ferramentas/ambiente-de-testes/instalar.sh
   ```

3. **Preparar o terminal** antes dos testes:

   ```bash
   source ferramentas/ambiente-de-testes/ambiente.sh
   ```

4. **Ligar os bancos**, só para testar o SQL. Eles ficam desligados depois da instalação:

   ```bash
   sudo systemctl start mysql postgresql
   ```

5. **Desinstalar** ao terminar. Mostra a lista e pede confirmação:

   ```bash
   ferramentas/ambiente-de-testes/desinstalar.sh
   ```

| Situação da ferramenta | O que o instalador faz |
| :-- | :-- |
| não instalada | instala |
| com versão mais nova disponível | atualiza |
| em dia | não mexe |

"Mais nova" é a versão dos repositórios do Ubuntu, que pode ser anterior à do fabricante. No Dart, é a versão estável oficial.

## Onde ficam os arquivos

O Dart, os arquivos de compilação e a lista do que foi instalado ficam em `~/lnln-ferramentas`, **fora do projeto**, para nunca serem
publicados. Para usar outra pasta, defina `LNLN_FERRAMENTAS` com o caminho completo antes de cada comando.

## O que o desinstalador remove

- **Só os pacotes que o instalador acrescentou**, anotados em `instalados.txt`, mais o Dart e os arquivos de compilação.
- O que já existia, como o Python, fica, mesmo que tenha sido atualizado.
- Se a remoção atingir um pacote fora da lista, ele para e mostra qual é.

## Cuidados

- **MySQL e PostgreSQL são removidos com os dados**, se vieram deste instalador. Use-os só para estes testes.
- Se outro projeto passar a depender de algo instalado aqui, não rode o desinstalador antes de resolver isso.
- Instalação interrompida: rode o instalador de novo. Não apague `instalados.txt` à mão.
- No WSL, o espaço só volta ao Windows depois de compactar o disco virtual, com o Linux desligado.
