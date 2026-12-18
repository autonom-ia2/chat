# A LEITURA DO ARQUIVO FICA NO ANEXO (#3991), para o `Operate::MessageMedia`: o Word, a planilha, a apresentação e o texto que o
# cliente mandou são lidos uma vez. O texto vai para `ai_text`, a chave do arquivo no leitor de mídia do CRM (que só lê PDF) e no
# histórico dos próximos turnos e da ligação (`LinhaDoTempo::Escritas::LEITURA`). O arquivo que não abriu guarda o motivo, e o
# turno seguinte (os anexos anteriores, o especialista) dá o aviso sem baixar de novo. O PDF segue como era, com o leitor do CRM.
#
# Grava sobre o meta atual, sem tocar a marca de leitura de ninguém (`Crm::Ai::ReservaDaMidia.gravar`), e só o que ainda não
# está lá. Falhar ao gravar não muda o turno.
module Autonomia::Agents::Operate::LeituraDoArquivo
  TEXTO = 'ai_text'.freeze
  SEM_LEITURA = 'autonomia_arquivo_sem_leitura'.freeze
  # O motivo que não muda de um turno para o outro. A falha inesperada não fica: o próximo turno tenta de novo.
  MOTIVOS = %w[grande nao_abriu sem_texto].freeze

  module_function

  # -> { text: } ou { motivo: Symbol } do que já foi lido; nil quando ainda não foi.
  def guardada(attachment)
    meta = attachment.meta.to_h
    return { text: meta[TEXTO].to_s } if meta[TEXTO].present?

    motivo = meta[SEM_LEITURA].to_s
    { motivo: motivo.to_sym } if MOTIVOS.include?(motivo)
  end

  def guardar(attachment, texto: nil, motivo: nil)
    return if texto.blank? && MOTIVOS.exclude?(motivo.to_s)

    Crm::Ai::ReservaDaMidia.gravar(attachment, dono: nil) do |meta|
      next meta if meta[TEXTO].present? || meta[SEM_LEITURA].present?

      next meta.merge(SEM_LEITURA => motivo.to_s) if texto.blank?

      # Com a marca de corte: o turno seguinte sabe, como este, que o arquivo continuava.
      meta.merge(TEXTO => Autonomia::Agents::Config.truncate_text(texto, Autonomia::Agents::Config::MAX_DOCUMENT_CHARS))
    end
  rescue StandardError => e
    Rails.logger.warn("[autonomia][operate] document_cache_failed attachment=#{attachment.id} #{e.class}")
    nil
  end
end
