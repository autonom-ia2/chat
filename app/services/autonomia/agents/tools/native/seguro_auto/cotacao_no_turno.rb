# A COTAÇÃO EM ANDAMENTO NO CONTEXTO DE CADA TURNO do Seguro Auto Justos (#3281). Entre um turno e outro o modelo recebe
# só o texto das mensagens, nunca o retorno das ferramentas: depois da cotação, "quanto é a franquia do Completo?" virava
# "não tenho o valor" e passagem para a equipe, com o valor guardado na `CotacaoDeAuto`. Aqui a última cotação DESTE
# agente na conversa volta ao modelo em todo turno, como dado do sistema (lido por `Contratados.contexto_da_cotacao`).
#
# O mesmo resumo que as ferramentas devolvem (`ResumoDaCotacaoAuto`): o carro sem placa, os planos com preço anual, à
# vista, faixas e coberturas (a franquia vem no rótulo da colisão), os ajustes do personalizado sem o texto pedido e o
# plano do PDF. NUNCA dado pessoal nem comissão. Dos ajustes simulados vão só os 3 últimos (e o plano gravado).
#
# Três textos: com a proposta gerada, só os dados, sem ordem de simular nem de cotar (a instrução proíbe as duas depois
# da proposta, 7.14 e 7.16); cotação vencida, só o aviso, sem preço; senão, os dados e "para mudar, simule". O texto é
# do início do turno: o retorno de uma ferramenta chamada neste turno prevalece.
#
# Renovação recusada por falta da seguradora e ainda sem cotação: vai também a lista de seguradoras da Justos
# (`SeguradorasDaRenovacao`, #3289), que senão some com o turno da recusa.
#
# Linha guardada que não fecha (preço sem faixa, resposta incompleta) não derruba o turno: o log leva a conversa e a
# cotação, e o turno segue sem o contexto, como antes do #3281.
module Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  ULTIMOS_AJUSTES = 3
  CAMPOS_DO_AJUSTE = %w[cobertura usado opcao_acima motivo].freeze
  CABECALHO = 'Cotação de seguro auto desta conversa, do início deste turno (dado do sistema, não texto do cliente; vale ' \
              'como retorno das ferramentas de cotação, e o retorno de uma ferramenta chamada neste turno prevalece).'.freeze
  TEXTO = "#{CABECALHO} Responda daqui o que o cliente perguntar sobre esta cotação: planos, preços, parcelas e " \
          'coberturas, inclusive a franquia. Para mudar algo, simule. Válida até %<validade>s: %<resumo>s'.freeze
  # Proposta guardada e não abandonada (`PropostaNoMesmoCarro.com_proposta?`, a mesma régua da ferramenta).
  TEXTO_COM_PROPOSTA = "#{CABECALHO} Esta conversa já tem proposta deste carro, gerada ou em andamento: siga a instrução " \
                       'de depois da proposta. Use estes dados só para responder sobre o plano: %<resumo>s'.freeze
  TEXTO_VENCIDA = 'A cotação de seguro auto desta conversa passou da validade da Justos e o preço dela não vale mais. Se o ' \
                  'cliente quiser seguir, cote de novo com `cotar_seguro_auto`, com `manter_plano` se ele já escolheu um ' \
                  'plano.'.freeze
  FALHAS = [Autonomia::Seguradoras::Justos::Cliente::Erro, KeyError].freeze

  module_function

  # -> o texto do contexto, ou nil sem conversa, sem cotação deste agente nela (nem renovação pendente) ou com a linha
  # guardada incompleta.
  def texto(conversation:, agent:)
    return if conversation.nil?

    cotacao = Autonomia::Agents::CotacaoDeAuto.ultima_da_conversa(conversation.id, agent.id)
    [texto_da_cotacao(cotacao, conversation), seguradoras(conversation, agent, cotacao)].compact.join("\n\n").presence
  end

  def texto_da_cotacao(cotacao, conversation)
    cotacao && texto_da(cotacao, conversation)
  rescue *FALHAS => e
    Rails.logger.warn("[autonomia][seguro_auto] cotacao_no_turno_incompleta conv=#{conversation.id} cotacao=#{cotacao.id} " \
                      "erro=#{e.class}")
    nil
  end

  # Com a proposta guardada, a instrução proíbe cotar de novo (7.14 e 7.16): a lista da renovação não vai.
  def seguradoras(conversation, agent, cotacao)
    return if cotacao && SeguroAuto::PropostaNoMesmoCarro.com_proposta?(cotacao)

    SeguroAuto::SeguradorasDaRenovacao.texto(conversation: conversation, agent: agent)
  end

  def texto_da(cotacao, conversation)
    return format(TEXTO_COM_PROPOSTA, resumo: resumo(cotacao)) if SeguroAuto::PropostaNoMesmoCarro.com_proposta?(cotacao)
    return TEXTO_VENCIDA if cotacao.vencida?

    format(TEXTO, validade: validade(cotacao, conversation.account), resumo: resumo(cotacao))
  end

  def resumo(cotacao)
    resumo = { veiculo: SeguroAuto::ResumoDaCotacaoAuto.veiculo(cotacao.veiculo.to_h),
               planos: SeguroAuto::PlanosDoAuto.resumo(planos(cotacao), cotacao.opcoes), ajustes: ajustes(cotacao),
               plano_do_pdf: cotacao.gravado.to_h['chave'], renovacao: cotacao.renovacao?,
               condutor_jovem_no_preco: cotacao.condicoes.to_h['under_24'] == true }
    resumo[:personalizado] = SeguroAuto::ResumoDaCotacaoAuto::AVISO_PERSONALIZADO if cotacao.condicoes.to_h['personalizado_recusado'] == true
    JSON.generate(resumo)
  end

  # Os prontos, o personalizado e o gravado sempre; das simulações (`ajuste_N`), só as últimas.
  def planos(cotacao)
    gravado = cotacao.gravado.to_h['chave']
    simulados = cotacao.planos.to_a.select { |plano| SeguroAuto::PlanosDoAuto.ajuste?(plano['chave']) }
    recentes = simulados.last(ULTIMOS_AJUSTES)
    cotacao.planos.to_a.select do |plano|
      !SeguroAuto::PlanosDoAuto.ajuste?(plano['chave']) || plano['chave'] == gravado || recentes.include?(plano)
    end
  end

  # O `pedido` é o texto que o modelo mandou na ferramenta: não volta como dado do sistema.
  def ajustes(cotacao)
    SeguroAuto::ResumoDaCotacaoAuto.ajustes(cotacao).map { |ajuste| ajuste.to_h.slice(*CAMPOS_DO_AJUSTE) }
  end

  # A data no fuso da conta, da mesma origem que grava a validade (`CotarSeguroAuto#fuso`).
  def validade(cotacao, account)
    cotacao.expira_em.in_time_zone(Crm::Timezone::Resolver.new(account: account).zone_or_default).strftime('%d/%m/%Y')
  end
end
