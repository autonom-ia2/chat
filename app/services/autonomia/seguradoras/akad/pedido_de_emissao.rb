# Os corpos da proposta e da emissão da Akad (#3967), montados com o que a própria cotação devolveu (`para_emitir`, em
# `Akad::Recortes`). Nada aqui é inventado: sem uma das partes, recusa antes da chamada (`PEDIDO_INVALIDO`, com o nome dela).
#
# CPF NÃO PASSA: no depósito recursal quem recebe a garantia pode ser uma pessoa, e os campos de pessoa politicamente exposta
# seriam uma declaração sobre ela que ninguém perguntou. Até a Akad dizer o que mandar nesse caso, é com a equipe.
module Autonomia::Seguradoras::Akad::PedidoDeEmissao
  BOLETO = 1
  CPF = 11
  # A Akad exige os dois campos mesmo fora do seguro de carro.
  SEM_MOTORISTA = { 'secondaryDriverCPF' => nil, 'secondaryDriverName' => nil }.freeze
  # Só para órgão ou empresa: a pergunta sobre pessoa politicamente exposta não se aplica, e "nopep" é o valor
  # que a Akad documenta.
  SEM_PEP = { 'PEP' => false, 'IDontWantToFillInTheInformation' => false, 'Profession' => 'nopep',
              'EstimatedPatrimony' => 'nopep', 'FinantialSituation' => 'nopep', 'PhoneNumber' => nil, 'Address' => 'nopep',
              'BirthDate' => nil }.freeze
  SEM_CARTAO = { 'cardName' => '', 'cardExpirationDate' => '', 'cardSecurityCode' => '' }.freeze

  module_function

  # `email`: quem a Akad avisa. `EmailsToNofify` é o nome do campo na API, escrito assim.
  def proposta(dados, email)
    { 'Identifier' => parte!(dados, 'identificador'), 'EmailsToNofify' => [email],
      'PersonalData' => segurado!(dados), 'brokerInfo' => parte!(dados, 'corretor'), 'PEPData' => SEM_PEP,
      'operationCode' => parte!(dados, 'operacao_id') }
  end

  def emissao(dados, parcelas)
    { 'quotationCode' => parte!(dados, 'identificador'),
      'paymentOption' => { 'paymentMethodId' => BOLETO, 'installmentNumber' => parcelas }.merge(SEM_CARTAO),
      'insuredData' => segurado!(dados), 'policyData' => { 'operationCode' => parte!(dados, 'operacao') },
      'brokerInfo' => parte!(dados, 'corretor'), 'PEPData' => SEM_PEP, 'GeneralConditionsAgreed' => true }
  end

  def segurado!(dados)
    segurado = parte!(dados, 'segurado')
    documento = segurado['identity'].to_s.upcase.delete('^A-Z0-9')
    recusar!('segurado') if documento.empty?
    recusar!('segurado', Autonomia::Seguradoras::Akad::Codigos::PESSOA_FISICA) if documento.length <= CPF

    segurado.merge(SEM_MOTORISTA)
  end

  def parte!(dados, nome)
    dados[nome].presence || recusar!(nome)
  end

  def recusar!(nome, codigo = Autonomia::Seguradoras::Akad::Codigos::PEDIDO_INVALIDO)
    raise Autonomia::Seguradoras::Akad::Erro.new(codigo, campos: [nome])
  end
end
