# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

require 'json'
require_relative 'lnln'

module Lnln
  # O registro tem conflito; problemas lista todos, como [erro, detalhe].
  class RegistroInvalido < StandardError
    attr_reader :problemas

    def initialize(problemas)
      @problemas = problemas
      super(problemas.map { |problema| problema.join(': ') }.join('; '))
    end
  end

  # O arquivo não existe. Só o programador sabe se ele se perdeu ou se o projeto está começando.
  class RegistroAusente < StandardError
    def initialize(caminho)
      super("Registro não encontrado: #{caminho}. Recupere-o do git ou de um backup. Se ele não existe mais, refaça-o pelos " \
            'códigos já gravados (refazer). Se o projeto está começando agora, crie um (novo).')
    end
  end

  # Registro de tipos: decide e guarda, num arquivo JSON, qual tipo (par LN) identifica cada classe/objeto.
  #
  # O tipo é sorteado a partir da chave do projeto e do nome da classe. Depois de atribuído, vale o que está no arquivo:
  # trocar ou perder a chave não muda nenhum tipo existente.
  #
  #   registro = Lnln::Registro.new('tipos.json')
  #   registro.registrar('pedido')
  #   registro.emitir('pedido') { |codigo, tabela_unica| ... }
  #
  # Recusa abrir ou gravar um registro com conflito. Pode ser usado por várias threads. Linha de comando (a opção --env lê
  # a chave de um arquivo .env):
  #
  #   ruby registro.rb chave                                      cria uma chave para o .env
  #   ruby registro.rb novo tipos.json                            começa o registro de um projeto novo
  #   ruby registro.rb registrar tipos.json pedido cliente --env .env
  #   ruby registro.rb registrar tipos.json sistema --reservado Z9     escolha deliberada, sem sorteio
  #   ruby registro.rb hifen tipos.json nao                       exibição geral: sim ou nao
  #   ruby registro.rb hifen tipos.json sim pedido                só para a classe: sim, nao ou geral
  #   ruby registro.rb refazer tipos.json codigos.csv             registro perdido: linhas "classe,código"
  #   ruby registro.rb conferir tipos.json                        sai com erro se houver conflito
  #   ruby registro.rb listar tipos.json
  #
  # Sem gems externas. Especificação: ../../LNLN.md, seção 5.
  class Registro
    AVISAR = ->(texto) { warn texto }

    # O conteúdo do arquivo. Nunca é alterado: cada mudança cria outro.
    Estado = Data.define(:hifen, :itens) do
      def item(classe) = itens.find { |i| i['classe'] == classe }
      def classes(tipo) = itens.select { |i| Registro.tipos_do_item(i).include?(tipo) }.map { |i| i['classe'] }
    end
    private_constant :Estado

    class << self
      # Segundos à espera de outro processo que esteja registrando.
      attr_accessor :espera_trava

      # Começa o registro vazio de um projeto novo. Recusa se o arquivo já existir.
      def criar(caminho, **opcoes)
        estrear(caminho, [])
        new(caminho, **opcoes)
      end

      # Recria um registro perdido a partir dos códigos já gravados: pares [classe, código]. Basta um código, ou só os 2
      # primeiros caracteres, de cada tipo que aparece em cada tabela. Não usa a chave.
      #
      # Duas situações dependem do programador; sem a decisão, ArgumentError e nada é gravado:
      # - classe com mais de um tipo: atuais (classe => tipo) diz qual segue em uso; os outros continuam ocupados por ela;
      # - tipo sorteável em mais de uma classe: com compartilhar, elas passam a usar a tabela única.
      def refazer(caminho, codigos, atuais: {}, compartilhar: false, **opcoes)
        tipos = tipos_gravados(codigos)
        dividem = tipos.values.flatten.uniq.to_h { |t| [t, tipos.keys.select { |c| tipos[c].include?(t) }] }
                       .select { |t, donas| donas.size > 1 && !TIPOS_RESERVADOS.include?(t) }
        duvidas = tipos.select { |c, ts| ts.size > 1 && !atuais.key?(c) }
                       .map { |c, ts| "#{c} tem os tipos #{ts.join(', ')}: escolha o atual" }
        duvidas += atuais.reject { |c, t| tipos.fetch(c, []).include?(t) }.map { |c, t| "#{t} não é um tipo de #{c}" }
        duvidas += dividem.map { |t, donas| "#{t} está em #{donas.join(', ')}: confirme o compartilhamento" } unless compartilhar
        raise ArgumentError, "Falta decidir. #{duvidas.join('; ')}" if duvidas.any?

        itens = tipos.map do |classe, ts|
          atual = atuais.fetch(classe, ts.first)
          item = { 'classe' => classe, 'tipo' => atual }
          item['reservado'] = true if TIPOS_RESERVADOS.include?(atual)
          item['compartilhado'] = true if dividem.values.flatten.include?(classe)
          item['anteriores'] = ts - [atual] if ts.size > 1
          item
        end
        estrear(caminho, itens)
        new(caminho, **opcoes)
      end

      # Todos os problemas do conteúdo de um registro, já lido do JSON, na ordem em que aparecem. Vazio: íntegro.
      def conferir(registro)
        unless estrutura_certa?(registro)
          return [['ESTRUTURA_INVALIDA', %(esperado {"versao": "#{VERSAO}", "tipos": [...]} e, se quiser, "hifen": true ou false)]]
        end

        problemas = []
        por_classe = {}
        donos = {} # tipo => [classe, compartilha]
        registro['tipos'].each_with_index do |item, i|
          unless item_bem_formado?(item)
            problemas << ['ESTRUTURA_INVALIDA', "item #{i + 1}"]
            next
          end
          classe, tipo = item.values_at('classe', 'tipo')
          problemas << ['CLASSE_INVALIDA', classe.inspect] unless Lnln.casa?(CLASSE, classe)
          if por_classe.key?(classe)
            problemas << ['CLASSE_DUPLICADA', "#{classe.inspect} aparece com #{por_classe[classe].inspect} e #{tipo.inspect}"]
          else
            por_classe[classe] = tipo
          end
          if Lnln.casa?(TIPO, tipo) && TIPOS_RESERVADOS.include?(tipo) != item.key?('reservado')
            problemas << ['TIPO_RESERVADO', "#{classe.inspect} usa #{tipo}, " +
              (item.key?('reservado') ? 'marcado como reservado, mas ele é um tipo comum' : 'sem a marca "reservado": true')]
          end
          tipos_do_item(item).each do |t|
            problemas << ['TIPO_INVALIDO', "#{classe.inspect} usa #{t.inspect}"] unless Lnln.casa?(TIPO, t)
            dono, compartilha = donos[t] ||= [classe, item.key?('compartilhado')]
            next if dono == classe || TIPOS_RESERVADOS.include?(t) || (compartilha && item.key?('compartilhado'))

            problemas << ['TIPO_DUPLICADO', "#{t.inspect} pertence a #{dono.inspect} e a #{classe.inspect}"]
          end
        end
        problemas
      end

      # O tipo atual e, depois dele, os anteriores.
      def tipos_do_item(item) = [item['tipo'], *item['anteriores']]

      # ---------------------------------------------------------- arquivo (uso interno)

      def ler(caminho)
        registro = JSON.parse(File.read(caminho, encoding: 'UTF-8'))
        problemas = conferir(registro)
        raise RegistroInvalido, problemas if problemas.any?

        Estado.new(hifen: registro.fetch('hifen', true), itens: registro['tipos'])
      rescue Errno::ENOENT
        raise RegistroAusente, caminho
      end

      # Um só processo por vez distribui tipos: sem isso, a segunda gravação apagaria a primeira.
      def com_trava(caminho)
        trava = "#{caminho}.trava"
        limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + espera_trava
        begin
          File.open(trava, File::CREAT | File::EXCL | File::WRONLY).close
        rescue Errno::EEXIST
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
            raise "Outro processo está registrando tipos. Se não houver nenhum, apague #{trava}"
          end

          sleep 0.05
          retry
        end
        begin
          yield
        ensure
          File.delete(trava)
        end
      end

      def gravar(caminho, estado)
        problemas = conferir({ 'versao' => VERSAO, 'tipos' => estado.itens })
        raise RegistroInvalido, problemas if problemas.any? # nada com conflito chega ao arquivo

        lista = estado.itens.empty? ? '[]' : "[\n#{estado.itens.map { |i| "    #{em_linha(i)}" }.join(",\n")}\n  ]"
        File.write("#{caminho}.novo", %({\n  "versao": "#{VERSAO}",\n  "hifen": #{estado.hifen},\n  "tipos": #{lista}\n}\n), mode: 'wb')
        File.rename("#{caminho}.novo", caminho)
      end

      private

      def estrear(caminho, itens)
        com_trava(caminho) do
          raise "O registro já existe: #{caminho}. Nada foi alterado." if File.exist?(caminho) || File.symlink?(caminho)

          gravar(caminho, Estado.new(hifen: true, itens:))
        end
      end

      def tipos_gravados(codigos)
        codigos.each_with_object({}) do |(classe, valor), tipos|
          codigo = Lnln.normalizar(valor)
          erro = Lnln.validar(codigo).erro
          raise ArgumentError, "Código inválido em #{classe}: #{valor.inspect} (#{erro})" if codigo.size != 2 && erro

          tipos[classe] = (tipos[classe] || []) | [codigo[0, 2]]
        end
      end

      def estrutura_certa?(registro)
        registro.is_a?(Hash) && registro['versao'] == VERSAO && registro['tipos'].is_a?(Array) &&
          [true, false].include?(registro.fetch('hifen', true)) && (registro.keys - %w[versao hifen tipos]).empty?
      end

      def item_bem_formado?(item)
        item.is_a?(Hash) && item.key?('classe') && item.key?('tipo') && item.all? do |campo, valor|
          case campo
          when 'classe', 'tipo' then valor.is_a?(String)
          when 'hifen' then [true, false].include?(valor)
          when 'reservado', 'compartilhado' then valor == true
          when 'anteriores' then valor.is_a?(Array) && valor.any? && valor.all?(String)
          end
        end && tipos_do_item(item).uniq!.nil? # os anteriores não se repetem nem incluem o tipo atual
      end

      # Numa linha, com espaço depois de ":" e ",": o mesmo texto que os outros motores gravam.
      def em_linha(valor)
        case valor
        when Hash then "{#{valor.map { |campo, v| "#{JSON.generate(campo)}: #{em_linha(v)}" }.join(', ')}}"
        when Array then "[#{valor.map { |v| em_linha(v) }.join(', ')}]"
        else JSON.generate(valor)
        end
      end
    end
    self.espera_trava = 10

    # avisar recebe os avisos de tipo já ocupado; sem ele, vão para a saída de erros.
    def initialize(caminho, chave: ENV.fetch(VARIAVEL_CHAVE, nil), avisar: AVISAR)
      @caminho = caminho
      @chave = chave
      @avisar = avisar
      @estado = Registro.ler(caminho)
    end

    # A chave não aparece em mensagens de erro nem no console.
    def inspect = "#<#{self.class} #{@caminho}>"

    # ------------------------------------------------------------ tipos

    # classe => tipo atual, na ordem do registro.
    def tipos = @estado.itens.to_h { |i| i.values_at('classe', 'tipo') }

    # KeyError se a classe não estiver no registro.
    def tipo(classe) = item(classe)['tipo']

    # Tipos que a classe já teve. Os códigos deles continuam válidos, e nenhuma outra classe os recebe.
    def anteriores(classe) = item(classe).fetch('anteriores', []).dup

    # Classes que usam ou já usaram o tipo deste código. É uma indicação, e não prova: confirme na busca.
    def classes(valor) = @estado.classes(Lnln.extrair_tipo(valor))

    # Se os códigos novos da classe também devem ser gravados na tabela única (lnln_emitido).
    def usa_tabela_unica?(classe) = item(classe).key?('reservado') || item(classe).key?('compartilhado')

    # Atribui e grava o tipo de uma classe nova. Classe já registrada mantém o tipo que tem.
    #
    # Sem reservado, o tipo é sorteado; se já tiver dono, avisa e sorteia o próximo. Com reservado (Z6 a Z9), usa o tipo
    # escolhido, que pode já servir a outras classes.
    def registrar(classe, reservado: nil)
      unless reservado.nil? || TIPOS_RESERVADOS.include?(reservado)
        raise ArgumentError, "#{reservado.inspect} não é um tipo reservado. Só #{TIPOS_RESERVADOS.join(', ')} podem ser escolhidos"
      end

      mudar do |atual|
        if (existente = atual.item(classe))
          unless [nil, existente['tipo']].include?(reservado)
            raise ArgumentError, "#{classe} já tem o tipo #{existente['tipo']}, que não pode mudar"
          end

          next atual
        end
        atual.with(itens: atual.itens + [reservado ? item_reservado(atual, classe, reservado) : item_sorteado(atual, classe)])
      end
      tipo(classe)
    end

    # ------------------------------------------------------------ códigos

    # Um código para a classe. Para gravar, prefira emitir.
    def gerar(classe) = Lnln.gerar(tipo(classe), chave: @chave)

    # Gera e grava um código, sorteando outro se o banco recusar, até 5 vezes. O bloco recebe (código, tabela_unica) e deve,
    # numa só transação, inserir na tabela da classe e, se tabela_unica, também em lnln_emitido. Ele devolve true se gravou
    # ou false (com a transação desfeita) se a restrição de unicidade recusou. Outros erros do banco devem seguir adiante.
    def emitir(classe)
      5.times do
        codigo = gerar(classe)
        case gravou = yield(codigo, usa_tabela_unica?(classe))
        when true then return codigo
        when false then next
        else raise TypeError, "O bloco de emitir deve devolver true ou false, e não #{gravou.class}"
        end
      end
      raise "5 códigos seguidos de #{classe} já existiam. Verifique o gerador e o banco."
    end

    # Confere a estrutura e avisa se o tipo não for da classe (ou, sem classe, de nenhuma do registro).
    def validar(valor, classe = nil)
      Lnln.validar(valor, classe ? Registro.tipos_do_item(item(classe)) : @estado.itens.flat_map { |i| Registro.tipos_do_item(i) }.grep(TIPO))
    end

    # ------------------------------------------------------------ exibição

    # Exibição com ou sem hífen: geral ou, com classe, só dela. Com nil, a classe volta a seguir a geral. Pode mudar a
    # qualquer momento, porque não altera nenhum código gravado.
    def definir_hifen(hifen, classe = nil)
      raise ArgumentError, 'Use true, false ou, para uma classe, nil' unless [true, false].include?(hifen) || (hifen.nil? && classe)

      mudar do |atual|
        next atual.with(hifen:) unless classe
        raise KeyError, "Classe não registrada: #{classe.inspect}" unless atual.item(classe)

        atual.with(itens: atual.itens.map do |i|
          next i if i['classe'] != classe

          hifen.nil? ? i.except('hifen') : i.except('hifen').merge('hifen' => hifen)
        end)
      end
      nil
    end

    # O que vale para a classe: a configuração dela ou, se não houver, a geral.
    def mostra_hifen?(classe = nil)
      estado = @estado
      (estado.item(classe) || {}).fetch('hifen', estado.hifen)
    end

    # O código como deve aparecer na tela. Sem classe, ela é deduzida do tipo; num tipo com várias classes não há como
    # deduzir, e vale a configuração geral.
    def exibir(valor, classe = nil)
      possiveis = classes(valor)
      classe ||= possiveis.first if possiveis.one?
      Lnln.formatar(valor, hifen: mostra_hifen?(classe))
    end

    private

    def item(classe) = @estado.item(classe) || raise(KeyError, "Classe não registrada: #{classe.inspect}")

    # Relê o arquivo, com a trava, grava o que o bloco devolver e só depois troca o estado em memória.
    def mudar
      Registro.com_trava(@caminho) do
        atual = Registro.ler(@caminho) # outro processo pode ter gravado desde a abertura
        novo = yield atual
        Registro.gravar(@caminho, novo) unless novo.equal?(atual)
        @estado = novo
      end
    end

    def item_reservado(atual, classe, tipo)
      outras = atual.classes(tipo)
      if outras.any?
        @avisar.call("Aviso: #{tipo} também é o tipo de #{outras.join(', ')}. A tabela única impede códigos iguais entre elas.")
      end
      { 'classe' => classe, 'tipo' => tipo, 'reservado' => true }
    end

    def item_sorteado(atual, classe)
      usados = atual.itens.flat_map { |i| Registro.tipos_do_item(i) }
      tipo = Lnln.sortear_tipo(classe, usados, chave: @chave) do |t|
        @avisar.call("Aviso: #{t} já pertence a #{atual.classes(t).last}. Sorteando o próximo tipo para #{classe}.")
      end
      { 'classe' => classe, 'tipo' => tipo }
    end
  end

  # Linha de comando. Saída: 0 certo, 1 recusado, 2 comando escrito errado.
  module Comando
    # Comando escrito errado.
    class Uso < StandardError; end

    # nome => [opções (true = pede valor), quantidade de argumentos]
    ACOES = {
      'chave' => [{}, 0..0], 'novo' => [{}, 1..1], 'registrar' => [{ 'env' => true, 'reservado' => true }, 2..],
      'refazer' => [{ 'atual' => true, 'compartilhar' => false }, 2..2], 'hifen' => [{}, 2..], 'conferir' => [{}, 1..1], 'listar' => [{}, 1..1]
    }.freeze

    module_function

    def rodar(argv, saida: $stdout, erros: $stderr)
      saida.puts executar(argv.map { |a| a.dup.force_encoding(Encoding::UTF_8) }, ->(texto) { erros.puts texto })
      0
    rescue Uso => e
      erros.puts "Erro: #{e.message}. Os comandos estão no começo de registro.rb"
      2
    rescue StandardError => e
      erros.puts "Erro: #{e.message}"
      1
    end

    def executar(argv, avisar)
      nome, *resto = argv
      aceitas, quantidade = ACOES[nome] || raise(Uso, "Use: ruby registro.rb #{ACOES.keys.join('|')}")
      args, opcoes = separar(resto, aceitas)
      raise Uso, "#{nome}: quantidade de argumentos incorreta" unless quantidade.cover?(args.size)
      return "#{VARIAVEL_CHAVE}=#{Lnln.nova_chave}" if nome == 'chave'

      arquivo, *demais = args
      case nome
      when 'novo'
        Registro.criar(arquivo)
        return "Registro novo: #{arquivo}. Versione este arquivo junto com o código."
      when 'refazer' then r = refazer(arquivo, demais.first, opcoes)
      else
        chave = opcoes.key?('env') ? chave_do_env(opcoes['env'].last) : ENV.fetch(VARIAVEL_CHAVE, nil)
        r = Registro.new(arquivo, chave:, avisar:)
        registrar(r, demais, opcoes['reservado']&.last) if nome == 'registrar'
        hifen(r, *demais) if nome == 'hifen'
        return resumir(r) if nome == 'conferir'
      end
      r.tipos.keys.map { |classe| descrever(r, classe) }
    end

    def separar(argv, aceitas)
      args = []
      opcoes = {}
      resto = argv.dup
      while (texto = resto.shift)
        next args << texto unless texto.start_with?('--')

        nome, igual, valor = texto.delete_prefix('--').partition('=')
        raise Uso, "Opção desconhecida: #{texto}" if !aceitas.key?(nome) || (!aceitas[nome] && !igual.empty?)

        valor = resto.shift || raise(Uso, "--#{nome} pede um valor") if aceitas[nome] && igual.empty?
        (opcoes[nome] ||= []) << valor
      end
      [args, opcoes]
    end

    def registrar(registro, classes, reservado)
      raise ArgumentError, 'Com --reservado, informe uma classe por vez' if reservado && classes.size > 1

      classes.each { |classe| registro.registrar(classe, reservado:) }
    end

    def hifen(registro, escolha, *classes)
      valor = { 'sim' => true, 'nao' => false, 'geral' => nil }.fetch(escolha) { raise Uso, 'hifen: use sim, nao ou geral' }
      (classes.empty? ? [nil] : classes).each { |classe| registro.definir_hifen(valor, classe) }
    end

    # A chave do arquivo ou, se não estiver nele, nil, que será recusado se for preciso sortear.
    def chave_do_env(caminho)
      ler(caminho)[/^(?:export )?[ \t]*#{VARIAVEL_CHAVE}[ \t]*=(.*)$/, 1]&.strip&.gsub(/\A['"]+|['"]+\z/, '')
    end

    def ler(caminho) = caminho == '-' ? $stdin.read.force_encoding(Encoding::UTF_8) : File.read(caminho, encoding: 'UTF-8')

    def refazer(arquivo, origem, opcoes)
      require 'csv'
      linhas = CSV.parse(ler(origem), strip: true)
      raise ArgumentError, "#{origem} está vazio: não há códigos para refazer o registro" if linhas.empty?
      raise ArgumentError, "#{origem}: esperado \"classe,código\" em cada linha" unless linhas.all? { |l| l.size == 2 && l.all? }

      atuais = opcoes.fetch('atual', []).to_h do |texto|
        classe, igual, tipo = texto.partition('=')
        raise Uso, '--atual: use classe=tipo, por exemplo pedido=Q9' if igual.empty?

        [classe, tipo]
      end
      Registro.refazer(arquivo, linhas, atuais:, compartilhar: opcoes.key?('compartilhar'))
    end

    def resumir(registro)
      em_uso = registro.tipos.flat_map { |classe, tipo| [tipo, *registro.anteriores(classe)] }.uniq - TIPOS_RESERVADOS
      unica = registro.tipos.keys.select { |classe| registro.usa_tabela_unica?(classe) }
      "Registro íntegro: #{em_uso.size} de #{SORTEAVEIS} tipos sorteáveis em uso; classes que usam a tabela única: " \
        "#{unica.empty? ? 'nenhuma' : unica.join(', ')}."
    end

    def descrever(registro, classe)
      tipo = registro.tipo(classe)
      antes = registro.anteriores(classe)
      notas = []
      notas << 'reservado' if TIPOS_RESERVADOS.include?(tipo)
      notas << 'tabela única' if registro.usa_tabela_unica?(classe)
      notas << "antes: #{antes.join(', ')}" if antes.any?
      "#{tipo} #{classe}#{" (#{notas.join('; ')})" if notas.any?} #{registro.mostra_hifen?(classe) ? 'com' : 'sem'} hífen"
    end
  end
end

exit Lnln::Comando.rodar(ARGV) if $PROGRAM_NAME == __FILE__
