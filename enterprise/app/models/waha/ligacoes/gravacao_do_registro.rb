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

  # O que a conversa e a página Ligações mostram da gravação e do resumo de uma ligação WAHA.
  def gravacao_e_resumo
    return {} unless waha?

    dados = meta.to_h
    resumo = Waha::Ligacoes::Resumo.visivel(self)&.except('cadeia')
    # #3530: o administrador já foi avisado de que a agente de IA não pôde atender (a linha diz "Avisamos…").
    admin_avisado = (true if dados[Waha::Ligacoes::AvisoAoAdmin::MARCA].present?)
    { gravacao: dados['gravacao'], resumo: resumo, falas: dados['falas'], admin_avisado: admin_avisado }.compact
  end

  private

  # O áudio da linha da ligação na conversa, com o arquivo já guardado.
  def gravacao_na_linha
    return unless waha? && message

    message.attachments.find { |anexo| anexo.audio? && anexo.file.attached? }
  end
end
