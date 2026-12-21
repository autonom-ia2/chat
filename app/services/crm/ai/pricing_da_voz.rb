# Preço da voz do agente de IA (#3530): a Realtime cobra texto e áudio com tarifas diferentes, e a transcrição
# ao vivo cobra por minuto. USD por 1M de tokens (por minuto na transcrição), tabela "Realtime & Audio" e
# "Transcription" de developers.openai.com/api/docs/pricing, conferida em 09/12/2026. Modelo ausente daqui
# custa 0, como na Pricing: acrescente a linha ao trocar de modelo (ENV AGENTE_VOZ_MODELO).
module Crm::Ai::PricingDaVoz
  REALTIME = {
    'gpt-realtime-2.1' => { texto: { input: 4.0, cached: 0.4, output: 24.0 }, audio: { input: 32.0, cached: 0.4, output: 64.0 } },
    'gpt-realtime-2.1-mini' => { texto: { input: 0.6, cached: 0.06, output: 2.4 }, audio: { input: 10.0, cached: 0.3, output: 20.0 } }
  }.freeze
  # O GPT-Live (#3659) cobra por minuto de sessão aberta, inclusive enquanto só escuta (tabela "Live", conferida em
  # 10/12/2026; o 1.2 no mesmo preço, conferida em 21/12/2026, #4023). O 1.1 fica para as ligações que atravessam o
  # deploy da troca. O backend das ferramentas dele (gpt-6-sol) é cobrado por token, pela Pricing.
  POR_MINUTO = { 'gpt-realtime-whisper' => 0.017, 'gpt-live-1.1' => 0.05, 'gpt-live-1.2' => 0.05 }.freeze

  def self.cobra?(model)
    REALTIME.key?(model.to_s) || POR_MINUTO.key?(model.to_s)
  end

  # `usage` é o de um `response.done` da Realtime (input_token_details / output_token_details, com o cache
  # separado por tipo) ou o da transcrição e o do GPT-Live (`{type: 'duration', seconds:}`).
  def self.cost(model:, usage:)
    u = hash(usage)
    return (u['seconds'].to_f / 60.0) * POR_MINUTO[model.to_s] if POR_MINUTO.key?(model.to_s)

    tarifa = REALTIME[model.to_s]
    tarifa ? por_token(tarifa, u) : 0.0
  end

  # O custo de uma resposta da Realtime: texto e áudio, cada um com a sua tarifa.
  def self.por_token(tarifa, uso)
    entrada = hash(uso['input_token_details'])
    cache = cache_por_tipo(entrada)
    saida = hash(uso['output_token_details'])
    (parte(tarifa[:texto], entrada['text_tokens'], cache['text_tokens'], saida['text_tokens']) +
      parte(tarifa[:audio], entrada['audio_tokens'], cache['audio_tokens'], saida['audio_tokens'])) / 1_000_000.0
  end

  # Sem o detalhamento do cache por tipo, o total em cache vai primeiro para o texto (o que a Realtime mais guarda),
  # até os tokens de texto da entrada; o que sobra é áudio. Assim nenhum tipo fica com mais cache do que entrada.
  def self.cache_por_tipo(entrada)
    detalhe = hash(entrada['cached_tokens_details'])
    return detalhe if detalhe.present?

    texto = [entrada['cached_tokens'].to_i, entrada['text_tokens'].to_i].min
    { 'text_tokens' => texto, 'audio_tokens' => entrada['cached_tokens'].to_i - texto }
  end

  def self.parte(tarifa, entrada, cache, saida)
    cheia = [entrada.to_i - cache.to_i, 0].max
    (cheia * tarifa[:input]) + (cache.to_i * tarifa[:cached]) + (saida.to_i * tarifa[:output])
  end

  def self.hash(valor)
    (valor || {}).to_h.transform_keys(&:to_s)
  end
end
