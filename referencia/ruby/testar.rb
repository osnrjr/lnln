# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

# Testes do motor e do registro, os mesmos de ../python/test_lnln.py.  Rodar:  ruby testar.rb
require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'stringio'
require 'tmpdir'
require_relative 'registro'

ENV.delete(Lnln::VARIAVEL_CHAVE)
V = JSON.parse(File.read(File.join(__dir__, '../../vetores-teste.json'), encoding: 'UTF-8'))
CHAVE = V['chave_de_teste']

class TesteMotor < Minitest::Test
  def test_constantes_normativas
    assert_equal V.values_at('versao_especificacao', 'pesos', 'modulo', 'tipos_reservados'),
                 [Lnln::VERSAO, Lnln::PESOS, Lnln::MODULO, Lnln::TIPOS_RESERVADOS]
  end

  def test_vetores_validos
    V['validos'].each do |v|
      canonico, formatado = v.values_at('canonico', 'formatado')
      assert_equal canonico, Lnln.montar(v['dados_14'])
      assert_equal formatado, Lnln.formatar(canonico)
      assert_equal v.values_at('tipo', 'dados_14'), [Lnln.extrair_tipo(formatado), Lnln.extrair_dados(formatado)]
      assert_equal Lnln::Resultado.new(erro: nil, canonico:, aviso: nil), Lnln.validar(formatado)
      assert_equal v['inteiro'], Lnln.para_inteiro(formatado).to_s
      assert_equal canonico, Lnln.de_inteiro(v['inteiro'].to_i)
    end
    assert_raises(ArgumentError) { Lnln.para_inteiro('X') }
    [-1, Lnln::PARES * Lnln::POR_TIPO, '1', 1.0].each { |n| assert_raises(ArgumentError) { Lnln.de_inteiro(n) } }
  end

  def test_vetores_invalidos
    V['invalidos'].each do |v|
      r = Lnln.validar(v['entrada'])
      refute r.valido?
      assert_equal v['erro'], r.erro
    end
    assert_equal Lnln::TAMANHO_INVALIDO, Lnln.validar(nil).erro
  end

  def test_normalizacao_e_tipo_esperado
    V['normalizacao'].each { |v| assert_equal v['canonico'], Lnln.validar(v['entrada']).canonico }
    assert_equal 'I1', Lnln.normalizar("i1-\u0131\u0130\u017F\u212A")   # letras de fora do ASCII nunca viram I, S nem K
    assert_equal 'Q9', Lnln.normalizar("q\xFF9")                         # bytes inválidos não interrompem o programa
    V['tipo_esperado'].each do |v|
      r = Lnln.validar(v['entrada'], v['tipo_esperado'])
      assert r.valido?
      v['aviso'] ? assert_equal(v['aviso'], r.aviso) : assert_nil(r.aviso)
    end
    ['', 'q9', "Q9\n", ['Q9', nil]].each { |tipo| assert_raises(ArgumentError) { Lnln.validar(V['validos'][0]['canonico'], tipo) } }
  end

  def test_toda_troca_de_um_caractere_e_toda_transposicao_sao_detectadas
    V['validos'].each do |v|
      s = v['canonico']
      16.times do |i|
        (Lnln::LETRAS + Lnln::DIGITOS + '0').each_char do |ch|
          refute Lnln.validar(s[0, i] + ch + s[i + 1..]).valido?, "#{s}: troca na posição #{i + 1}" if ch != s[i]
        end
        (i + 1...16).each do |j|
          t = s.dup
          t[i], t[j] = s[j], s[i]
          refute Lnln.validar(t).valido?, "#{s}: transposição #{i + 1}-#{j + 1}" if s[i] != s[j]
        end
      end
    end
  end

  def test_derivacao_da_chave
    V['derivacao_tipo'].each { |v| assert_equal v['tipo'], Lnln.sortear_tipo(v['classe'], v['usados'], chave: CHAVE) }
    outra = V['derivacao_tipo_outra_chave']
    outra['tipos'].each { |v| assert_equal v['tipo'], Lnln.sortear_tipo(v['classe'], chave: outra['chave']) }
    V['derivacao_id'].each { |v| assert_equal v['canonico'], Lnln.gerar(v['tipo'], chave: CHAVE, sorteio: [v['sorteio_hex']].pack('H*')) }
    todos = Lnln.tipos_sorteaveis
    assert_equal 230, (todos.uniq - Lnln::TIPOS_RESERVADOS).size
    assert_match(/cheio/, assert_raises(ArgumentError) { Lnln.sortear_tipo('pedido', todos, chave: CHAVE) }.message)
    assert_equal 'A1', Lnln.sortear_tipo('pedido', todos.drop(1), chave: CHAVE)
  end

  def test_geracao
    codigos = Array.new(300) { Lnln.gerar('R1', chave: CHAVE) }.uniq
    assert_equal 300, codigos.size
    codigos.each { |codigo| assert_equal [nil, codigo, nil], Lnln.validar(codigo, 'R1').deconstruct_keys(nil).values }
    ['R0', '1R', 'r1', 'R', 'R11', '11', '', "R1\n", "R1\nX", nil].each do |tipo|
      assert_raises(ArgumentError) { Lnln.gerar(tipo, chave: CHAVE) }
    end
  end

  def test_chave_obrigatoria_e_nunca_exibida
    quase = "#{CHAVE[1..]}g"
    [nil, '', 'abc', CHAVE[1..], quase, "#{CHAVE}\n", "x\n#{CHAVE}"].each do |ruim|
      refute_includes assert_raises(Lnln::ChaveInvalida) { Lnln.gerar('R1', chave: ruim) }.full_message, quase[0, 8]
    end
    assert_raises(Lnln::ChaveInvalida) { Lnln.gerar('R1') }
    ENV[Lnln::VARIAVEL_CHAVE] = CHAVE
    assert Lnln.validar(Lnln.gerar('R1')).valido?
    assert_match(/\A[0-9a-f]{64}\z/, Lnln.nova_chave)
  ensure
    ENV.delete(Lnln::VARIAVEL_CHAVE)
  end

  def test_candidatos_de_correcao
    certo = V['validos'][0]['canonico']
    assert_includes Lnln.candidatos_correcao(certo[0, 15] + (certo[15] == '1' ? '2' : '1')), certo
    assert_empty Lnln.candidatos_correcao(certo)
  end
