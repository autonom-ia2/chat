# Os eventos de domínio da ligação (#3637, item 2), para quem não lê a tabela de ligações: a Automação livre (os
# gatilhos "Ligação recebida", "Ligação perdida" e "Ligação encerrada com resumo") e o CRM (reavalia o card da conversa).
# Antes, a ligação só deixava a linha `activity` na conversa, e quase todo leitor descarta atividade: o card ficava
# parado e nenhuma automação podia reagir a uma ligação.
#
# - recebida: o cliente ligou. Sai quando o registro nasce (`incoming`), antes de alguém atender.
# - perdida: a ligação do cliente acabou sem ninguém falar com ele (nem pessoa, nem agente de IA, nem o celular da
#   empresa). Mesma régua da memória dos agentes (Autonomia::Agents::LinhaDoTempo.conversou?); a recusada no painel
#   também conta. Sai no commit que fecha o registro.
# - encerrada com resumo: o resumo da ligação ficou pronto (Waha::Ligacoes::Resumo#marcar!), na recebida e na feita.
#   Também quando fica pronto depois de um "Tentar de novo".
#
# Uma vez por ligação e por tipo: a marca fica em `meta['eventos']`, gravada por uma escrita condicional antes do
# despacho; quem chega depois (o resumo refeito, o commit repetido) não despacha de novo. O despacho que falha devolve a
# marca. A Automação ainda tem a marca
# dela (`<tipo>:<id da ligação>`), que não deixa a mesma automação começar duas vezes pelo mesmo fato.
#
# Os ganchos ficam aqui (depois do commit) e no Resumo#marcar!, fora do fim da ligação (Waha::Ligacoes::Fim e Status):
# valem para todo caminho que fecha o registro. Erro aqui vai para o log, sem a mensagem (pode ter dado do cliente), e
# nunca para quem fechou a ligação: o fim da ligação não pode cair por causa de um aviso.
module Call::Eventos
  extend ActiveSupport::Concern

  CHAVE = 'eventos'.freeze
  # O resumo que fica pronto muito depois da ligação não avisa: colar a chave da OpenAI refaz o resumo dos últimos 7 dias
  # (Waha::Ligacoes::ResumosParadosJob), e a automação mandaria mensagem ao cliente por uma ligação velha. A marca fica
  # gravada mesmo assim, e a ligação não avisa nunca mais.
  JANELA_DO_RESUMO = 1.day

  included do
    after_create_commit :avisar_recebida, if: :incoming?
    # Fim fora de ordem cria e fecha o registro na mesma transação: por isso também no create.
    after_commit :avisar_perdida, on: %i[create update], if: :perdida_agora?
  end

  # O resumo ficou pronto (Waha::Ligacoes::Resumo#marcar!).
  def avisar_resumo_pronto
    evento = Events::Types::LIGACAO_ENCERRADA_COM_RESUMO
    return marcar_evento(evento) unless acabou_ha_pouco?

    avisar(evento)
  end

  def perdida?
    incoming? && terminal? && !Autonomia::Agents::LinhaDoTempo.conversou?(self)
  end

  # A ligação acabou dentro da JANELA_DO_RESUMO. Também a régua do opt-out da campanha pela ligação (#3637,
  # CampaignJourney::OptOutReply.ligacao_resumida): o resumo refeito dias depois não avalia uma ligação velha.
  def acabou_ha_pouco?
    fim = meta.to_h['ended_at'].presence&.to_i || updated_at.to_i
    fim >= JANELA_DO_RESUMO.ago.to_i
  end

  private

  def perdida_agora?
    saved_change_to_status? && perdida?
  end

  def avisar_recebida
    avisar(Events::Types::LIGACAO_RECEBIDA)
  end

  def avisar_perdida
    avisar(Events::Types::LIGACAO_PERDIDA)
  end

  # O despacho que falha (a fila fora do ar) devolve a marca: o próximo que chegar (o resumo refeito) avisa de novo.
  def avisar(evento)
    return unless marcar_evento(evento)

    begin
      Rails.configuration.dispatcher.dispatch(evento, Time.zone.now, call: self)
    rescue StandardError
      desmarcar_evento(evento)
      raise
    end
  rescue StandardError => e
    Rails.logger.error("[ligacao][evento] não avisou evento=#{evento} call=#{id} #{e.class} em #{e.backtrace&.first}")
  end

  # Grava a marca só se ela ainda não existe; true para quem gravou. A marca entra também no `meta` em memória: quem
  # salvar este mesmo objeto depois com `update!(meta: meta.merge(...))` (Atendimento, Passagem, Ia::Ligacao) não a apaga.
  def marcar_evento(evento)
    marca = { evento => Time.zone.now.to_i }
    gravou = self.class.where(id: id).where("COALESCE(meta, '{}'::jsonb) #> ARRAY[?, ?]::text[] IS NULL", CHAVE, evento)
                 .update_all([ # rubocop:disable Rails/SkipsModelValidations
                               "meta = jsonb_set(COALESCE(meta, '{}'::jsonb), ARRAY[?]::text[], " \
                               "COALESCE(meta -> ?, '{}'::jsonb) || ?::jsonb)", CHAVE, CHAVE, marca.to_json
                             ]) == 1
    lembrar_marca(marca) if gravou
    gravou
  end

  def desmarcar_evento(evento)
    self.class.where(id: id).update_all(['meta = meta #- ARRAY[?, ?]::text[]', CHAVE, evento]) # rubocop:disable Rails/SkipsModelValidations
    atual = meta.to_h
    self.meta = atual.merge(CHAVE => atual[CHAVE].to_h.except(evento))
    clear_attribute_changes(%i[meta])
  end

  def lembrar_marca(marca)
    atual = meta.to_h
    self.meta = atual.merge(CHAVE => atual[CHAVE].to_h.merge(marca))
    clear_attribute_changes(%i[meta])
  end
end
