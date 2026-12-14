# A RESERVA DE GRAVAÇÃO do Seguro Auto Justos (#3273, T14 correção 2): todo PUT de plano (`Gravacao.gravar!`, o único
# ponto usado pela cotação, pela repetição dela, pela escolha do plano e pela proposta) passa pela `TravaDaProposta`
# (conversa + agente) antes da rede. Antes só a proposta reservava, e um `escolher` que já tinha passado da conferência
# ainda fazia PUT numa cotação em convert.
#
# SOB A TRAVA, SEM REDE: a proposta deste carro (`PropostaNoMesmoCarro`, nesta cotação ou noutra) impede o PUT
# (`Impedida`, com a situação dela: em curso, incerta ou gerada; quem chama recusa como antes da trava). A única que deixa
# passar é a reserva da própria chamada da proposta (`reserva_da_proposta`: a chave dela, estado `reservada`, nesta
# cotação). Um PUT desta cotação já na rede (a reserva de gravação recente de outra chamada) também impede: indisponível,
# tentar de novo. Sem nada disso, grava a reserva `gravado['gravando'] = { dono, tentada_em }` e commita; o PUT sai depois.
#
# A RESERVA SAI na escrita da gravação (`Gravacao#escrever!`, de novo sob a trava) ou, em qualquer falha antes dela
# (inclusive exceção que não é do cliente), no `ensure` do `Gravacao.gravar!` (`soltar`, que não levanta erro de banco
# e não esconde o erro original): só fica até envelhecer se o banco falhar ao soltar. A proposta,
# ao reservar, vê a reserva de gravação recente e responde em andamento, sem convert.
#
# RESERVA VELHA É ABANDONADA: mais velha que `EM_CURSO` (90 s), é substituída. Nenhum convert depende dela, só um PUT, e o
# PUT não passa desse tempo na nossa ponta (abertura 2 s, leitura 20 s, entrada até 11 s, `Justos::Requisicao`). Se o
# dono antigo ainda chegar à escrita, ela não é mais dele: vale como conflito (gravação incerta, indisponível), e a reserva
# do dono novo fica.
module Autonomia::Agents::Tools::Native::SeguroAuto::ReservaDaGravacao
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Carro = Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  Justos = Autonomia::Seguradoras::Justos
  CHAVE = 'gravando'.freeze
  LOCK_NAO_VEIO = [ActiveRecord::QueryCanceled, ActiveRecord::LockWaitTimeout].freeze

  # O PUT impedido pela proposta deste carro. `cotacao`: a relida sob a trava; `com_proposta`: a cotação com a proposta.
  class Impedida < StandardError
    attr_reader :cotacao, :com_proposta

    def initialize(cotacao:, com_proposta:)
      super('PUT impedido pela proposta deste carro')
      @cotacao = cotacao
      @com_proposta = com_proposta
    end
  end

  module_function

  # -> a cópia travada com a reserva commitada. Levanta `Impedida`, ou `Justos::Cliente::Erro` (`INDISPONIVEL`) com outro
  # PUT na rede ou a trava que não veio a tempo; nos dois casos nada foi à Justos.
  def reservar!(cotacao, dono, reserva_da_proposta)
    SeguroAuto::TravaDaProposta.com_cotacao(cotacao) do |travada|
      impedir_pela_proposta!(travada, reserva_da_proposta)
      raise Justos::Cliente::Erro, Justos::Codigos::INDISPONIVEL if ocupada?(travada)

      travada.update!(gravado: travada.gravado.to_h.merge(CHAVE => { 'dono' => dono, 'tentada_em' => Time.current.iso8601 }))
      travada
    end
  rescue *LOCK_NAO_VEIO
    raise Justos::Cliente::Erro, Justos::Codigos::INDISPONIVEL
  end

  # Tira a reserva, se ainda é deste dono. Roda no `ensure` do `Gravacao.gravar!`: nunca levanta erro de banco (trava que
  # não vem, conexão caída), para o erro original do PUT subir; a reserva então envelhece (log só com ids e a classe).
  def soltar(cotacao, dono)
    SeguroAuto::TravaDaProposta.com_cotacao(cotacao) do |travada|
      travada.update!(gravado: travada.gravado.to_h.except(CHAVE)) if minha?(travada, dono)
    end
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("[autonomia][seguro_auto] reserva_de_gravacao_presa conv=#{cotacao.conversation_id} cotacao=#{cotacao.id} " \
                      "#{e.class}")
  end

  # Um PUT desta cotação na rede agora: a reserva de gravação de quem quer que seja, ainda no prazo.
  def ocupada?(cotacao)
    gravando = cotacao.gravado.to_h[CHAVE]
    gravando.present? && Carro.recente?(gravando['tentada_em'], Time.current)
  end

  def minha?(cotacao, dono)
    cotacao.gravado.to_h.dig(CHAVE, 'dono') == dono
  end

  # O `gravado` novo da escrita, com a reserva de outro dono mantida (a deste dono sai com a escrita).
  def sem_a_minha(gravado_novo, travada, dono)
    alheia = travada.gravado.to_h[CHAVE]
    alheia.present? && !minha?(travada, dono) ? gravado_novo.merge(CHAVE => alheia) : gravado_novo
  end

  def impedir_pela_proposta!(travada, reserva_da_proposta)
    com_proposta = Carro.da(travada)
    return if com_proposta.nil? || propria?(travada, com_proposta, reserva_da_proposta)

    raise Impedida.new(cotacao: travada, com_proposta: com_proposta)
  end

  # A reserva da chamada da proposta que pediu este PUT: nesta cotação, `reservada`, com a chave dela.
  def propria?(travada, com_proposta, reserva_da_proposta)
    return false if reserva_da_proposta.nil? || com_proposta.id != travada.id

    com_proposta.proposta.to_h.values_at('estado', 'chave') == [Carro::RESERVADA, reserva_da_proposta]
  end
end
