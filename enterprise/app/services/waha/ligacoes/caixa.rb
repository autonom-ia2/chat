# A caixa que atende ligações do WhatsApp pelo motor WAHA (#3502), e a chave de ligações dela. São duas formas:
# - a caixa WAHA comum (Channel::Api com provider waha): a sessão e o motor estão no canal (`additional_attributes` e
#   `webhook_url`), e as configurações de ligação ficam em `additional_attributes`;
# - a caixa oficial com o WhatsApp Híbrido (#3748): em coexistência a API oficial não tem Calling, e a ligação entra e
#   sai pela sessão WAHA auxiliar do número (WhatsappHybrid::Connection, `hybrid-<número>`), que vive no motor padrão
#   (WAHA_API_URL, o mesmo do envio do Híbrido). As configurações de ligação ficam no `provider_config` do canal, como
#   as outras configurações de ligação da caixa oficial (CallRecordingSettings, CallRoutingSettings).
module Waha::Ligacoes::Caixa
  # A mesma chave nas duas formas; a sessão do Híbrido a lê ao nascer de novo (WhatsappHybrid::Connection#atende_ligacoes?).
  CHAVE = WhatsappHybrid::Connection::CHAVE_DAS_LIGACOES
  # #3748 PR 5: ligar para o cliente pela caixa oficial com o Híbrido. Desligada, a caixa híbrida só recebe ligações;
  # liga conta a conta depois da prova da saída (PR 4).
  FLAG_DA_SAIDA = 'ligar_pelo_hibrido'.freeze

  module_function

  def da_sessao(sessao)
    return if sessao.blank?

    waha = Channel::Api.where("additional_attributes ->> 'provider' = 'waha'")
                       .find_by("additional_attributes ->> 'session' = ?", sessao.to_s)&.inbox
    waha || WhatsappHybrid::Connection.find_by(session_name: sessao.to_s)&.inbox
  end

  # A caixa pode atender ligações pelo motor (tem onde ligar a chave).
  def de_ligacao?(inbox)
    waha?(inbox) || hibrida?(inbox)
  end

  # A chave, já carregada com o canal, vem antes: a lista de agentes pergunta por todas as caixas da conta, e só as com a
  # chave ligada pagam a conferência do Híbrido.
  def ligada?(inbox)
    atributos(inbox)[CHAVE] == true && de_ligacao?(inbox)
  end

  # A caixa liga para o cliente pelo painel: a WAHA comum sempre; a híbrida só com a flag da saída na conta e o Híbrido
  # não pausado. Pausado, a sessão está parada no motor: como a chave, que não liga com ele pausado, o botão some (o
  # cartão diria "leia o QR Code", e o que resolve é Retomar).
  def liga_para_o_cliente?(inbox)
    return true if waha?(inbox)

    hibrida?(inbox) && inbox.account.feature_enabled?(FLAG_DA_SAIDA) && !conexao(inbox)&.paused?
  end

  def waha?(inbox)
    inbox.channel.try(:waha_provider?) == true
  end

  # Do cache de 60 s do Híbrido (WhatsappHybrid::Config.hybrid_inbox?): a lista de agentes pergunta caixa a caixa.
  def hibrida?(inbox)
    inbox.channel.is_a?(Channel::Whatsapp) && WhatsappHybrid::Config.hybrid_inbox?(inbox.id)
  end

  # O número do cliente na caixa oficial com o Híbrido: o `wa_id` da Meta (só dígitos), que o vínculo da conversa guarda.
  # nil fora dela.
  def numero_na_oficial(conversation)
    numero = conversation.contact_inbox&.source_id.to_s
    numero if hibrida?(conversation.inbox) && numero.present? && numero.delete('0-9').empty?
  end

  def conexao(inbox)
    return unless inbox.channel.is_a?(Channel::Whatsapp)

    WhatsappHybrid::Connection.find_by(inbox_id: inbox.id)
  end

  # A sessão do motor que atende as ligações da caixa ('' quando não há).
  def sessao(inbox)
    return inbox.channel.additional_attributes.to_h['session'].to_s if waha?(inbox)

    conexao(inbox)&.session_name.to_s
  end

  # O motor que serve a sessão da caixa (Waha::EngineCapabilities.engine_for), ou nil quando ele não está na lista.
  def motor(inbox)
    url = waha?(inbox) ? inbox.channel.webhook_url : "#{Waha::Config.api_url}/"
    Waha::EngineCapabilities.engine_for(url)
  end

  # As configurações de ligação gravadas na caixa (a chave e o limite por dia).
  def atributos(inbox)
    canal = inbox.channel
    (waha?(inbox) ? canal.additional_attributes : canal.try(:provider_config)).to_h
  end

  # Grava as configurações de ligação: o bloco recebe as atuais e devolve as novas. Na caixa oficial, com a trava das
  # configurações de ligação e sem a conferência das credenciais na Meta (como as outras configurações de ligação dela).
  # Na WAHA, sob o lock do canal (#3759): o bloco recebe o que está gravado agora, não o que a tela leu antes.
  def gravar!(inbox)
    canal = inbox.channel
    return canal.with_lock { canal.update!(additional_attributes: yield(canal.additional_attributes.to_h)) } if waha?(inbox)

    canal.with_call_settings_lock do
      canal.provider_config = yield(canal.provider_config.to_h)
      canal.save!(validate: false)
    end
    # A lista de caixas do painel traz o provider_config: sem renovar, a tela segue com o de antes.
    inbox.update_account_cache
  end
end
