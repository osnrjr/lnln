# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

# Responde às entradas de ../../ferramentas/comparar_motores.py: lê {operação: [argumentos]} e escreve {operação: [respostas]}.
require_relative 'registro'

CAMPOS = ->(r) { [r.valido?, r.erro, r.canonico, r.aviso] }

OPERACOES = {
  'normalizar' => ->(valor) { Lnln.normalizar(valor) },
  'formatar' => ->(valor, hifen = true) { Lnln.formatar(valor, hifen:) },
  'validar' => ->(valor) { CAMPOS.(Lnln.validar(valor)) },
  'validar_com_tipo' => ->(valor, tipo) { CAMPOS.(Lnln.validar(valor, tipo)) },
  'extrair_tipo' => ->(valor) { Lnln.extrair_tipo(valor) },
  'extrair_dados' => ->(valor) { Lnln.extrair_dados(valor) },
  'para_inteiro' => ->(valor) { Lnln.para_inteiro(valor).to_s },
  'de_inteiro' => ->(numero) { Lnln.de_inteiro(Integer(numero, 10)) },
  'candidatos_correcao' => ->(valor) { Lnln.candidatos_correcao(valor) },
  'gerar' => ->(tipo, chave, sorteio) { Lnln.gerar(tipo, chave:, sorteio: [sorteio].pack('H*')) },
  'sortear_tipo' => lambda do |classe, usados, chave|
    avisos = []
    [Lnln.sortear_tipo(classe, usados, chave:) { |tipo| avisos << tipo }, avisos]
  end,
  'conferir_registro' => ->(registro) { Lnln::Registro.conferir(registro).map(&:first) },
  'tipos_sorteaveis' => -> { Lnln.tipos_sorteaveis }
}.freeze

respostas = JSON.parse($stdin.read.force_encoding(Encoding::UTF_8)).to_h do |operacao, casos|
  [operacao, casos.map do |args|
    OPERACOES.fetch(operacao).call(*args)
  rescue ArgumentError, Lnln::ChaveInvalida
    'ERRO'
  end]
end
puts JSON.generate(respostas)
