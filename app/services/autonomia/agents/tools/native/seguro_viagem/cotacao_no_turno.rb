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
          'ferramenta deste turno trouxer outro valor, vale o da ferramenta. Com preco_de_hoje false, o preço pode ter ' \
          'mudado (a seguradora só garante o do dia): não o diga como atual e ofereça atualizar, cotando de novo com os ' \
          'mesmos dados: %<resumo>s'.freeze
  # A primeira fala da ligação que retoma a cotação (#3759, diretor de arte): o que o cliente já recebeu, onde, e o
  # próximo passo numa pergunta. As datas por extenso, como a agente fala ("de 10 a 20 de janeiro").
  ABERTURA = 'Eu te mandei pelo WhatsApp a cotação da viagem para %<destinos>s, %<periodo>s. Quer fechar um dos planos, ' \
             'ou é outra viagem?'.freeze
  ABERTURA_SEM_PDF = 'A gente já tinha cotado a sua viagem para %<destinos>s, %<periodo>s. Quer que eu te passe os planos, ' \
                     'ou é outra viagem?'.freeze
  ABERTURA_COM_LINK = 'Eu te mandei pelo WhatsApp o link para pagar %<o_que>s, da viagem para %<destinos>s. ' \
                      'Conseguiu pagar, ou ficou alguma dúvida?'.freeze
  # O cliente já tinha escolhido e recebido o link, que morreu sem pagamento: a agente lembra da escolha.
  ABERTURA_LINK_VENCIDO = 'Você ia fechar %<o_que>s da viagem para %<destinos>s, mas o link que eu te mandei não vale mais. ' \
                          'Quer que eu veja o preço de hoje e te mande outro, ou é outra viagem?'.freeze
  # A Universal cancela o link em 24 h; a ferramenta o dá por vencido antes (`GerarPropostaSeguroViagem`).
  VALIDADE_DO_LINK = Autonomia::Agents::Tools::Native::GerarPropostaSeguroViagem::VALIDADE_DO_LINK
  CONECTORES = { two_words_connector: ' e ', last_word_connector: ' e ', words_connector: ', ' }.freeze
  # Linha guardada fora do formato não derruba o turno nem a ligação (como no auto, #3281): vai sem o contexto.
  FALHAS = [KeyError, NoMethodError, TypeError, ArgumentError].freeze
  ABERTURA_PAGA = 'O seguro da sua viagem para %<destinos>s já está pago e certinho%<voucher>s. É sobre essa viagem ou uma ' \
                  'nova?'.freeze
  VOUCHER_ENVIADO = ', e o documento dele foi para o seu WhatsApp'.freeze
  ABERTURA_PAGA_PASSADA = 'Você fez com a gente o seguro da sua viagem para %<destinos>s. É sobre essa viagem ou uma nova?'.freeze
  # Cotação de outro dia: o preço só vale no dia (`CotacaoDeViagem#do_dia?`, a régua da proposta), e a agente oferece
  # atualizar em vez de afirmar o preço.
  ABERTURA_VELHA = '%<quando>s eu te mandei pelo WhatsApp a cotação da viagem para %<destinos>s, %<periodo>s. O preço pode ' \
                   'ter mudado: quer que eu atualize, ou é outra viagem?'.freeze
  ABERTURA_VELHA_SEM_PDF = '%<quando>s a gente cotou a sua viagem para %<destinos>s, %<periodo>s. O preço pode ter mudado: ' \
                           'quer que eu atualize, ou é outra viagem?'.freeze
  # A ida já passou: a seguradora não cota viagem começada (`Pedido`, :saida_passada), e a agente não oferece atualizar.
  ABERTURA_PASSADA = 'Da última vez a gente cotou a viagem para %<destinos>s. Agora é uma viagem nova?'.freeze
  MESES = %w[janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro].freeze

  module_function

  # -> o texto do contexto, ou nil sem conversa ou sem cotação deste agente nela.
  def texto(conversation:, agent:)
    cotacao = ultima(conversation, agent)
    cotacao && format(TEXTO, resumo: JSON.generate(resumo(cotacao, conversation)))
  rescue *FALHAS => e
    incompleta(e, conversation, cotacao)
  end

  # -> a frase com que a ligação retoma a cotação, ou nil sem cotação.
  def abertura(conversation:, agent:)
    cotacao = ultima(conversation, agent)
    return if cotacao.nil?

    destinos = destinos(cotacao).to_sentence(**CONECTORES)
    pela_proposta(cotacao, conversation, destinos) || pela_cotacao(cotacao, conversation, destinos)
  rescue *FALHAS => e
    incompleta(e, conversation, cotacao)
  end

  # Pago, viagem começada ou link mandado: a frase sai da proposta (ou da data), não da cotação.
  def pela_proposta(cotacao, conversation, destinos)
    proposta = cotacao.proposta.to_h
    return paga(cotacao, conversation, destinos) if proposta['pago_em'].present?
    return format(ABERTURA_PASSADA, destinos: destinos) if passou?(cotacao, 'data_saida', conversation)
    return unless link_enviado?(proposta, conversation)

    format(vale?(proposta) ? ABERTURA_COM_LINK : ABERTURA_LINK_VENCIDO, o_que: o_que(cotacao, proposta), destinos: destinos)
  end

  def paga(cotacao, conversation, destinos)
    return format(ABERTURA_PAGA_PASSADA, destinos: destinos) if passou?(cotacao, 'data_retorno', conversation)

    format(ABERTURA_PAGA, destinos: destinos, voucher: cotacao.proposta['voucher_enviado_em'].present? ? VOUCHER_ENVIADO : '')
  end

  def pela_cotacao(cotacao, conversation, destinos)
    enviado = pdf_enviado_em(cotacao, conversation)
    return velha(cotacao, conversation, enviado, destinos) unless cotacao.do_dia?(fuso(conversation))

    format(enviado ? ABERTURA : ABERTURA_SEM_PDF, destinos: destinos, periodo: periodo(cotacao))
  end

  def incompleta(erro, conversation, cotacao)
    Rails.logger.warn("[autonomia][seguro_viagem] cotacao_no_turno_incompleta conv=#{conversation&.id} cotacao=#{cotacao&.id} " \
                      "erro=#{erro.class}")
    nil
  end

  def o_que(cotacao, proposta)
    nome = plano(cotacao, proposta)['nome'].presence
    nome ? "o plano #{nome}" : 'o seguro'
  end

  def velha(cotacao, conversation, enviado, destinos)
    dia = cotacao.created_at.in_time_zone(fuso(conversation)).to_date
    quando = dia == fuso(conversation).today - 1 ? 'Ontem' : "No dia #{extenso(dia)}"
    format(enviado ? ABERTURA_VELHA : ABERTURA_VELHA_SEM_PDF, quando: quando, destinos: destinos, periodo: periodo(cotacao))
  end

  def ultima(conversation, agent)
    conversation && Autonomia::Agents::CotacaoDeViagem.ultima_da_conversa(conversation.id, agent.id)
  end

  def resumo(cotacao, conversation)
    pedido = cotacao.pedido.to_h
    enviado = pdf_enviado_em(cotacao, conversation)
    { destinos: destinos(cotacao), ida: data(pedido['data_saida']), volta: data(pedido['data_retorno']),
      idades: cotacao.idades, motivo: pedido['motivo'], planos: SeguroViagem::Planos.resumo(cotacao.planos.to_a, pedido),
      cotada_em: hora(cotacao.created_at, conversation), preco_de_hoje: preco_de_hoje(cotacao, conversation),
      pdf_enviado_ao_cliente: enviado ? hora(enviado, conversation) : false, proposta: proposta(cotacao) }.compact
  end

  # Só vai quando atualizar faz sentido: paga ou com o link valendo, o preço é o do link; viagem começada, não se cota.
  def preco_de_hoje(cotacao, conversation)
    proposta = cotacao.proposta.to_h
    return if proposta['pago_em'].present? || passou?(cotacao, 'data_saida', conversation)
    return if vale?(proposta) && link_enviado?(proposta, conversation)

    cotacao.do_dia?(fuso(conversation))
  end

  def proposta(cotacao)
    proposta = cotacao.proposta.to_h
    return if proposta.blank?

    enviado = link_enviado?(proposta, cotacao.conversation)
    { plano: plano(cotacao, proposta)['nome'], link_de_pagamento_enviado: enviado,
      link_vencido: enviado && proposta['pago_em'].blank? && !vale?(proposta), pago: proposta['pago_em'].present?,
      voucher_enviado: proposta['voucher_enviado_em'].present? }
  end

  def plano(cotacao, proposta)
    cotacao.plano(proposta['codigo_do_plano']).to_h
  end

  # O link ainda vale: nem cancelado pela seguradora (a conferência do pagamento grava) nem vencido.
  def vale?(proposta)
    return false if proposta['situacao'] == SeguroViagem::Pagamento::CANCELADO

    momento = Time.zone.parse(proposta['gerada_em'].to_s)
    momento.present? && momento > VALIDADE_DO_LINK.ago
  end

  # O link que chegou ao cliente: numa mensagem pública nossa que não falhou (a resposta do texto ou o
  # `mandar_por_escrito` da ligação). Gerado e não mandado não conta.
  def link_enviado?(proposta, conversation)
    link = proposta['link'].to_s
    return false if link.blank?

    saidas(conversation).exists?(['content LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(link)}%"])
  end

  # O PDF que saiu para o cliente (nem a nota privada, com responsável na conversa, nem o que falhou): o momento dele. O
  # `content_attributes` é JSON gravado como texto, que o `->>` direto não enxerga (`PendenciaDeEnvio::OBJETO_LIDO_SQL`).
  def pdf_enviado_em(cotacao, conversation)
    saidas(conversation).where("#{Autonomia::Agents::Tools::PendenciaDeEnvio::OBJETO_LIDO_SQL} ->> ? = ?",
                               SeguroViagem::EntregaDoComparativo::CHAVE, cotacao.id.to_s)
                        .order(:id).last&.created_at
  end

  def saidas(conversation)
    conversation.messages.outgoing.where(private: false).where.not(status: :failed)
  end

  def passou?(cotacao, data, conversation)
    Date.iso8601(cotacao.pedido[data].to_s) < fuso(conversation).today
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
    cotacao.pedido['destinos_nomes'].to_a.compact_blank.presence || cotacao.pedido['destinos'].to_a.compact_blank
  end

  # A data guardada que não fecha não derruba o turno nem a ligação: vai como está.
  def data(iso)
    Date.iso8601(iso.to_s).strftime('%d/%m')
  rescue Date::Error
    iso.to_s
  end

  def hora(momento, conversation)
    momento.in_time_zone(fuso(conversation)).strftime('%d/%m %H:%M')
  end

  def fuso(conversation)
    Crm::Timezone::Resolver.new(account: conversation.account).zone_or_default
  end
end
