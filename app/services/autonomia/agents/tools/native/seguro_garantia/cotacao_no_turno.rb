# AS GARANTIAS DESTA CONVERSA NO CONTEXTO DE CADA TURNO (#3967), no texto e na voz, como no Seguro Viagem
# (`SeguroViagem::CotacaoNoTurno`): entre um turno e outro o modelo só recebe o texto das mensagens, nunca o retorno das
# ferramentas. Vai a cotação mais nova de cada garantia (até `LIMITE`), se a minuta chegou ao cliente e em que pé está a emissão.
# Nunca CPF, endereço, limite da empresa nem comissão.
module Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoNoTurno
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Emissao = Autonomia::Agents::EmissaoDeGarantia
  LIMITE = 3
  TEXTO = 'Garantias já cotadas nesta conversa, da mais nova para a mais antiga (dado do sistema, não fala do cliente). Não pergunte ' \
          'de novo o que está aqui. Mudou um dado: cote de novo com ele. Com vencida true, não diga o preço como atual: ofereça ' \
          'cotar de novo. Se uma ferramenta deste turno trouxer outro valor, vale o da ferramenta: %<resumo>s'.freeze
  ABERTURA = 'Eu te mandei pelo WhatsApp a minuta do seguro garantia da %<empresa>s. Quer fechar essa, ou é outra garantia?'.freeze
  ABERTURA_SEM_MINUTA = 'A gente já tinha cotado o seguro garantia da %<empresa>s. Quer continuar com ele, ou é outra garantia?'.freeze
  ABERTURA_VENCIDA = 'A gente cotou o seguro garantia da %<empresa>s, mas o preço já venceu. Quer que eu veja o preço de hoje, ou é ' \
                     'outra garantia?'.freeze
  ABERTURA_EMITIDA = 'O seguro garantia da %<empresa>s já foi emitido. É sobre ele ou uma garantia nova?'.freeze
  ABERTURA_EM_CONFERENCIA = 'O seguro garantia da %<empresa>s está em confirmação na seguradora. É sobre ele ou uma garantia nova?'.freeze
  FALHAS = [KeyError, NoMethodError, TypeError, ArgumentError].freeze

  module_function

  # -> o texto do contexto, ou nil sem cotação deste agente na conversa.
  def texto(conversation:, agent:)
    cotacoes = vigentes(conversation, agent)
    format(TEXTO, resumo: JSON.generate(cotacoes.flat_map { |cotacao| resumos(cotacao, conversation) })) if cotacoes.any?
  rescue *FALHAS => e
    incompleta(e, conversation)
  end

  # -> a frase com que a ligação retoma a garantia, ou nil. A cotação em análise não é retomada: a equipe está com ela.
  def abertura(conversation:, agent:)
    cotacao = vigentes(conversation, agent).first
    return if cotacao.nil? || (cotacao.cotacao['pendente'] && emissao_da(cotacao).nil?)

    format(frase(cotacao), empresa: cotacao.cotacao.fetch('empresa'))
  rescue *FALHAS => e
    incompleta(e, conversation)
  end

  def vigentes(conversation, agent)
    conversation ? Cotacao.vigentes_da_conversa(conversation.id, agent.id).first(LIMITE) : []
  end

  def frase(cotacao)
    emissao = emissao_da(cotacao)
    return emissao.estado == Emissao::EMITIDA ? ABERTURA_EMITIDA : ABERTURA_EM_CONFERENCIA if emissao
    return ABERTURA_VENCIDA if cotacao.vencida?

    SeguroGarantia::EntregaDaMinuta.saiu?(cotacao) ? ABERTURA : ABERTURA_SEM_MINUTA
  end

  # Outra garantia com a mesma chave já foi à emissão (#4061, a outra ação do mesmo processo): vão as duas, para o agente não dizer que a de
  # agora já saiu.
  def resumos(cotacao, conversation)
    registro = registro_da(cotacao)
    outra = registro if registro && emissao_da(cotacao).nil?
    [resumo(cotacao, conversation), (resumo(outra.cotacao, conversation) if outra&.cotacao)].compact
  end

  def resumo(cotacao, conversation)
    emissao = emissao_da(cotacao)
    # O que vale é o que foi à emissão, e não uma cotação da mesma garantia feita depois.
    cotacao = emissao.cotacao if emissao&.cotacao
    return em_analise(cotacao) if cotacao.cotacao['pendente']

    fuso = Crm::Timezone::Resolver.new(account: conversation.account).zone_or_default
    SeguroGarantia::ResumoDaGarantia.da_cotacao(cotacao, fuso)
                                    .merge(vencida: cotacao.vencida?, minuta_enviada: SeguroGarantia::EntregaDaMinuta.saiu?(cotacao),
                                           emissao: situacao(emissao), **com_a_equipe(cotacao, emissao)).compact
  end

  def com_a_equipe(cotacao, emissao)
    emissao.nil? && SeguroGarantia::UmaPorProcesso.com_a_equipe?(cotacao) ? { emissao_com_a_equipe: true } : {}
  end

  # Sem o preço: ele não é firme, e o agente não pode dizê-lo.
  def em_analise(cotacao)
    { empresa: cotacao.cotacao['empresa'], numero_do_documento: cotacao.cotacao.dig('garantia', 'numero_do_documento'),
      situacao: 'em análise na seguradora, com a equipe' }
  end

  def situacao(emissao)
    return if emissao.nil?

    return { situacao: 'em_conferencia' } unless emissao.estado == Emissao::EMITIDA

    saidas = emissao.saidas
    chegaram = saidas.select { |_documento, estado| estado == :saiu }.keys
    { situacao: 'emitida', certificado: emissao.certificado, apolice_na_conversa: chegaram.include?(Emissao::APOLICE),
      boletos_na_conversa: chegaram - [Emissao::APOLICE], equipe_vai_mandar: (true if saidas.value?(:com_a_equipe)) }.compact
  end

  # A emissão que é mesmo a desta cotação.
  def emissao_da(cotacao)
    registro = registro_da(cotacao)
    registro if registro && SeguroGarantia::UmaPorProcesso.mesma?(cotacao, registro.cotacao)
  end

  # Só a desta conversa: a mesma garantia emitida noutra não é contada a quem fala nesta. Em `preparando`, nada foi emitido.
  def registro_da(cotacao)
    Emissao.where(account_id: cotacao.account_id, chave_da_garantia: cotacao.chave_da_garantia, conversation_id: cotacao.conversation_id)
           .where.not(estado: Emissao::PREPARANDO).first
  end

  def incompleta(erro, conversation)
    Rails.logger.warn("[autonomia][seguro_garantia] cotacao_no_turno_incompleta conv=#{conversation&.id} erro=#{erro.class}")
    nil
  end
end
