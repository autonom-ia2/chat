# Os corpos da proposta e da emissão da Akad (#3967), montados com o que a própria cotação devolveu (`para_emitir`, em
# `Akad::Recortes`). Nada aqui é inventado: sem uma das partes, é erro de programação, recusado antes da chamada.
module Autonomia::Seguradoras::Akad::PedidoDeEmissao
  BOLETO = 1
  # A Akad exige os dois campos mesmo fora do seguro de carro.
  SEM_MOTORISTA = { 'secondaryDriverCPF' => nil, 'secondaryDriverName' => nil }.freeze
  # Quem pede a garantia é órgão ou empresa, então a pergunta sobre pessoa politicamente exposta não se aplica: "nopep" é
  # o valor que a Akad documenta para isso.
  SEM_PEP = { 'PEP' => false, 'IDontWantToFillInTheInformation' => false, 'Profession' => 'nopep',
              'EstimatedPatrimony' => 'nopep', 'FinantialSituation' => 'nopep', 'PhoneNumber' => nil, 'Address' => 'nopep',
              'BirthDate' => nil }.freeze
  SEM_CARTAO = { 'cardName' => '', 'cardExpirationDate' => '', 'cardSecurityCode' => '' }.freeze

  module_function

  # `email`: quem a Akad avisa. `EmailsToNofify` é o nome do campo na API, escrito assim.
  def proposta(dados, email)
    { 'Identifier' => dados.fetch('identificador'), 'EmailsToNofify' => [email],
      'PersonalData' => segurado(dados), 'brokerInfo' => dados.fetch('corretor'), 'PEPData' => SEM_PEP,
      'operationCode' => dados.fetch('operacao_id') }
  end

  def emissao(dados, parcelas)
    { 'quotationCode' => dados.fetch('identificador'),
      'paymentOption' => { 'paymentMethodId' => BOLETO, 'installmentNumber' => parcelas }.merge(SEM_CARTAO),
      'insuredData' => segurado(dados), 'policyData' => { 'operationCode' => dados.fetch('operacao') },
      'brokerInfo' => dados.fetch('corretor'), 'PEPData' => SEM_PEP, 'GeneralConditionsAgreed' => true }
  end

  def segurado(dados)
    dados.fetch('segurado').merge(SEM_MOTORISTA)
  end
end
