# As duas versões da mensagem (#3099) no cartão: o texto da segunda e quem recebe qual.
module Autonomia::Guide::CartaoDaCampanha::Versoes
  Motor = ::CampaignJourney::DuasVersoes

  private

  # Outro modelo aprovado com as mesmas variáveis, ou outro texto.
  def da_segunda(caixa, dados, parametros: nil, variaveis: {})
    dados = campos(dados)
    return legivel(dados[:message_body].to_s).presence if dados[:template_name].blank?

    do_modelo(caixa, campos(parametros).merge(name: dados[:template_name], language: dados[:template_language]), variaveis)
  end

  def segunda_gravada(ligacao)
    versoes = Motor.new(ligacao)
    versoes.segunda if versoes.ativo?
  end

  # Com pouca gente cada pessoa recebe uma das duas; com muita, uma parte testa e as outras recebem a vencedora.
  # `total`: quem vai receber, já sem o grupo de controle, como no sorteio. Sem ele (nil), diz só o que vale nos dois casos.
  def como_divide(regra, total)
    regra = campos(regra)
    divisao = opcao(Motor::DIVISOES, inteiro(regra[:divisao]))
    return texto('versoes.todos') if total.nil? || Motor.plano(total, divisao)[:modo] == 'todos'

    criterio = opcao(Motor::CRITERIOS, regra[:criterio])
    espera = Motor::ESPERAS.find { |horas| horas == inteiro(regra[:espera_horas]) } || Motor::ESPERA_POR_CRITERIO[criterio]
    texto("versoes.#{criterio}", horas: espera)
  end

  # A campanha gravada já foi sorteada: vale o que o sorteio e a escolha deixaram.
  def como_dividiu(ligacao)
    return texto('versoes.todos') if ligacao.teste_estado == 'todos'
    return texto('versoes.escolhida', versao: ligacao.teste_vencedora) if ligacao.teste_vencedora

    texto("versoes.#{ligacao.teste_criterio}", horas: ligacao.teste_espera_horas)
  end

  def opcao(opcoes, valor) = opcoes.include?(valor) ? valor : opcoes.first
end
