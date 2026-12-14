# #3770: o motivo que a Meta deu para recusar um modelo (`rejected_reason`: PROMOTIONAL, INVALID_FORMAT…), lido na
# hora. A leitura de status da pesquisa de satisfação (Whatsapp::CsatTemplateService) não pede esse campo; a
# MetaLookup pede, e volta sem ele se a Meta recusar o campo. Sem resposta, sem o modelo ou com NONE: nil, e a tela
# mostra o texto geral da recusa.
class Whatsapp::Templates::MotivoDaRecusa
  SEM_MOTIVO = 'NONE'.freeze

  def self.de(channel:, name:, id:)
    encontrados = Whatsapp::Templates::MetaLookup.new(channel: channel, name: name).templates || []
    motivo = encontrados.find { |template| template['id'].to_s == id.to_s }&.dig('rejected_reason').to_s
    motivo.presence unless motivo == SEM_MOTIVO
  end
end
