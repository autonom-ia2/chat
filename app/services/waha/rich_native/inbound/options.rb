# `waha_options` (#3327): a lista ou os botões que outra empresa mandou a este WhatsApp, { kind: 'list' | 'buttons',
# button, sections: [{ title, options: [{ id, title, description }] }] }, que o conector lê da mensagem original do motor.
# Ficam em `content_attributes.received_options`, no mesmo formato, e a tela mostra "Ver opções" ou os botões
# (conversa-canal/OpcoesRecebidas.vue). Só em mensagem RECEBIDA: a lista que nós enviamos é outro caminho (RichMessages,
# Waha::RichNative::ListReply).
# Tudo vem de fora: só texto entra, cada um com o seu tamanho máximo, e opção sem título sai. Sem nenhuma opção válida,
# nada é gravado e a mensagem fica como o conector a criou.
module Waha::RichNative::Inbound::Options
  KEY = 'received_options'.freeze
  KINDS = %w[list buttons].freeze
  MAX_OPTIONS = 100
  BUTTON_LIMIT = 100
  TITLE_LIMIT = 300
  ID_LIMIT = 500
  DESCRIPTION_LIMIT = 1000

  module_function

  def apply(message, data)
    return unless message.incoming? && data.is_a?(Hash)

    received = normalize(data)
    message.content_attributes = message.content_attributes.to_h.merge(KEY => received) if received
  end

  # O que é gravado, ou nil quando não há o que mostrar.
  def normalize(data)
    return unless KINDS.include?(data['kind'])

    sections = sections_of(data['sections'])
    return if sections.empty?

    { 'kind' => data['kind'], 'button' => text(data['button'], BUTTON_LIMIT), 'sections' => sections }.compact
  end

  # No máximo MAX_OPTIONS na mensagem inteira. Seção que fica sem opção sai.
  def sections_of(list)
    remaining = MAX_OPTIONS
    hashes(list).filter_map do |section|
      options = hashes(section['options']).filter_map { |option| option_of(option) }.first(remaining)
      next if options.empty?

      remaining -= options.size
      { 'title' => text(section['title'], TITLE_LIMIT), 'options' => options }.compact
    end
  end

  def option_of(option)
    title = text(option['title'], TITLE_LIMIT)
    return if title.nil?

    { 'id' => text(option['id'], ID_LIMIT), 'title' => title, 'description' => text(option['description'], DESCRIPTION_LIMIT) }.compact
  end

  def hashes(list)
    list.is_a?(Array) ? list.grep(Hash) : []
  end

  def text(value, limit)
    value.strip.first(limit).presence if value.is_a?(String)
  end
end
