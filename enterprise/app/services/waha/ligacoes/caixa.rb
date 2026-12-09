# A caixa WAHA comum de uma sessão do motor (#3502), e a chave de ligações dela.
module Waha::Ligacoes::Caixa
  # Gravada em `additional_attributes` do canal: a caixa atende ligações pelo painel.
  CHAVE = 'c2y_calls'.freeze

  module_function

  def da_sessao(sessao)
    return if sessao.blank?

    Channel::Api.where("additional_attributes ->> 'provider' = 'waha'")
                .find_by("additional_attributes ->> 'session' = ?", sessao.to_s)&.inbox
  end

  def ligada?(inbox)
    inbox.channel.try(:waha_provider?) && inbox.channel.additional_attributes.to_h[CHAVE] == true
  end
end
