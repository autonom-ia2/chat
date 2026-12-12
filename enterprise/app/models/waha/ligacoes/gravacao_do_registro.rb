# A gravação e o resumo de uma ligação no registro `Call` (#3508), fora do model para ele não crescer.
#
# A gravação da ligação WAHA é um anexo de áudio da linha da ligação na conversa: toca no player, entra nas Mídias e se
# baixa como os outros áudios. Sem a linha, fica no próprio registro, como a das outras ligações.
module Waha::Ligacoes::GravacaoDoRegistro
  def recording_url
    arquivo = recording_file
    Rails.application.routes.url_helpers.rails_blob_url(arquivo) if arquivo
  end

  def recording_file
    anexo = gravacao_na_linha
    return anexo.file if anexo

    recording if recording.attached?
  end

  # O que a conversa e a página Ligações mostram da gravação e do resumo de uma ligação WAHA, e da ligação da API oficial
  # que a agente de IA atendeu pela porta (#3759): o mesmo resumo e as mesmas falas, sem gravação (a porta não grava).
  def gravacao_e_resumo
    return {} unless waha? || whatsapp?

    dados = meta.to_h
    resumo = Waha::Ligacoes::Resumo.visivel(self)&.except('cadeia')
    # #3530: o administrador já foi avisado de que a agente de IA não pôde atender (a linha diz "Avisamos…").
    admin_avisado = (true if dados[Waha::Ligacoes::AvisoAoAdmin::MARCA].present?)
    # #3606 (P6): `falas_ao_vivo` é o que a agente de IA e o cliente disseram, para quem abre a conversa no meio ou
    # depois da ligação ("Tudo o que foi dito"), com ou sem gravação.
    { gravacao: dados['gravacao'], resumo: resumo, falas: dados['falas'],
      falas_ao_vivo: dados[Waha::Ligacoes::Ia::Ligacao::FALAS].presence, admin_avisado: admin_avisado,
      agente_ia_nome: agente_ia_da_porta(dados) }.compact
  end

  private

  # Quem atendeu a ligação da API oficial pela porta (#3759). Na WAHA, o nome já vai na linha da ligação; na API oficial, a
  # linha é a mensagem da ligação, e o cartão o lê daqui.
  def agente_ia_da_porta(dados)
    return unless whatsapp? && dados[Waha::Ligacoes::Ia::Atendimento::MARCA].present?

    Waha::Ligacoes::Ia::Atendimento.nome_na_linha(self)
  end

  # O áudio da linha da ligação na conversa, com o arquivo já guardado.
  def gravacao_na_linha
    return unless waha? && message

    message.attachments.find { |anexo| anexo.audio? && anexo.file.attached? }
  end
end
