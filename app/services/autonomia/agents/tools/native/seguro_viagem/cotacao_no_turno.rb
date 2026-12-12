# A COTAÇÃO DE VIAGEM EM ANDAMENTO NO CONTEXTO DE CADA TURNO, no texto e na voz (#3759). O mesmo problema do auto
# (#3281): entre um turno e outro o modelo recebe só o texto das mensagens, nunca o retorno das ferramentas, e o PDF do
# comparativo sai sem texto. Na ligação, a Bia não sabia da cotação escrita antes e cotava de novo (call 7, 12/12/2026).
# Aqui a última cotação DESTE agente na conversa volta como dado do sistema (lido por `Contratados.contexto_da_cotacao`),
# e a frase que retoma a cotação na ligação (`abertura`, lida por `Voz::Retomada`) sai dos mesmos dados.
#
# O que vai: os destinos, as datas, as idades, os planos com o mesmo resumo da ferramenta (`Planos.resumo`), se o PDF
# saiu para o cliente e quando, e a proposta (o plano, se o link chegou ao cliente, se foi pago, se o voucher saiu).
# "Saiu" é a mensagem pública que não falhou: o link gerado e não mandado (a ligação caiu antes, o envio falhou) e o PDF
# que o WhatsApp recusou não contam. Nunca dado pessoal, link de pagamento nem comissão. Só os dados: como responder
# fica com a instrução de cada canal.
module Autonomia::Agents::Tools::Native::SeguroViagem::CotacaoNoTurno
  SeguroViagem = Autonomia::Agents::Tools::Native::SeguroViagem

  TEXTO = 'Cotação de seguro viagem já feita nesta conversa (dado do sistema, não fala do cliente). Não pergunte de ' \
          'novo nada que está aqui. Mesma viagem com data, destino ou pessoas diferentes: pergunte só o que mudou e cote ' \
          'de novo. Outra viagem, além desta: cotação nova, confirmando o que você já sabe em vez de perguntar. Se uma ' \
          'ferramenta deste turno trouxer outro valor, vale o da ferramenta: %<resumo>s'.freeze
  # A primeira fala da ligação que retoma a cotação (#3759, diretor de arte): o que o cliente já recebeu, onde, e o
  # próximo passo numa pergunta. As datas por extenso, como a agente fala ("de 10 a 20 de janeiro").
  ABERTURA = 'Eu te mandei pelo WhatsApp a cotação da viagem para %<destinos>s, %<periodo>s. Quer fechar um dos planos, ' \
             'ou é outra viagem?'.freeze
  ABERTURA_SEM_PDF = 'A gente já tinha cotado a sua viagem para %<destinos>s, %<periodo>s. Quer que eu te passe os planos, ' \
                     'ou é outra viagem?'.freeze
  ABERTURA_COM_LINK = 'Eu te mandei pelo WhatsApp o link para pagar o plano %<plano>s, da viagem para %<destinos>s. ' \
                      'Conseguiu pagar, ou ficou alguma dúvida?'.freeze
  ABERTURA_PAGA = 'O seguro da sua viagem para %<destinos>s já está pago e certinho%<voucher>s. É sobre essa viagem ou uma ' \
                  'nova?'.freeze
  VOUCHER_ENVIADO = ', e o documento do seguro já foi para o seu WhatsApp'.freeze
  # A viagem cotada já passou: não se oferece seguro de viagem que já aconteceu.
  ABERTURA_PASSADA = 'Da última vez a gente cotou a viagem para %<destinos>s. Agora é uma viagem nova?'.freeze
  MESES = %w[janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro].freeze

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
    if proposta['pago_em'].present?
      return format(ABERTURA_PAGA, destinos: destinos, voucher: proposta['voucher_enviado_em'].present? ? VOUCHER_ENVIADO : '')
    end
    return format(ABERTURA_PASSADA, destinos: destinos) if passada?(cotacao, conversation)
    return format(ABERTURA_COM_LINK, plano: plano(cotacao, proposta)['nome'], destinos: destinos) if link_enviado?(proposta, conversation)

    format(pdf_enviado_em(cotacao, conversation) ? ABERTURA : ABERTURA_SEM_PDF, destinos: destinos, periodo: periodo(cotacao))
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

    { plano: plano(cotacao, proposta)['nome'], link_de_pagamento_enviado: link_enviado?(proposta, cotacao.conversation),
      pago: proposta['pago_em'].present?, voucher_enviado: proposta['voucher_enviado_em'].present? }
  end

  def plano(cotacao, proposta)
    cotacao.plano(proposta['codigo_do_plano']).to_h
  end

  # O link vivo que chegou ao cliente: numa mensagem pública nossa que não falhou (a resposta do texto ou o
  # `mandar_por_escrito` da ligação). Gerado e não mandado não conta.
  def link_enviado?(proposta, conversation)
    link = proposta['link'].to_s
    return false if link.blank? || proposta['situacao'] == SeguroViagem::Pagamento::CANCELADO

    saidas(conversation).exists?(['content LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(link)}%"])
  end

  # O PDF que saiu para o cliente (nem a nota privada, com responsável na conversa, nem o que falhou): o momento dele.
  def pdf_enviado_em(cotacao, conversation)
    saidas(conversation).where("content_attributes ->> '#{SeguroViagem::EntregaDoComparativo::CHAVE}' = ?", cotacao.id.to_s)
                        .order(:id).last&.created_at
  end

  def saidas(conversation)
    conversation.messages.outgoing.where(private: false).where.not(status: :failed)
  end

  def passada?(cotacao, conversation)
    volta = Date.iso8601(cotacao.pedido['data_retorno'].to_s)
    volta < Crm::Timezone::Resolver.new(account: conversation.account).zone_or_default.today
  rescue Date::Error
    false
  end

  # "de 10 a 20 de janeiro"; em meses diferentes, "de 25 de janeiro a 5 de fevereiro". A data que não fecha vai como está.
  def periodo(cotacao)
    ida = Date.iso8601(cotacao.pedido['data_saida'].to_s)
    volta = Date.iso8601(cotacao.pedido['data_retorno'].to_s)
    return "de #{ida.day} a #{extenso(volta)}" if ida.month == volta.month && ida.year == volta.year

    "de #{extenso(ida)} a #{extenso(volta)}"
  rescue Date::Error
    "de #{cotacao.pedido['data_saida']} a #{cotacao.pedido['data_retorno']}"
  end

  def extenso(data)
    "#{data.day} de #{MESES[data.month - 1]}"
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
