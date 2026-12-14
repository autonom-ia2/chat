# frozen_string_literal: true

# A liberação dos agentes contratados (#3270) como atributo da conta, só para o campo do super admin
# (ContratadosLiberadosField) ler e o update do Administrate gravar. Quem precisa saber se a conta está liberada lê
# Autonomia::Agents::Contratados::Liberacao.liberado?(account, chave).
#
# #3719: o plano do contratado (`Autonomia::PlanoDeAgente`) também guarda a liberação. Até a página do plano no super
# admin (PR 5), quem liga e desliga continua sendo este campo, e salvar a conta espelha a escolha no plano: o plano que
# existe recebe a liberação marcada ou desmarcada, e o modelo marcado sem plano ganha um, liberado, com origem
# `super_admin`. Sem isso, desmarcar não pausaria a conta que a tarefa das contas atuais gravou como liberada.
module Autonomia::ContratadosLiberados
  extend ActiveSupport::Concern

  included do
    after_save :espelhar_liberacao_nos_planos, if: -> { @contratados_liberados_escolhidos }
  end

  def contratados_liberados
    Autonomia::Agents::Contratados::Liberacao.modelos(self)
  end

  # Recebe a lista de chaves marcadas no formulário (com o valor vazio do campo escondido, que desliga todas).
  def contratados_liberados=(valor)
    @contratados_liberados_escolhidos = true
    Autonomia::Agents::Contratados::Liberacao.atribuir(self, valor)
  end

  private

  def espelhar_liberacao_nos_planos
    @contratados_liberados_escolhidos = false
    Autonomia::Agents::Contratados::MODELOS.each_key do |chave|
      marcado = Autonomia::Agents::Contratados::Liberacao.liberado?(self, chave)
      plano = Autonomia::PlanoDeAgente.de(self, chave)
      if plano
        plano.update!(liberado: marcado) unless plano.liberado? == marcado
      elsif marcado
        comeco = Autonomia::Agents::Contratados::Gratis.inicio(self, chave)
        Autonomia::PlanosDeAgente.comecar!(account: self, agente: chave, origem: 'super_admin', liberado: true, gratis_desde: comeco,
                                           preco: Autonomia::Agents::Contratados::Gratis.preco_sem_plano(chave, comeco))
      end
    end
  end
end
