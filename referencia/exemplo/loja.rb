# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# frozen_string_literal: true

require 'sqlite3'
require_relative '../ruby/lnln'

# Exemplo didático: o conjunto mínimo da especificação (seção 10.6) sem framework, com SQLite.
#
# O LNLN não protege nada sozinho. Quem corrige IDOR e BOLA é o "AND dono = ?" de cada consulta.
# usuario vem sempre da sessão, no servidor, e nunca do que a pessoa enviou.
module Loja
  TIPO_PEDIDO = 'Q9' # num projeto, vem do tipos.json
  MAXIMO = 10        # falhas por minuto e por usuário; ajuste ao uso real
  JANELA = 60
  REPETIDO = 2067    # SQLITE_CONSTRAINT_UNIQUE

  # Num sistema web: resposta 429.
  class MuitasTentativas < StandardError; end

  module_function

  def abrir_banco(caminho, esquema)
    bd = SQLite3::Database.new(caminho)
    bd.extended_result_codes = true
    bd.execute_batch(File.read(esquema, encoding: 'UTF-8'))
    bd
  end

  # Insere e, se o banco recusar por repetição, tenta de novo. Nunca consulta antes. Devolve [uuid, código].
  # O bloco só serve ao teste de colisão; em uso normal, chame sem ele.
  def criar_pedido(bd, usuario, descricao, chave: ENV.fetch(Lnln::VARIAVEL_CHAVE, nil))
    5.times do
      uuid = SecureRandom.uuid
      codigo = block_given? ? yield : Lnln.gerar(TIPO_PEDIDO, chave:)
      bd.execute('INSERT INTO pedido (uuid, id_interno, dono, descricao) VALUES (?, ?, ?, ?)', [uuid, codigo, usuario, descricao])
      return [uuid, codigo]
    rescue SQLite3::ConstraintException => e
      raise unless e.code == REPETIDO # senão, sorteia outro
    end
    raise '5 códigos seguidos já existiam. Verifique o gerador e o banco.'
  end

  # ------------------------------------------------------------ rotas: UUID e dono

  def ver(bd, usuario, uuid) = bd.get_first_value('SELECT descricao FROM pedido WHERE uuid = ? AND dono = ?', [uuid, usuario])

  def alterar(bd, usuario, uuid, descricao)
    bd.execute('UPDATE pedido SET descricao = ? WHERE uuid = ? AND dono = ?', [descricao, uuid, usuario])
    bd.changes == 1
  end

  def excluir(bd, usuario, uuid)
    bd.execute('DELETE FROM pedido WHERE uuid = ? AND dono = ?', [uuid, usuario])
    bd.changes == 1
  end

  # NÃO COPIE. Falta o dono: qualquer pessoa que tenha o UUID vê o pedido. O teste mostra a falha.
  def ver_ERRADO(bd, _usuario, uuid) = bd.get_first_value('SELECT descricao FROM pedido WHERE uuid = ?', [uuid])

  # ------------------------------------------------------------ busca: LNLN e dono

  # UUID do pedido, para abrir a página, ou nil. Código inválido, inexistente ou de outra pessoa dão a MESMA resposta; só o
  # registro interno os distingue.
  def buscar(bd, usuario, digitado, origem)
    agora = Time.now.to_f
    falhas = bd.get_first_value('SELECT COUNT(*) FROM evento WHERE usuario = ? AND quando > ?', [usuario, agora - JANELA])
    raise MuitasTentativas if falhas >= MAXIMO

    r = Lnln.validar(digitado)
    evento = r.erro
    if r.valido?
      uuid = bd.get_first_value('SELECT uuid FROM pedido WHERE id_interno = ? AND dono = ?', [r.canonico, usuario])
      return uuid if uuid

      existe = bd.get_first_value('SELECT 1 FROM pedido WHERE id_interno = ?', [r.canonico])
      evento = existe ? 'SEM_PERMISSAO' : 'INEXISTENTE'
    end
    bd.execute('INSERT INTO evento VALUES (?, ?, ?, ?, ?)', [agora, usuario, origem, 'busca de pedido', evento]) # sem o código
    nil
  end
end
