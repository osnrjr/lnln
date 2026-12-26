# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

require 'openssl'
require 'securerandom'

# LNLN 1.0.2: identificador interno legível por pessoas.
#
#   Lnln.validar('Q9N5-S3F4-V6F3-Z3K5').valido?   # => true
#   Lnln.gerar('Q9')                              # usa LNLN_CHAVE; grave com UNIQUE
#
# Válido não quer dizer existente nem permitido: filtre sempre pelo dono (exemplo em ../exemplo/loja.rb).
# Requer Ruby 3.2 ou mais novo. Sem gems. Especificação: ../../LNLN.md.
module Lnln
  VERSAO = '1.0.2'
  LETRAS = ('A'..'Z').to_a.join.freeze
  DIGITOS = '123456789'
  PESOS = [46, 63, 167, 195, 57, 178, 204, 198, 104, 17, 225, 218, 118, 202].freeze
  MODULO = 233
  PARES = 234              # 26 letras × 9 números
  POR_TIPO = PARES**6      # combinações dos 12 caracteres sorteados
  SORTEAVEIS = 230         # A1 a Z5
  TIPOS_RESERVADOS = %w[Z6 Z7 Z8 Z9].freeze # nunca saem do sorteio: só por escolha do programador
  VARIAVEL_CHAVE = 'LNLN_CHAVE'

  # Em Ruby, ^ e $ casam em cada linha do texto. Só \A e \z marcam o começo e o fim.
  CANONICA = /\A(?:[A-Z][1-9]){8}\z/
  TIPO = /\A[A-Z][1-9]\z/
  CLASSE = /\A[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*\z/
  CHAVE = /\A[0-9a-fA-F]{64}\z/

  # Erros de validação, na ordem em que são conferidos, e o aviso.
  TAMANHO_INVALIDO = 'TAMANHO_INVALIDO'
  FORMATO_INVALIDO = 'FORMATO_INVALIDO'
  VERIFICADOR_INVALIDO = 'VERIFICADOR_INVALIDO'
  TIPO_DIFERENTE = 'TIPO_DIFERENTE'

  # Chave ausente ou sem 64 dígitos hexadecimais. A mensagem nunca mostra a chave.
  class ChaveInvalida < StandardError
    def initialize(mensagem = "Defina #{VARIAVEL_CHAVE} com 64 dígitos hexadecimais. Crie uma com: ruby registro.rb chave") = super
  end

  # Todo objeto é verdadeiro em Ruby: use valido?, e não o próprio resultado, numa condição.
  Resultado = Data.define(:erro, :canonico, :aviso) do
    def valido? = erro.nil?
  end

  module_function

  # Confere um texto por inteiro. Texto com bytes inválidos não casa, em vez de interromper o programa.
  def casa?(regex, valor) = valor.is_a?(String) && valor.valid_encoding? && regex.match?(valor)

  # Somente A–Z/0–9, em maiúsculas. Retira o resto ANTES de converter: nada de fora do ASCII pode virar letra.
  def normalizar(valor) = valor.to_s.b.delete('^A-Za-z0-9').upcase(:ascii).force_encoding(Encoding::UTF_8)

  # Forma de exibição, LNLN-LNLN-LNLN-LNLN. Só para mostrar; grave a forma sem hífens.
  def formatar(valor, hifen: true)
    c = normalizar(valor)
    hifen && c.size == 16 ? c.scan(/.{4}/).join('-') : c
  end

  # A=1 … Z=26; os números 1–9 valem o próprio número.
  def valor_caractere(caractere)
    LETRAS.index(caractere)&.succ || DIGITOS.index(caractere)&.succ || raise(ArgumentError, 'Caractere fora do alfabeto LNLN')
  end

  # Par LN de um índice de 0 a 233 (0 = A1 … 232 = Z8, 233 = Z9).
  def par(indice) = LETRAS[indice / 9] + DIGITOS[indice % 9]

  # Escreve n em base 234, com um par LN por algarismo, do mais para o menos significativo.
  def em_pares(numero, quantos) = (quantos - 1).downto(0).map { |i| par(numero / PARES**i % PARES) }.join

  # Par verificador dos 14 caracteres de dados (posições 1–2 e 5–16, nessa ordem).
  def calcular_verificador(dados14)
    raise ArgumentError, "São necessários 14 caracteres de dados; recebidos #{dados14.size}" unless dados14.size == 14

    par(dados14.chars.zip(PESOS).sum { |caractere, peso| valor_caractere(caractere) * peso } % MODULO)
  end

  # Insere o par verificador nas posições 3 e 4 e devolve o identificador canônico.
  def montar(dados14) = dados14[0, 2] + calcular_verificador(dados14) + dados14[2..]

  # Os 14 caracteres de dados (o identificador sem as posições 3 e 4).
  def extrair_dados(valor)
    c = normalizar(valor)
    raise ArgumentError, 'O identificador canônico tem 16 caracteres' unless c.size == 16

    c[0, 2] + c[4..]
  end

  # O tipo da entidade (posições 1 e 2).
  def extrair_tipo(valor) = normalizar(valor)[0, 2]

  # Confere na ordem normativa e informa o primeiro erro: tamanho, formato e verificador.
  #
  # O tipo não invalida: se o código for de outro, continua válido e traz o aviso TIPO_DIFERENTE. Quem decide é a busca na
  # tabela da classe. tipo_esperado é um tipo ou uma lista deles.
  def validar(valor, tipo_esperado = nil)
    c = normalizar(valor)
    erro = if c.size != 16 then TAMANHO_INVALIDO
           elsif !CANONICA.match?(c) then FORMATO_INVALIDO
           elsif calcular_verificador(c[0, 2] + c[4..]) != c[2, 2] then VERIFICADOR_INVALIDO
           end
    return Resultado.new(erro:, canonico: '', aviso: nil) if erro

    esperados = Array(tipo_esperado).each { |tipo| exigir_tipo(tipo) }
    aviso = TIPO_DIFERENTE unless tipo_esperado.nil? || esperados.include?(c[0, 2])
    Resultado.new(erro: nil, canonico: c, aviso:)
  end

  def exigir_tipo(tipo)
    raise ArgumentError, 'Tipo inválido: use uma letra A–Z e um número 1–9 (ex.: R1)' unless casa?(TIPO, tipo)
  end

  # ------------------------------------------------------------ chave e geração

  # Chave nova para o .env: 32 bytes do gerador seguro, em 64 dígitos hexadecimais.
  def nova_chave = SecureRandom.hex(32)

  # HMAC-SHA256 da chave sobre "LNLN-1.0.2|uso|contexto|complemento", lido como inteiro de 256 bits, módulo modulo.
  def derivar(chave, uso, contexto, complemento, modulo)
    raise ChaveInvalida unless casa?(CHAVE, chave)

    OpenSSL::HMAC.hexdigest('SHA256', [chave].pack('H*'), "LNLN-#{VERSAO}|#{uso}|#{contexto}|#{complemento}").to_i(16) % modulo
  end

  # Cria um identificador válido para o tipo, a partir da chave do projeto e de 16 bytes sorteados pelo sistema.
  #
  # sorteio serve só para testes: com ele, o resultado é sempre o mesmo. A unicidade NÃO é garantida aqui: use UNIQUE no
  # banco e tente de novo em caso de colisão (Registro#emitir).
  def gerar(tipo, chave: ENV.fetch(VARIAVEL_CHAVE, nil), sorteio: SecureRandom.bytes(16))
    exigir_tipo(tipo)
    raise ArgumentError, 'O sorteio tem 16 bytes' unless sorteio.bytesize == 16

    montar(tipo + em_pares(derivar(chave, 'id', tipo, sorteio.unpack1('H*'), POR_TIPO), 6))
  end

  # Tipo de uma classe nova: HMAC da chave sobre o nome da classe, módulo 230 (A1–Z5). Se o tipo já for de outra classe,
  # chama o bloco com ele e repete com a tentativa seguinte. Nunca devolve um reservado.
  def sortear_tipo(classe, usados = [], chave: ENV.fetch(VARIAVEL_CHAVE, nil))
    unless casa?(CLASSE, classe)
      raise ArgumentError, "Nome de classe inválido: #{classe.inspect}. Use minúsculas sem acento (ex.: pedido, vendas.pedido)"
    end
    if (tipos_sorteaveis - usados).empty?
      raise ArgumentError, "Registro cheio: os #{SORTEAVEIS} tipos sorteáveis já têm dono. Para continuar, escolha um " \
                           'reservado (Z6 a Z9), que aceita várias classes'
    end
    (0..).each do |tentativa|
      tipo = par(derivar(chave, 'tipo', classe, tentativa, SORTEAVEIS))
      return tipo unless usados.include?(tipo)

      yield tipo if block_given?
    end
  end

  # Os 230 tipos que o sorteio pode dar (A1 a Z5), sem os reservados.
  def tipos_sorteaveis = Array.new(SORTEAVEIS) { |i| par(i) }

  # ------------------------------------------------------------ forma compacta e correção

  # Forma compacta para o banco: tipo e sorteados em base 234, sem o verificador. Cabe em 56 bits.
  def para_inteiro(valor)
    r = validar(valor)
    raise ArgumentError, "Identificador inválido: #{r.erro}" unless r.valido?

    extrair_dados(r.canonico).scan(/../).reduce(0) { |n, ln| n * PARES + LETRAS.index(ln[0]) * 9 + DIGITOS.index(ln[1]) }
  end

  # Identificador canônico a partir da forma compacta.
  def de_inteiro(numero)
    unless numero.is_a?(Integer) && numero.between?(0, PARES * POR_TIPO - 1)
      raise ArgumentError, 'Inteiro fora do intervalo do LNLN'
    end

    montar(em_pares(numero, 7))
  end

  # Para atendimento humano: identificadores válidos que diferem do informado em um só caractere. Confirme no banco e
  # nunca corrija automaticamente.
  def candidatos_correcao(valor)
    c = normalizar(valor)
    return [] if !CANONICA.match?(c) || validar(c).valido?

    (0...16).flat_map do |i|
      (i.even? ? LETRAS : DIGITOS).chars.reject { |ch| ch == c[i] }.map { |ch| c[0, i] + ch + c[i + 1..] }
    end.select { |candidato| validar(candidato).valido? }
  end
end
