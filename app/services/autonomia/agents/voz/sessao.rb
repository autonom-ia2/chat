# A sessão da OpenAI Realtime da ligação (#3530, contrato v1 §3): a chave, o endereço e as mensagens que a configuram.
# A chave é só a da conta (o app `crm_kanban_ai`): sem ela a agente não atende, e a da plataforma nunca é usada, nem
# como reserva (regra do Rodrigo). O modelo vem do ENV AGENTE_VOZ_MODELO, para trocar sem deploy de código; o preço de
# cada modelo fica em Crm::Ai::PricingDaVoz.
module Autonomia::Agents::Voz::Sessao
  MODELO_PADRAO = 'gpt-realtime-2.1'.freeze
  TRANSCRICAO = 'gpt-realtime-whisper'.freeze
  # A Realtime fala PCM s16le a 24 kHz; a ponte converte do e para o motor (16 kHz).
  TAXA = 24_000

  module_function

  def modelo
    ENV.fetch('AGENTE_VOZ_MODELO', '').presence || MODELO_PADRAO
  end

  # { api_key:, api_base: } da conta, ou nil. Nunca a credencial da plataforma.
  def chave(account)
    credencial = Crm::Ai::CredentialResolver.new(account: account).resolve
    credencial if credencial&.dig(:source) == :hook
  end

  # O endereço da Realtime, sempre wss. O `api_base` é da conta: passa pela mesma trava dos outros caminhos de IA
  # (Crm::Ai::ApiBaseGuard: só https, nunca endereço interno, nem depois do DNS). Recusado, levanta
  # Crm::Ai::ApiBaseGuard::BlockedError e a ponte não abre a sessão: a ligação segue tocando para a equipe.
  def endereco(chave)
    "#{base(chave)}/v1/realtime?#{URI.encode_www_form(model: modelo)}"
  end

  # O servidor da OpenAI da conta, em wss e já conferido pela trava. O GPT-Live (Voz::SessaoLive) parte do mesmo.
  def base(chave)
    servidor = URI.parse(Crm::Ai::ApiBaseGuard.validate!(chave[:api_base].presence || 'https://api.openai.com'))
    servidor.scheme = 'wss'
    servidor.to_s
  end

  def cabecalhos(chave)
    [['authorization', "Bearer #{chave[:api_key]}"]]
  end

  def configurar(agent:, instrucoes:, ferramentas:)
    { type: 'session.update',
      session: { type: 'realtime', instructions: instrucoes, output_modalities: ['audio'],
                 audio: { input: entrada, output: { format: formato, voice: Autonomia::Agents::Config.voice_for(agent) } },
                 tools: ferramentas, tool_choice: 'auto' } }
  end

  def entrada
    { format: formato, transcription: { model: TRANSCRICAO, language: 'pt' }, noise_reduction: { type: 'near_field' },
      turn_detection: { type: 'semantic_vad', eagerness: 'auto' } }
  end

  def formato
    { type: 'audio/pcm', rate: TAXA }
  end

  # A agente fala o pedido (a saudação, a pergunta do silêncio, a despedida) com as palavras dadas.
  def falar(texto)
    { type: 'response.create', response: { instructions: "Diga exatamente, com naturalidade: \"#{texto}\"" } }
  end

  # A agente fala seguindo uma orientação do sistema (ex.: o cliente ficou em silêncio).
  # `despedida: true` marca a resposta (metadata, que volta no response.done): só o fim dela encerra a ligação.
  def orientar(orientacao, despedida: false)
    resposta = { instructions: orientacao }
    resposta[:metadata] = { 'despedida' => 'sim' } if despedida
    { type: 'response.create', response: resposta }
  end
end
