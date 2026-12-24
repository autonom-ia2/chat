# Os arquivos que a pessoa anexou na conversa com o Guia (#857), lidos para o turno.
#
# O arquivo sobe antes, por `GuideController#arquivo`, e volta como signed_id. A cada pergunta a tela
# manda os signed_ids da conversa, e aqui eles viram texto pelo `LeitorDeMidia` (documento, áudio ou
# imagem). O texto entra no prompt dentro da cerca de documento (`PromptParts::Documentos`): é dado
# para ler, nunca ordem.
#
# Só resolve blob criado nesta conta: um signed_id válido de outra conta não vira documento aqui.
class Autonomia::Guide::Arquivos
  PROPOSITO = :autonomia_guide_arquivo
  VALIDADE = 1.day
  MAX_BYTES = 25.megabytes
  MAX_POR_TURNO = 5
  # O texto dos arquivos do turno, somado. O que os pequenos não usam fica para os grandes: um contrato sozinho pode ser
  # cinco vezes maior do que antes, e o pior caso continua o mesmo (#4082, 1.7).
  MAX_TEXTO_DO_TURNO = MAX_POR_TURNO * ::Autonomia::Agents::Config::MAX_DOCUMENT_CHARS
  # Marca no metadata do blob: é por ela que a limpeza acha os anexos do Guia.
  MARCA = 'autonomia_guide_arquivo'.freeze

  def self.legivel?(content_type)
    ::Autonomia::Guide::LeitorDeMidia.tipo(content_type).present?
  end

  # Por que este arquivo não entra, dizendo qual é. `nil` quando entra.
  def self.recusa(file, content_type)
    nome = file.original_filename.truncate(30, omission: '…')
    return I18n.t('autonomia.guide.file.invalid_type', nome: nome) unless legivel?(content_type)

    I18n.t('autonomia.guide.file.too_large', nome: nome) if file.size > MAX_BYTES
  end

  def self.assinar(blob)
    blob.signed_id(purpose: PROPOSITO, expires_in: VALIDADE)
  end

  def self.metadata(account)
    { 'autonomia_account_id' => account.id, MARCA => true }
  end

  # Anexos do Guia sem uso depois que o link venceu: ninguém mais consegue lê-los.
  def self.vencidos
    ActiveStorage::Blob.where(created_at: ...VALIDADE.ago).where('metadata LIKE ?', %(%"#{MARCA}":true%))
  end

  def initialize(account:)
    @account = account
  end

  # -> [{ name:, text: }], só dos arquivos que deram texto.
  def ler(signed_ids)
    documentos = Array(signed_ids).first(MAX_POR_TURNO).filter_map { |signed_id| documento(signed_id) }
    limites = limites_de(documentos)
    documentos.zip(limites).map { |doc, limite| doc.merge(text: self.class.cabendo(doc[:text], limite)) }
  end

  # O texto inteiro ou o que cabe, dizendo até onde veio: cortado calado, o Guia respondia como se tivesse lido tudo.
  def self.cabendo(texto, limite)
    return texto if texto.length <= limite

    "#{texto.first(limite)}\n\n[ATÉ AQUI: vieram os primeiros #{limite} de #{texto.length} caracteres deste arquivo. Diga à " \
      'pessoa até onde você leu e, se a resposta puder estar no resto, peça essa parte num arquivo separado.]'
  end

  # O blob deste signed_id, se for desta conta.
  def blob(signed_id)
    blob = ActiveStorage::Blob.find_signed(signed_id.to_s, purpose: PROPOSITO)
    blob if blob.present? && blob.metadata['autonomia_account_id'] == @account.id
  end

  private

  # Quanto cada arquivo pode usar, na ordem deles. Do menor para o maior: cada um leva no máximo a parte igual do que resta.
  def limites_de(documentos)
    resta = MAX_TEXTO_DO_TURNO
    faltam = documentos.size
    documentos.each_index.sort_by { |indice| documentos[indice][:text].length }.each_with_object([]) do |indice, limites|
      limites[indice] = resta / faltam
      resta -= [documentos[indice][:text].length, limites[indice]].min
      faltam -= 1
    end
  end

  def documento(signed_id)
    arquivo = blob(signed_id)
    return if arquivo.nil?

    texto = ::Autonomia::Guide::LeitorDeMidia.new(account: @account).ler(arquivo)
    { name: arquivo.filename.to_s, text: texto } if texto.present?
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][arquivo] account=#{@account.id} #{e.class}: #{e.message}")
    nil
  end
end
