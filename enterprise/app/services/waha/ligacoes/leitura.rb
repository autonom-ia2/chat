# A ligação do WhatsApp (WAHA) para quem lê a conversa fora do painel (#3637, item 4): a transcrição por e-mail e o
# LeadSquared, que leem a mesma lista de mensagens. A ligação é a linha `activity` da conversa (`waha_call_summary`,
# Waha::RichNative::Inbound::Call), que esses leitores descartavam junto com as outras atividades do sistema.
#
# O conteúdo é o mesmo que os agentes leem na LinhaDoTempo (#3627): quem atendeu (o texto da própria linha), quanto
# durou, o que o cliente quis e o que ficou combinado; sem resumo, as últimas falas. Nunca a transcrição inteira nem a
# gravação. Linha sem a ligação guardada (perdida no celular, motor desligado) entra só com o texto da linha.
#
# A ligação da API oficial (e do Twilio) tem outra linha (#3759): o cartão `voice_call` (Voice::CallMessageBuilder), que o
# Chatwoot grava como mensagem do cliente ("WhatsApp Call") e que `Message.chat` traz como fala. Aqui ele sai da lista
# como fala e volta como linha, só com a ligação encerrada (o critério de Crm::Ai::Ligacoes).
#
# `content_attributes` é JSON gravado como texto (o `store ... coder: JSON` do Message): a linha é reconhecida em Ruby,
# não com `->>` no banco. Conversa sem ligação: a lista de mensagens volta exatamente como veio.
module Waha::Ligacoes::Leitura
  SUMMARY_KEY = Waha::RichNative::Inbound::Call::SUMMARY_KEY
  MAX_FALAS = Autonomia::Agents::LinhaDoTempo::MAX_FALAS
  MAX_CARACTERES_DAS_FALAS = Autonomia::Agents::LinhaDoTempo::MAX_CARACTERES_DAS_FALAS
  FALAS = Waha::Ligacoes::Resumo::FALAS
  FALAS_AO_VIVO = Waha::Ligacoes::Ia::Ligacao::FALAS
  RETICENCIAS = '…'.freeze

  module_function

  # As mensagens que o leitor já recebia, com as linhas de ligação da conversa no meio, na ordem do tempo.
  def mensagens_com_ligacoes(conversation, mensagens)
    mensagens = mensagens.reject(&:voice_call?) if mensagens.any?(&:voice_call?)
    linhas = linhas(conversation)
    return mensagens if linhas.empty?

    (mensagens + linhas).sort_by { |mensagem| [mensagem.created_at, mensagem.id] }
  end

  # As linhas de ligação visíveis na conversa. Sem o model da ligação (DISABLE_ENTERPRISE), nenhuma.
  def linhas(conversation)
    return [] unless Message.reflect_on_association(:call)

    conversation.messages.where(message_type: :activity, private: false).or(conversation.messages.voice_calls.where(private: false))
                .includes(:call).select { |mensagem| linha?(mensagem) }
  end

  def linha?(mensagem)
    return Crm::Ai::Ligacoes.linha?(mensagem) if mensagem.voice_call?
    return false unless mensagem.activity?

    atributos = mensagem.content_attributes.to_h
    atributos[SUMMARY_KEY].is_a?(Hash) && atributos[Waha::RichNative::Inbound::HIDDEN_KEY] != true
  end

  # O que se sabe da ligação: o texto da linha, a duração, o resumo e, sem resumo, as últimas falas.
  def dados(mensagem)
    call = mensagem.try(:call)
    resumo = resumo_pronto(call)
    {
      titulo: (mensagem.content.to_s.squish unless mensagem.voice_call?),
      duracao_segundos: duracao(mensagem, call),
      quis: resumo['quis'],
      motivo: resumo['motivo'],
      combinado: resumo['combinado'],
      ultimas_falas: resumo.empty? ? ultimas_falas(call) : []
    }
  end

  # A ligação em linhas de texto, no idioma da conta: a primeira diz o que houve e quanto durou.
  def linhas_de_texto(mensagem)
    conta = mensagem.account
    dados = dados(mensagem)
    cabeca = [dados[:titulo].presence || traduzir(conta, 'ligacao'), tempo(conta, dados[:duracao_segundos])].compact.join(' · ')
    [
      cabeca,
      (traduzir(conta, dados[:motivo] ? 'motivo' : 'quis', texto: dados[:quis]) if dados[:quis]),
      (traduzir(conta, 'combinado', texto: dados[:combinado]) if dados[:combinado]),
      *falas_em_texto(conta, dados[:ultimas_falas])
    ].compact
  end

  # O que se falou na ligação, numa linha só, para mostrar o trecho achado pela busca. Sem rótulo de quem falou: a
  # busca não procura por "Cliente" nem por "Atendente".
  def texto_falado(call)
    falas = falas_guardadas(call)
    return call&.transcript.to_s.squish.presence if falas.empty?

    falas.filter_map { |fala| fala['texto'].to_s.squish.presence }.join(' · ').presence
  end

  def resumo_pronto(call)
    resumo = call&.meta.to_h['resumo'].to_h
    return {} unless resumo['estado'] == 'pronto'

    limpo = { 'quis' => resumo['quis'].to_s.squish.presence, 'combinado' => resumo['combinado'].to_s.squish.presence }.compact
    limpo.empty? ? {} : limpo.merge('motivo' => (true if resumo['motivo'])).compact
  end

  def duracao(mensagem, call)
    segundos = mensagem&.content_attributes.to_h.dig(SUMMARY_KEY, 'duracao').presence || call&.duration_seconds
    segundos.to_i if segundos.to_i.positive?
  end

  # As falas guardadas depois da ligação ou, da agente de IA, as ao vivo.
  def falas_guardadas(call)
    meta = call&.meta.to_h
    Array(meta[FALAS]).presence || Array(meta[FALAS_AO_VIVO])
  end

  # As últimas falas, cortadas pelo começo (o fim da ligação é o que ficou combinado), como na LinhaDoTempo.
  def ultimas_falas(call)
    falas = falas_guardadas(call).last(MAX_FALAS).filter_map do |fala|
      texto = fala['texto'].to_s.squish
      { lado: fala['lado'] == 'cliente' ? 'cliente' : 'atendente', texto: texto } if texto.present?
    end
    cortar_pelo_comeco(falas)
  end

  def cortar_pelo_comeco(falas)
    sobra = MAX_CARACTERES_DAS_FALAS
    falas.reverse.each_with_object([]) do |fala, cabem|
      break cabem if sobra <= 0

      texto = fala[:texto].length > sobra ? "#{RETICENCIAS}#{fala[:texto].last(sobra)}" : fala[:texto]
      sobra -= fala[:texto].length
      cabem.unshift(fala.merge(texto: texto))
    end
  end

  def falas_em_texto(conta, falas)
    return [] if falas.empty?

    [traduzir(conta, 'ultimas_falas'), *falas.map { |fala| "#{traduzir(conta, fala[:lado])}: #{fala[:texto]}" }]
  end

  def tempo(conta, segundos)
    return if segundos.nil?
    return traduzir(conta, 'menos_de_um_minuto') if segundos < 60

    traduzir(conta, 'minutos', minutos: segundos / 60)
  end

  # No idioma da conta, como o texto da própria linha (Inbound::Call.text_for).
  def traduzir(conta, chave, **valores)
    chave = "waha.call.leitura.#{chave}"
    I18n.t(chave, locale: conta.locale, default: I18n.t(chave, **valores), **valores)
  end
end
