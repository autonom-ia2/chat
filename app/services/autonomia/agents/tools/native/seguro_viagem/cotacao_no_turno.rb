# A COTAÇÃO DE VIAGEM EM ANDAMENTO NO CONTEXTO DE CADA TURNO, no texto e na voz (#3759). O mesmo problema do auto
# (#3281): entre um turno e outro o modelo recebe só o texto das mensagens, nunca o retorno das ferramentas, e o PDF do
# comparativo sai sem texto. Na ligação, a Bia não sabia da cotação escrita antes e cotava de novo (call 7, 12/12/2026).
# Aqui a última cotação DESTE agente na conversa volta como dado do sistema (lido por `Contratados.contexto_da_cotacao`),
# e a frase que retoma a cotação na ligação (`abertura`, lida por `Voz::Retomada`) sai dos mesmos dados.
#
# O que vai: os destinos, as datas, as idades, os planos com o mesmo resumo da ferramenta (`Planos.resumo`), se o PDF
# saiu para o cliente e quando, e a proposta (o plano, se o link foi gerado, se foi pago, se o voucher saiu). Nunca
# dado pessoal, link de pagamento nem comissão. Só os dados: como responder fica com a instrução de cada canal.
module Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem

  TEXTO = 'Cotação de seguro viagem desta conversa, do início deste turno (dado do sistema, não texto do cliente; o ' \
          'retorno de uma ferramenta chamada neste turno prevalece). Não pergunte de novo ao cliente o que já está ' \
          'aqui; viagem diferente pede cotação nova: %<resumo>s'.freeze
  # A primeira fala da ligação que retoma a cotação (#3759): o que o cliente já recebeu e uma pergunta para seguir.
  ABERTURA = 'Vi que já te mandei a cotação para %<destinos>s, de %<ida>s a %<volta>s. Quer seguir com ela?'.freeze
  ABERTURA_SEM_PDF = 'Vi que a gente já cotou a viagem para %<destinos>s, de %<ida>s a %<volta>s. Quer seguir com ela?'.freeze
  ABERTURA_COM_LINK = 'Vi que já te mandei o link de pagamento do %<plano>s, da viagem para %<destinos>s. Conseguiu pagar?'.freeze
  ABERTURA_PAGA = 'Vi que o seguro da viagem para %<destinos>s já está pago. Em que posso te ajudar?'.freeze

  module_function

  # -> o texto do contexto, ou nil sem conversa ou sem cotação deste agente nela.
  def texto(conversation:, agent:)
    cotacao = ultima(conversation, agent)
    cotacao && format(TEXTO, resumo: JSON.generate(resumo(cotacao, conversation)))
  end

  # -> a frase com que a ligação retoma a cotação, ou nil sem cotação.
  def abertura(conversation:, agent:)
    cotacao = ultima(conversation, agent)
    return if cotacao.nil?

    proposta = cotacao.proposta.to_h
    destinos = destinos(cotacao).to_sentence(locale: :pt_BR)
    return format(ABERTURA_PAGA, destinos: destinos) if proposta['pago_em'].present?
    return format(ABERTURA_COM_LINK, plano: plano(cotacao, proposta)['nome'], destinos: destinos) if link?(proposta)

    format(pdf_enviado_em(cotacao, conversation) ? ABERTURA : ABERTURA_SEM_PDF,
           destinos: destinos, ida: data(cotacao.pedido['data_saida']), volta: data(cotacao.pedido['data_retorno']))
  end

  def ultima(conversation, agent)
    conversation && Autonomia::Agents::CotacaoDeViagem.ultima_da_conversa(conversation.id, agent.id)
  end

  def resumo(cotacao, conversation)
    pedido = cotacao.pedido.to_h
    enviado = pdf_enviado_em(cotacao, conversation)
    { destinos: destinos(cotacao), ida: data(pedido['data_saida']), volta: data(pedido['data_retorno']),
      idades: cotacao.idades, motivo: pedido['motivo'], planos: SeguroViagem::Planos.resumo(cotacao.planos.to_a, pedido),
      pdf_enviado_ao_cliente: enviado ? hora(enviado, conversation) : false, proposta: proposta(cotacao) }.compact
  end

  def proposta(cotacao)
    proposta = cotacao.proposta.to_h
    return if proposta.blank?

    { plano: plano(cotacao, proposta)['nome'], link_de_pagamento_enviado: link?(proposta),
      pago: proposta['pago_em'].present?, voucher_enviado: proposta['voucher_enviado_em'].present? }
  end

  def plano(cotacao, proposta)
    cotacao.plano(proposta['codigo_do_plano']).to_h
  end

  def link?(proposta)
    proposta['link'].present? && proposta['situacao'] != SeguroViagem::Pagamento::CANCELADO
  end

  # O PDF que saiu para o cliente (a nota privada, com responsável na conversa, não saiu): o momento da mensagem.
  def pdf_enviado_em(cotacao, conversation)
    conversation.messages.where(private: false)
                .where("content_attributes ->> '#{SeguroViagem::EntregaDoComparativo::CHAVE}' = ?", cotacao.id.to_s)
                .order(:id).last&.created_at
  end

  def destinos(cotacao)
    cotacao.pedido['destinos_nomes'].presence || cotacao.pedido['destinos'].to_a
  end

  # A data guardada que não fecha não derruba o turno nem a ligação: vai como está.
  def data(iso)
    Date.iso8601(iso.to_s).strftime('%d/%m')
  rescue Date::Error
    iso.to_s
  end

  def hora(momento, conversation)
    momento.in_time_zone(Crm::Timezone::Resolver.new(account: conversation.account).zone_or_default).strftime('%d/%m %H:%M')
  end
end