end

class TesteRegistro < Minitest::Test
  Registro = Lnln::Registro

  def setup
    @pasta = Dir.mktmpdir('lnln-')
    @arquivo = File.join(@pasta, 'tipos.json')
    @avisos = []
  end

  def teardown = FileUtils.remove_entry(@pasta)

  def opcoes(chave = CHAVE) = { chave:, avisar: ->(texto) { @avisos << texto } }
  def criar(chave = CHAVE) = Registro.criar(@arquivo, **opcoes(chave))
  def abrir(chave = CHAVE) = Registro.new(@arquivo, **opcoes(chave))
  def recusa(regex, erro = ArgumentError, &) = assert_match(regex, assert_raises(erro, &).message)

  def test_conferir_cada_conflito
    V['registros'].each { |v| assert_equal v['erros'], Registro.conferir(v['registro']).map(&:first) }
    assert_equal 'ESTRUTURA_INVALIDA', Registro.conferir(nil)[0][0]
    quebrado = { 'versao' => '1.0.2', 'tipos' => [{ 'classe' => "\xFF", 'tipo' => "\xFF" }] } # não é UTF-8
    assert_equal %w[CLASSE_INVALIDA TIPO_INVALIDO], Registro.conferir(quebrado).map(&:first)
  end

  def test_registrar_e_estavel_e_nao_repete
    r = criar
    tipos = Array.new(230) { |i| r.registrar("classe_#{i}") }
    assert_equal Lnln.tipos_sorteaveis, tipos.sort
    recusa(/cheio.*escolha um reservado/) { r.registrar('mais_uma') }
    reaberto = abrir(Lnln.nova_chave) # outra chave não muda o que já existe
    assert_equal tipos, reaberto.tipos.values
    assert_equal tipos[7], reaberto.registrar('classe_7')
    assert_equal %w[Z6 Z6], %w[extra_1 extra_2].map { |classe| r.registrar(classe, reservado: 'Z6') }
  end

  def test_trocar_ou_perder_a_chave
    antes = criar
    ids = Array.new(40) { |i| "classe_#{i}" }.to_h { |c| antes.registrar(c) && [c, antes.gerar(c)] }
    depois = abrir(Lnln.nova_chave)
    40.times { |i| depois.registrar("nova_#{i}") }
    assert_equal 80, depois.tipos.values.uniq.size
    ids.each do |classe, id|
      assert_equal antes.tipo(classe), depois.tipo(classe)
      assert_nil depois.validar(id, classe).aviso
    end
    assert_equal antes.tipo('classe_0'), abrir(nil).registrar('classe_0')
    assert_raises(Lnln::ChaveInvalida) { abrir(nil).registrar('outra') }
    refute_includes antes.inspect, CHAVE
  end

  def test_tipo_com_dono_avisa_e_sorteia_o_proximo
    tipos = V['derivacao_tipo'].select { |v| v['classe'] == 'pedido' }.map { |v| v['tipo'] }
    File.write(@arquivo, JSON.generate({ versao: '1.0.2', tipos: [{ classe: 'antiga', tipo: tipos[0] }] }))
    assert_equal tipos[1], abrir.registrar('pedido')
    assert_match(/#{tipos[0]} já pertence a antiga/, @avisos[0])
  end

  def test_reservado_so_por_escolha
    sem_chave = criar(nil) # escolher não sorteia, então não usa a chave
    assert_equal 'Z9', sem_chave.registrar('sistema', reservado: 'Z9')
    assert_includes File.read(@arquivo), '"reservado": true'
    [%w[sistema Z8], %w[outra A1], %w[outra Z5], ['outra', '']].each do |classe, reservado|
      assert_raises(ArgumentError) { sem_chave.registrar(classe, reservado:) }
    end
    sem_chave.registrar('auditoria', reservado: 'Z9')
    assert_match(/Z9 também é o tipo de sistema.*tabela única/, @avisos[0])
    assert_raises(Lnln::ChaveInvalida) { sem_chave.gerar('sistema') }
    id = abrir.gerar('sistema')
    assert_equal %w[sistema auditoria], abrir.classes(id)
    assert_nil abrir.validar(id, 'auditoria').aviso
  end

  def test_nome_malicioso_nao_altera_o_arquivo
    r = criar
    texto = File.read(@arquivo)
    ['a", "tipo": "Z8', "a\nb", "a\n", 'Pedido', '', "a\xFF", nil].each do |classe|
      assert_raises(Lnln::RegistroInvalido, ArgumentError) { r.registrar(classe, reservado: 'Z9') }
      assert_raises(ArgumentError) { r.registrar(classe) }
    end
    assert_equal texto, File.read(@arquivo)
  end

  def test_registros_simultaneos_em_processos_e_threads
    r = criar
    programa = <<~RUBY
      require ARGV[0]
      r = Lnln::Registro.new(ARGV[1], chave: ARGV[2])
      $stdout.puts 'pronto'
      $stdout.flush
      $stdin.gets
      10.times { |i| r.registrar("p\#{ARGV[3]}_\#{i}") }
    RUBY
    filhos = Array.new(3) do |n|
      Open3.popen2(RbConfig.ruby, '-e', programa, File.join(__dir__, 'registro.rb'), @arquivo, CHAVE, n.to_s)
    end
    filhos.each { |_, saida, _| assert_equal "pronto\n", saida.gets } # todos abriram o arquivo vazio
    filhos.each { |entrada, _, _| entrada.puts }
    Array.new(20) { |i| Thread.new { r.registrar("t_#{i}") } }.each(&:join)
    filhos.each { |_, _, processo| assert processo.value.success? }
    assert_equal [50, 50], [abrir.tipos.size, abrir.tipos.values.uniq.size]
    assert_equal ['tipos.json'], Dir.children(@pasta)
  end

  def test_trava_abandonada_e_apontada
    r = criar
    File.write("#{@arquivo}.trava", '')
    espera = Registro.espera_trava
    Registro.espera_trava = 0
    recusa(/apague .*trava/, RuntimeError) { r.registrar('pedido') }
    assert_empty abrir.tipos
  ensure
    Registro.espera_trava = espera
  end

  def test_gerar_validar_e_emitir_por_classe
    r = criar
    r.registrar('pedido')
    r.registrar('cliente')
    r.registrar('sistema', reservado: 'Z9')
    id = r.gerar('pedido')
    assert_nil r.validar(id).aviso
    assert_nil r.validar(id, 'pedido').aviso
    assert_equal ['pedido'], r.classes(id)
    assert_equal [true, Lnln::TIPO_DIFERENTE], [r.validar(id, 'cliente').valido?, r.validar(id, 'cliente').aviso]
    assert_raises(KeyError) { r.gerar('nao_registrada') }
    recebidos = []
    emitido = r.emitir('sistema') do |codigo, unica|
      assert_equal true, unica
      (recebidos << codigo).size == 3
    end
    assert_equal [3, emitido], [recebidos.uniq.size, recebidos[2]]
    recusa(/já existiam/, RuntimeError) { r.emitir('pedido') { false } }
    vezes = 0
    assert_raises(IOError) { r.emitir('pedido') { (vezes += 1) && raise(IOError, 'banco') } }
    assert_equal 1, vezes # outro erro do banco não é colisão
    assert_raises(TypeError) { r.emitir('pedido') { vezes += 1 } } # nem uma resposta que não seja true ou false
    assert_equal 2, vezes
  end

  def test_registro_ausente_nao_cria_outro_sozinho
    recusa(/git.*refazer.*novo/, Lnln::RegistroAusente) { abrir }
    r = criar
    r.registrar('pedido')
    File.delete(@arquivo) # sumiu com o sistema aberto
    assert_raises(Lnln::RegistroAusente) { r.registrar('cliente') }
    assert_empty Dir.children(@pasta)
    criar
    recusa(/já existe/, RuntimeError) { criar }
    assert_raises(Errno::ENOENT) { Registro.criar(File.join(@pasta, 'nao', 'tipos.json')) }
  end

  def test_refazer_pelos_codigos_gravados
    original = criar
    20.times { |i| original.registrar("classe_#{i}") }
    %w[sistema auditoria].each { |classe| original.registrar(classe, reservado: 'Z9') }
    gravados = original.tipos.keys.flat_map { |c| [[c, original.gerar(c)], [c, Lnln.formatar(original.gerar(c))]] }
    texto = File.read(@arquivo)
    File.delete(@arquivo)
    Registro.refazer(@arquivo, gravados, chave: nil)
    assert_equal texto, File.read(@arquivo)
    recusa(/já existe/, RuntimeError) { Registro.refazer(@arquivo, gravados) }
  end

  def test_refazer_so_grava_depois_das_decisoes
    gravados = [%w[pedido Q9], %w[pedido B3], %w[cliente B3], %w[produto E5]]
    recusa(/pedido tem os tipos Q9, B3.*B3 está em pedido, cliente/) { Registro.refazer(@arquivo, gravados) }
    [{ 'pedido' => 'A1' }, { 'nao_existe' => 'Q9', 'pedido' => 'Q9' }].each do |atuais|
      recusa(/não é um tipo de/) { Registro.refazer(@arquivo, gravados, atuais:, compartilhar: true) }
    end
    ['Q9N5-S3F4-V6F3-Z3K6', 'K12WF22MT5RQ7L', '', nil].each do |ruim|
      recusa(/Código inválido em pedido/) { Registro.refazer(@arquivo, [['pedido', ruim]]) }
    end
    assert_empty Dir.children(@pasta)
    r = Registro.refazer(@arquivo, gravados, atuais: { 'pedido' => 'Q9' }, compartilhar: true, **opcoes)
    assert_equal({ 'pedido' => 'Q9', 'cliente' => 'B3', 'produto' => 'E5' }, r.tipos)
    assert_equal ['B3'], r.anteriores('pedido')
    assert_equal([true, true, false], %w[pedido cliente produto].map { |c| r.usa_tabela_unica?(c) })
    assert_nil r.validar(Lnln.montar('B3A1A1A1A1A1A1'), 'pedido').aviso # tipo antigo segue reconhecido
    227.times { |i| r.registrar("classe_#{i}") }
    assert_equal 230, r.tipos.values.uniq.size # Q9, B3 e E5 nunca voltam ao sorteio
  end

  def test_hifen_geral_e_por_classe
    r = criar
    r.registrar('pedido')
    r.registrar('cliente')
    r.definir_hifen(false)
    r.definir_hifen(true, 'pedido')
    r.registrar('produto') # registrar não apaga a configuração
    assert_equal([true, false, false, false], ['pedido', 'cliente', 'produto', nil].map { |c| abrir.mostra_hifen?(c) })
    id = r.gerar('pedido')
    assert_match Lnln::CANONICA, id
    assert_equal Lnln.formatar(id), r.exibir(id)
    r.definir_hifen(nil, 'pedido')
    assert_equal id, r.exibir(id)
    assert_raises(KeyError) { r.definir_hifen(true, 'nao_registrada') }
    [nil, 'sim'].each { |ruim| assert_raises(ArgumentError) { r.definir_hifen(ruim) } }
    V['exibicao'].each do |v|
      File.write(@arquivo, JSON.generate(v['registro']))
      assert_equal v['exibido'], abrir.exibir(v['entrada'], v['classe'])
    end
  end

  def test_recusa_arquivo_com_conflito_ou_que_nao_e_json
    File.write(@arquivo, JSON.generate(V['registros'].find { |v| v['erros'].include?('TIPO_DUPLICADO') }['registro']))
    recusa(/TIPO_DUPLICADO/, Lnln::RegistroInvalido) { abrir }
    ['', '{', '{"versao": "1.0.2", "tipos": []}x'].each do |ruim|
      File.write(@arquivo, ruim)
      assert_raises(JSON::ParserError) { abrir }
    end
  end

  # Roda o comando, compara o código de saída e procura o texto.
  def comando(codigo, regex, *args)
    saida = StringIO.new
    assert_equal [codigo, args], [Lnln::Comando.rodar(args, saida:, erros: saida), args], saida.string
    assert_match regex, saida.string
  end

  def test_linha_de_comando
    env = File.join(@pasta, '.env')
    csv = File.join(@pasta, 'codigos.csv')
    File.write(env, "OUTRA=1\r\nLNLN_CHAVE=\"#{CHAVE}\"\r\n")
    comando(1, /Registro não encontrado/, 'registrar', @arquivo, 'pedido', '--env', env)
    comando(0, /Registro novo/, 'novo', @arquivo)
    comando(1, /já existe/, 'novo', @arquivo)
    comando(1, /Defina LNLN_CHAVE/, 'registrar', @arquivo, 'pedido')
    comando(0, /pedido com hífen\n.. cliente/, 'registrar', @arquivo, 'pedido', 'cliente', '--env', env)
    comando(0, /2 de 230 tipos sorteáveis em uso; classes que usam a tabela única: nenhuma/, 'conferir', @arquivo)
    comando(1, /uma classe por vez/, 'registrar', @arquivo, 'um', 'dois', '--reservado', 'Z7')
    comando(0, /Z7 sistema \(reservado; tabela única\)/, 'registrar', @arquivo, 'sistema', '--reservado=Z7')
    comando(0, /cliente sem hífen/, 'hifen', @arquivo, 'nao')
    comando(0, /pedido com hífen\n.. cliente sem hífen/, 'hifen', @arquivo, 'sim', 'pedido')
    comando(1, /não registrada/, 'hifen', @arquivo, 'sim', 'nao_existe')
    comando(1, /Erro/, 'hifen', @arquivo, 'geral')
    comando(0, /\ALNLN_CHAVE=[0-9a-f]{64}\n\z/, 'chave')
    [[], ['nada'], ['novo'], ['hifen', @arquivo, 'talvez'], ['listar', @arquivo, '--env', env], ['registrar', @arquivo, 'x', '--env']]
      .each { |errado| comando(2, /Erro/, *errado) }
    File.write(@arquivo, File.read(@arquivo).gsub('cliente', 'pedido'))
    comando(1, /CLASSE_DUPLICADA/, 'conferir', @arquivo)
    File.delete(@arquivo)
    File.write(csv, "pedido,Q9\r\npedido, B3\r\n\"cliente\",B3\r\n")
    comando(1, /Falta decidir/, 'refazer', @arquivo, csv)
    comando(2, /classe=tipo/, 'refazer', @arquivo, csv, '--atual', 'pedido')
    comando(0, /Q9 pedido \(tabela única; antes: B3\)/, 'refazer', @arquivo, csv, '--atual', 'pedido=Q9', '--compartilhar')
    File.delete(@arquivo)
    ['', "pedido\n", "classe,codigo\n"].each do |ruim|
      File.write(csv, ruim)
      comando(1, /Erro/, 'refazer', @arquivo, csv)
    end
    refute File.exist?(@arquivo)
  end
end
