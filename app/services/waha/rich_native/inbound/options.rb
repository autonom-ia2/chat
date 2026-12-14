# `waha_options` (#3327): a lista ou os botões que outra empresa mandou a este WhatsApp, { kind: 'list' | 'buttons',
# button, sections: [{ title, options: [{ id, title, description }] }] }, que o conector lê da mensagem original do motor.
# Só em mensagem RECEBIDA: a lista que nós enviamos é outro caminho (RichMessages, Waha::RichNative::ListReply).
# - `content_attributes.received_options` guarda as opções no mesmo formato, mais `text`, o texto que o conector mandou.
#   A tela mostra esse texto e, embaixo, "Ver opções" ou os botões (conversa-canal/OpcoesRecebidas.vue).
# - O `content` ganha as opções no fim (só título e descrição, nunca o id), porque é ele que a busca, as IAs, o aplicativo
#   do celular, os webhooks e as automações leem. Por isso nenhuma IA lê `received_options`: leria as opções duas vezes.
# Roda uma vez, na criação (a chave sai antes, em Waha::RichNative::Inbound): mensagem gravada não muda.
# Tudo vem de fora: só texto entra, e o que passa do tamanho sai inteiro, nunca pela metade (o título volta ao WhatsApp
# como resposta). Opção sem título sai. Sem nenhuma opção válida, a mensagem fica como o conector a criou.
module Waha::RichNative::Inbound::Options
  KEY = 'received_options'.freeze
  HEADER_KEY = 'waha.received_options'.freeze
  KINDS = %w[list buttons].freeze
  MAX_OPTIONS = 100
  TITLE_LIMIT = 300
  ID_LIMIT = 500
  DESCRIPTION_LIMIT = 1000
  # O tamanho das opções dentro do `content`.
  CONTENT_LIMIT = 8000

  module_function

  def apply(message, data)
    return unless message.incoming? && data.is_a?(Hash)

    received = normalize(data)
    return if received.nil?

    original = message.content.to_s
    content = [original.presence, options_text(message.account, received['sections'])].compact.join("\n\n")
    message.content_attributes = message.content_attributes.to_h.merge(KEY => received.merge('text' => original))
    message.content = content
  end

  # O texto que chegou, sem as opções (a citação, o encaminhar e a edição o usam); o `content` nas outras mensagens e na que foi editada depois.
  def original_text(message)
    attributes = message.content_attributes.to_h
    received = attributes[KEY]
    return message.content unless received.is_a?(Hash) && attributes[Waha::RichNative::Edits::EDITED_AT_KEY].blank?

    received.fetch('text', message.content)
  end

  # Os títulos das opções que chegaram nesta mensagem; vazio nas outras.
  def titles(message)
    received = message&.content_attributes.to_h[KEY]
    return [] unless received.is_a?(Hash)

    received['sections'].flat_map { |section| section['options'].pluck('title') }
  end

  # As opções guardadas, ou nil quando não há o que mostrar.
  def normalize(data)
    return unless KINDS.include?(data['kind'])

    sections = sections_of(data['sections'])
    return if sections.empty?

    { 'kind' => data['kind'], 'button' => text(data['button'], TITLE_LIMIT), 'sections' => sections }.compact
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

  # "Opções:", o título de cada seção e uma linha por opção. Passou de CONTENT_LIMIT: as opções que sobram saem inteiras e
  # a última linha diz quantas são ("… +12"), para ninguém ler a lista como completa.
  def options_text(account, sections)
    entries = sections.flat_map { |section| entries_of(section) }
    size = 0
    kept = entries.take_while { |entry| (size += entry.size + 1) <= CONTENT_LIMIT }
    left = entries.size - kept.size
    [I18n.t(HEADER_KEY, locale: account.locale, default: I18n.t(HEADER_KEY)), *kept, ("… +#{left}" if left.positive?)].compact.join("\n")
  end

  # O título da seção vai junto da primeira opção dela: um não fica sem o outro.
  def entries_of(section)
    lines = section['options'].map { |option| "- #{[option['title'], option['description']].compact.map { |part| one_line(part) }.join(': ')}" }
    lines[0] = "#{one_line(section['title'])}\n#{lines[0]}" if section['title']
    lines
  end

  def one_line(value)
    value.split.join(' ')
  end

  def hashes(list)
    list.is_a?(Array) ? list.grep(Hash) : []
  end

  # Texto sem os espaços das pontas; vazio, de outro tipo ou maior que o limite conta como ausente.
  def text(value, limit)
    return unless value.is_a?(String)

    stripped = value.strip
    stripped if stripped.present? && stripped.size <= limit
  end
end
