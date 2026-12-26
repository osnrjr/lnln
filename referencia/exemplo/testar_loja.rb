# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

# Teste com dois usuários (especificação, seção 10.6).  Rodar:  ruby testar_loja.rb
require 'json'
require 'minitest/autorun'
require_relative 'loja'

class TesteLoja < Minitest::Test
  CHAVE = JSON.parse(File.read(File.join(__dir__, '../../vetores-teste.json'), encoding: 'UTF-8'))['chave_de_teste']
  REDE = '198.51.100.7'

  # Cada teste recebe um banco novo, com um pedido de Bruno.
  def setup
    @bd = Loja.abrir_banco(':memory:', File.join(__dir__, 'esquema.sql'))
    @uuid, @codigo = Loja.criar_pedido(@bd, 'bruno', 'pedido de Bruno', chave: CHAVE)
  end

  def teardown = @bd.close

  def sortear = Lnln.gerar('Q9', chave: CHAVE)

  def test_ana_nao_ve_nem_muda_o_pedido_de_bruno_mesmo_com_os_identificadores_verdadeiros
    assert_nil Loja.buscar(@bd, 'ana', @codigo, REDE)
    assert_nil Loja.ver(@bd, 'ana', @uuid)
    refute Loja.alterar(@bd, 'ana', @uuid, 'trocado')
    refute Loja.excluir(@bd, 'ana', @uuid)
    assert_equal 'pedido de Bruno', Loja.ver(@bd, 'bruno', @uuid)
  end

  def test_bruno_consegue_tudo_a_recusa_a_ana_veio_da_permissao
    assert_equal @uuid, Loja.buscar(@bd, 'bruno', @codigo.downcase, '203.0.113.9')
    assert Loja.alterar(@bd, 'bruno', @uuid, 'novo')
    assert_equal 'novo', Loja.ver(@bd, 'bruno', @uuid)
    assert Loja.excluir(@bd, 'bruno', @uuid)
  end

  def test_sem_o_dono_na_consulta_nem_o_uuid_protege
    assert_equal 'pedido de Bruno', Loja.ver_ERRADO(@bd, 'ana', @uuid) # IDOR
  end

  def test_mesma_resposta_para_quem_pergunta_registros_diferentes_para_quem_observa
    errado = @codigo[0, 15] + (@codigo[15] == '1' ? '2' : '1')
    [@codigo, sortear, errado, 'abc'].each { |digitado| assert_nil Loja.buscar(@bd, 'ana', digitado, REDE) }
    linhas = @bd.execute('SELECT * FROM evento ORDER BY rowid')
    assert_equal %w[SEM_PERMISSAO INEXISTENTE VERIFICADOR_INVALIDO TAMANHO_INVALIDO], linhas.map(&:last)
    refute_includes linhas.join(' '), @codigo
  end

  def test_limite_por_usuario_ana_e_barrada_e_bruno_na_mesma_rede_nao
    Loja::MAXIMO.times { Loja.buscar(@bd, 'ana', sortear, REDE) }
    assert_raises(Loja::MuitasTentativas) { Loja.buscar(@bd, 'ana', @codigo, REDE) }
    assert_equal @uuid, Loja.buscar(@bd, 'bruno', @codigo, REDE)
  end

  def test_codigo_repetido_pede_outro_sorteio_codigo_invalido_nao
    outro = sortear
    sorteios = [@codigo, outro]
    assert_equal outro, Loja.criar_pedido(@bd, 'ana', 'x') { sorteios.shift }.last
    vezes = 0
    erro = assert_raises(SQLite3::ConstraintException) { Loja.criar_pedido(@bd, 'ana', 'x') { (vezes += 1) && 'A1A1A1A1A1A1A1A1' } }
    assert_match(/CHECK/, erro.message)
    assert_equal 1, vezes
  end
end
