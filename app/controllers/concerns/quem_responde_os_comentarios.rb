# Cuidar dos comentários (#3306): onde a IA responde (`modes`) e quem responde (`agent_id`), lidos iguais no post
# (SeusPostsCuidadoController) e no anúncio (Crm::MetaAdsCuidadoController). Quem inclui tem
# `cuidado_params`, `painel`, `texto` e `escrita`.
module QuemRespondeOsComentarios
  private

  # Só os campos que vieram: pausar e retomar não mexem neles. O que pode ser gravado, o cuidado valida.
  def quem_responde
    modos = cuidado_params[:modes]
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_modes' if params.key?(:modes) && !modos_validos?(modos)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_agent' if params.key?(:agent_id) && !cuidado_params.key?(:agent_id)

    cuidado_params.slice(:modes, :agent_id).to_h.symbolize_keys
  end

  def modos_validos?(modos)
    modos.is_a?(Array) && modos.any? && (modos - Crm::MetaAdsCommentCare::MODES).empty?
  end

  # A lista de agentes da conta é de quem escolhe: quem só vê o cuidado recebe só quem responde.
  def para_quem_ve(payload, pode_mudar:)
    pode_mudar ? payload : payload.merge(agents: [])
  end

  # A mensagem que o dono está escrevendo, para a prévia mostrar o privado com ela. Sem o campo, vale a gravada.
  def escrita_da_previa
    return escrita unless params.key?(:message)

    mensagem = texto(:message)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_message' if mensagem.strip.bytesize > Crm::MetaAdsCommentCare::MESSAGE_LIMIT

    escrita.merge(message: mensagem)
  end

  # A prévia precisa do "para quem" só quando alguém vai receber o privado.
  def para_quem_da_previa?(para_quem)
    tamanho = para_quem.strip.length
    return false if tamanho > Crm::MetaAdsCommentCare::NOTE_LIMIT

    tamanho.positive? || painel.modos(quem_responde).exclude?(Crm::MetaAdsCommentCare::NO_PRIVADO)
  end
end
