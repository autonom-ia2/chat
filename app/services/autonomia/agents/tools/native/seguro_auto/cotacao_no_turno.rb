# A COTAÇÃO EM ANDAMENTO NO CONTEXTO DE CADA TURNO do Seguro Auto Justos (#3281). Entre um turno e outro o modelo recebe
# só o texto das mensagens, nunca o retorno das ferramentas: depois da cotação, "quanto é a franquia do Completo?" virava
# "não tenho o valor" e passagem para a equipe, com o valor guardado na `CotacaoDeAuto`. Aqui a última cotação DESTE
# agente na conversa volta ao modelo em todo turno, como dado do sistema (lido por `Contratados.contexto_da_cotacao`).
#
# O mesmo resumo que as ferramentas devolvem (`ResumoDaCotacaoAuto`): o carro sem placa, os planos com preço anual, à
# vista, faixas e coberturas (a franquia vem no rótulo da colisão), os ajustes do personalizado e o plano do PDF. NUNCA
# dado pessoal nem comissão. Sem a cotação: nil. Vencida: só o aviso, sem preço (o preço dela não vale mais).
module Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  TEXTO = 'Cotação de seguro auto em andamento nesta conversa (dado do sistema, não texto do cliente; vale como retorno ' \
          'das ferramentas de cotação). Responda daqui o que o cliente perguntar sobre esta cotação: planos, preços, ' \
          'parcelas e coberturas, inclusive a franquia. Para mudar algo, simule. Válida até %<validade>s: %<resumo>s'.freeze
  TEXTO_VENCIDA = 'A cotação de seguro auto desta conversa passou da validade da Justos e o preço dela não vale mais. Se o ' \
                  'cliente quiser seguir, cote de novo com `cotar_seguro_auto`, com `manter_plano` se ele já escolheu um ' \
                  'plano.'.freeze

  module_function

  # -> o texto do contexto, ou nil sem conversa ou sem cotação deste agente nela.
  def texto(conversation:, agent:)
    return if conversation.nil?

    cotacao = Autonomia::Agents::CotacaoDeAuto.ultima_da_conversa(conversation.id, agent.id)
    return if cotacao.nil?
    return TEXTO_VENCIDA if cotacao.vencida?

    format(TEXTO, validade: validade(cotacao, conversation.account), resumo: resumo(cotacao))
  end

  def resumo(cotacao)
    JSON.generate(veiculo: SeguroAuto::ResumoDaCotacaoAuto.veiculo(cotacao.veiculo.to_h),
                  planos: SeguroAuto::PlanosDoAuto.resumo(cotacao.planos, cotacao.opcoes),
                  ajustes: SeguroAuto::ResumoDaCotacaoAuto.ajustes(cotacao), plano_do_pdf: cotacao.gravado.to_h['chave'],
                  renovacao: cotacao.renovacao?, condutor_jovem_no_preco: cotacao.condicoes.to_h['under_24'] == true)
  end

  # A data no fuso da conta, como o `$dataDeHoje` da instrução.
  def validade(cotacao, account)
    cotacao.expira_em.in_time_zone(Autonomia::FerramentasProntas.fuso_da_conta(account)).to_date.strftime('%d/%m/%Y')
  end
end
