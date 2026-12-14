# Marcar uma pessoa do grupo com @ (#3329), na caixa WAHA comum.
#
# A mensagem guarda o nome, e os códigos vão ao lado, para o painel nunca mostrar o código do WhatsApp:
#   content: "@Ana Souza pode ver?"
#   content_attributes.whatsapp_mentions: [{ "id" => "100000000000002@lid", "text" => "@Ana Souza" }]
# O conector marca a pessoa quando acha `@<dígitos>@lid` ou `@<dígitos>` (telefone) no começo do texto ou depois de um
# espaço. Por isso a troca do nome pelo código só acontece no `waha_text` (Waha::RichNative::OutgoingHints), e só onde o
# conector vai reconhecer: fora disso o código apareceria cru no grupo, e é melhor sair o nome como texto comum.
module Waha::MarcacaoNoGrupo
  CHAVE = 'whatsapp_mentions'.freeze
  ARROBA = '@'.freeze
  LID = 'lid'.freeze
  # Quantos dígitos o conector aceita em cada tipo de código.
  DIGITOS = { LID => 6..15, 'c.us' => 7..15 }.freeze
  # O que, colado no fim do nome, quebra a marcação no WhatsApp.
  FORMATACAO = %w[_ * ~ `].freeze
  ESCAPE = '\\'.freeze

  module_function

  # Conversa de grupo em caixa WAHA comum, com a flag da conta. Sem a flag o `waha_text` não sai, e não há marcação.
  # A caixa híbrida envia por outro caminho e fica fora.
  def vale?(conversation)
    channel = conversation.inbox.channel
    conversation.inbox.channel_type == 'Channel::Api' && channel.waha_provider? &&
      Waha::RichNative.group_conversation?(conversation) && Waha::RichNative.enabled?(conversation.account)
  end

  def na_mensagem(message)
    Array.wrap(message.content_attributes.to_h[CHAVE])
  end

  # O texto com o código no lugar de cada nome marcado.
  def com_codigos(texto, message)
    trocas = trocas_de(message)
    return texto if trocas.empty? || !vale?(message.conversation)

    trocar(texto, trocas)
  end

  # { "@Ana Souza" => "@100000000000002@lid" }, o nome mais longo primeiro: "@Ana Souza" antes de "@Ana".
  def trocas_de(message)
    trocas = na_mensagem(message).grep(Hash).to_h { |marcacao| [marcacao['text'].to_s, codigo_de(marcacao['id'])] }
    trocas.select { |nome, codigo| codigo && nome.start_with?(ARROBA) && nome.length > 1 }.sort_by { |nome, _| -nome.length }
  end

  def codigo_de(id)
    digitos, _, servidor = id.to_s.partition(ARROBA)
    return unless DIGITOS[servidor]&.cover?(digitos.length) && Waha::RichNative.digits?(digitos)

    servidor == LID ? "@#{digitos}@#{LID}" : "@#{digitos}"
  end

  def trocar(texto, trocas)
    saida = +''
    resto = texto
    while (posicao = resto.index(ARROBA))
      saida << resto[0...posicao]
      resto = resto[posicao..]
      nome, codigo = trocas.find { |candidato, _| marcado?(saida, resto, candidato) }
      saida << (codigo || ARROBA)
      resto = resto[(nome || ARROBA).length..]
    end
    saida << resto
  end

  def marcado?(antes, resto, nome)
    return false unless antes.empty? || antes[-1].blank?

    resto.start_with?(nome) && nome_acaba?(resto[nome.length..].delete_prefix(ESCAPE)[0])
  end

  def nome_acaba?(seguinte)
    seguinte.nil? || !(FORMATACAO.include?(seguinte) || letra_ou_numero?(seguinte))
  end

  def letra_ou_numero?(caractere)
    caractere.upcase != caractere.downcase || Waha::RichNative.digits?(caractere)
  end
end
