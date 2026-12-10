# A ligação que o cliente fez é resposta à campanha (#3637, regra do Rodrigo, 10/12/2026): qualquer ligação RECEBIDA
# depois do envio, atendida ou não, marca "respondeu" (CampaignJourney::ReplyMarker) e tira o cliente do reenvio a quem
# não respondeu (CampaignJourney::Reenvio::QuemRecebe). No opt-out da primeira resposta (CampaignJourney::OptOutReply),
# ela só entra com o resumo pronto: é o resumo que vai ao modelo.
#
# - Na caixa WAHA com as mensagens ricas, a ligação é uma linha de atividade com `waha_call_summary`
#   (Waha::RichNative::Inbound::Call). A ligação FEITA pela equipe usa a mesma linha, com `direcao: 'saida'`
#   (Waha::Ligacoes::LinhaDeSaida), e não é resposta. A mensagem do desfecho que o conector esconde é a mesma ligação,
#   já na linha, e também não conta.
# - No WhatsApp Oficial (e na caixa WAHA sem as mensagens ricas), a ligação recebida já chega como mensagem `incoming`
#   e conta como qualquer resposta, como antes.
module CampaignJourney::LigacaoRecebida
  SUMMARY_KEY = Waha::RichNative::Inbound::Call::SUMMARY_KEY
  SAIDA = 'saida'.freeze
  PRONTO = 'pronto'.freeze
  # `messages.content_attributes` é json gravado como texto (`store ... coder: JSON`): desembrulha antes de ler as chaves.
  ATRIBUTOS = "(messages.content_attributes #>> '{}')::jsonb".freeze

  module_function

  # A resposta do cliente: a mensagem recebida ou a linha da ligação que ele fez.
  def resposta?(message)
    !message.private? && (message.incoming? || linha?(message))
  end

  # A linha visível de uma ligação recebida (caixa WAHA).
  def linha?(message)
    return false unless message.activity? && !message.private?

    atributos = message.content_attributes.to_h
    resumo = atributos[SUMMARY_KEY]
    resumo.is_a?(Hash) && resumo['direcao'] != SAIDA && atributos[Waha::RichNative::Inbound::HIDDEN_KEY] != true
  end

  # As linhas de ligação recebida dentro de `mensagens`, na mesma regra de `linha?`.
  def linhas(mensagens)
    mensagens.where(message_type: :activity, private: false)
             .where("jsonb_typeof(#{ATRIBUTOS} -> ?) = 'object'", SUMMARY_KEY)
             .where("COALESCE(#{ATRIBUTOS} -> ? ->> 'direcao', '') <> ?", SUMMARY_KEY, SAIDA)
             .where("COALESCE(#{ATRIBUTOS} ->> ?, '') <> 'true'", Waha::RichNative::Inbound::HIDDEN_KEY)
  end

  # Alguma destas linhas tem a ligação com o resumo que iria ao modelo (`resumo_da_ligacao`): o resumo pronto mas vazio
  # não toma a vez de primeira resposta sem ter ido ao modelo. A régua é a mesma, em Ruby, sobre as poucas ligações
  # prontas da janela.
  def com_resumo?(linhas)
    return false unless defined?(Call)

    Call.where(message_id: linhas.reorder(nil).select(:id)).where("calls.meta -> 'resumo' ->> 'estado' = ?", PRONTO)
        .any? { |call| resumo_da_ligacao(call).present? }
  end

  # O que vai ao modelo no opt-out: o resumo pronto da ligação. nil sem resumo pronto ou com ele vazio.
  def texto_do_resumo(message)
    call = message.try(:call)
    resumo = resumo_da_ligacao(call) if call
    "Ligação do cliente. #{resumo}" if resumo.present?
  end

  # O resumo pronto no formato que os agentes já leem (Autonomia::Agents::LinhaDoTempo), ou nil.
  def resumo_da_ligacao(call)
    return if call.meta.to_h.dig('resumo', 'estado') != PRONTO

    Autonomia::Agents::LinhaDoTempo.resumo(call)
  end
end
