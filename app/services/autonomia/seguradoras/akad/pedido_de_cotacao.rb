# O corpo da cotação da Akad (#3967), montado com os dados já conferidos. `garantia`: o que o cliente pediu
# (`SeguroGarantia::PedidoDeGarantia#garantia`); `empresa`: o cadastro de quem contrata (`Recortes.empresa`); `corretora`:
# `Cliente#corretora`; `quem_pede`: o segurado, com endereço (`SeguroGarantia::QuemPede`). As perguntas de `RiskAnalysis` são
# numeradas pela Akad e mudam com a modalidade.
module Autonomia::Seguradoras::Akad::PedidoDeCotacao
  LICITANTE = 'PROTECTOR_LICITANTE'.freeze
  # A Akad separa o contrato com órgão público do contrato entre empresas.
  EXECUTANTE = { true => 'PROTECTOR_EXECUTANTE', false => 'PROTECTOR_EXECUTANTE_PR' }.freeze
  RECURSAL = 'PROTECTOR_DEPOSITO_RECURSAL'.freeze
  # O adiantamento de pagamento (#4021): a Akad aceita órgão e empresa no mesmo código e não confere o teto de 30% do contrato, que fica
  # com `PedidoDeGarantia`.
  ADIANTAMENTO = 'PROTECTOR_ADIANTAMENTO_PAGAMENTO'.freeze
  # As garantias judiciais (#4021), conferidas na homologação em 21/12/2026: cível pede no mínimo 2 anos, trabalhista 3, e as fiscais
  # exatamente 5.
  JUDICIAIS = { 'civel' => 'PROTECTOR_CIVEL', 'trabalhista' => 'PROTECTOR_TRABALHISTA',
                'execucao_fiscal' => 'PROTECTOR_EXECUCAO_FISCAL', 'fiscal_antecipatoria' => 'PROTECTOR_FISCAL_ANTECIPATORIA' }.freeze
  # O tipo da ação de cada judicial, na numeração da documentação da Akad (pergunta 2), como os recursos do recursal.
  ACOES = {
    'civel' => { 'cobranca' => '1', 'cumprimento_de_sentenca' => '2', 'execucao' => '3', 'declaratoria' => '4', 'rescisoria' => '5',
                 'mandado_de_seguranca' => '6' },
    'trabalhista' => { 'reclamacao_trabalhista' => '1', 'cumprimento_de_sentenca' => '2' },
    'execucao_fiscal' => { 'execucao_fiscal' => '1', 'anulatoria' => '2', 'mandado_de_seguranca' => '3', 'declaratoria' => '4',
                           'rescisoria' => '5' },
    'fiscal_antecipatoria' => { 'antecipacao_de_garantia' => '1', 'mandado_de_seguranca' => '2', 'anulatoria' => '3',
                                'declaratoria' => '4' }
  }.freeze
  TIPOS_DE_CONTRATO = { 'fornecimento' => '1', 'servico' => '2', 'construcao' => '3' }.freeze
  RECURSOS = { 'ordinario' => '1', 'revista' => '2', 'embargos' => '3', 'extraordinario' => '4', 'acao_rescisoria' => '5',
               'agravo_de_instrumento' => '6' }.freeze
  # Anos de vigência do depósito recursal -> a opção da Akad.
  ANOS = { 3 => '1', 4 => '2', 5 => '3' }.freeze
  # O acréscimo que a regra da Justiça do Trabalho exige sobre o depósito.
  ACRESCIMO_DO_RECURSAL = '30'.freeze
  UNICA_OPCAO = '1'.freeze
  # A Akad guarda a data como a meia-noite de Brasília em UTC.
  DATA = '%Y-%m-%dT03:00:00.000Z'.freeze

  module_function

  def montar(garantia:, empresa:, corretora:, quem_pede:)
    base(empresa, corretora).merge('PersonalData' => segurado(quem_pede)).merge(da_modalidade(garantia, quem_pede))
  end

  def base(empresa, corretora)
    firma = { 'id' => corretora['id'], 'name' => corretora['nome'], 'susepNumber' => corretora['susep'], 'percentage' => '100' }
    { 'TakerData' => { 'Cnpj' => empresa['cnpj'] }, 'BrokerInfo' => nil, 'EconomicGroupId' => empresa['grupo_id'],
      'BrokerageFirmList' => [firma], 'BrokerIdentityPartyAdmin' => corretora['usuario'], 'BrokerageFirmIdentity' => nil,
      'identifier' => nil }
  end

  def segurado(dados)
    { 'Name' => dados['nome'], 'Identity' => dados['documento'], 'ZipCode' => dados['cep'], 'Address' => dados['logradouro'],
      'Number' => dados['numero'], 'Neighborhood' => dados['bairro'], 'City' => dados['cidade'], 'State' => dados['uf'],
      'Email' => '', 'PhoneNumber' => dados['telefone'].to_s, 'Complement' => dados['complemento'].to_s,
      'isBlackListed' => false }
  end

  def da_modalidade(garantia, quem_pede)
    case garantia.fetch('modalidade')
    when 'licitante' then licitante(garantia)
    when 'executante' then executante(garantia, quem_pede.fetch('publico'))
    when 'recursal' then recursal(garantia)
    when 'adiantamento' then adiantamento(garantia)
    else judicial(garantia, quem_pede)
    end
  end

  def licitante(garantia)
    { 'OperationCode' => LICITANTE,
      'NoticeData' => { 'Value' => garantia['valor_do_documento'].to_f, 'PublishDate' => data(garantia['data_do_documento']),
                        'Identification' => garantia['numero_do_documento'], 'BidderObjectDescription' => garantia['objeto'] },
      'RiskAnalysis' => respostas(valor(garantia), UNICA_OPCAO, data(garantia['inicio']), data(garantia['fim'])) }
  end

  def executante(garantia, publico)
    { 'OperationCode' => EXECUTANTE.fetch(publico),
      'ContractData' => contrato(garantia),
      'RiskAnalysis' => respostas(valor(garantia), TIPOS_DE_CONTRATO.fetch(garantia['tipo_de_contrato']), data(garantia['inicio']),
                                  data(garantia['fim']), garantia['cobertura_trabalhista'].to_s) }
  end

  def contrato(garantia)
    { 'Value' => garantia['valor_do_documento'].to_f, 'Identification' => garantia['numero_do_documento'],
      'Date' => data(garantia['data_do_documento']), 'Description' => garantia['objeto'] }
  end

  def recursal(garantia)
    { 'OperationCode' => RECURSAL, 'ContractData' => nil, 'leadidentifier' => nil,
      'PolicyData' => { 'ContractName' => garantia['numero_do_documento'], 'Claimant' => garantia['tribunal'], 'OtherPart' => nil,
                        'ActiveDebtCertificate' => nil, 'TaxInDiscussion' => nil },
      'RiskAnalysis' => respostas(valor(garantia), RECURSOS.fetch(garantia['recurso']), ACRESCIMO_DO_RECURSAL, data(garantia['inicio']),
                                  ANOS.fetch(garantia['anos'])) }
  end

  def adiantamento(garantia)
    { 'OperationCode' => ADIANTAMENTO,
      'ContractData' => contrato(garantia),
      'RiskAnalysis' => respostas(valor(garantia), UNICA_OPCAO, data(garantia['inicio']), data(garantia['fim'])) }
  end

  # A data base (pergunta 6) é o começo da garantia. O acréscimo vai à parte: a Akad o soma ao valor.
  def judicial(garantia, quem_pede)
    modalidade = garantia.fetch('modalidade')
    { 'OperationCode' => JUDICIAIS.fetch(modalidade), 'ContractData' => nil, 'leadidentifier' => nil,
      'PolicyData' => do_processo(garantia, quem_pede),
      'RiskAnalysis' => respostas(valor(garantia), ACOES.fetch(modalidade).fetch(garantia['acao']), garantia['acrescimo'].to_s,
                                  data(garantia['inicio']), data(garantia['fim']), data(garantia['inicio'])) }
  end

  # O que identifica o processo em cada judicial. A outra parte do cível é quem recebe a garantia.
  def do_processo(garantia, quem_pede)
    { 'ContractName' => garantia['numero_do_documento'], 'Claimant' => garantia['tribunal'],
      'OtherPart' => (quem_pede['nome'] if garantia['modalidade'] == 'civel'), 'ActiveDebtCertificate' => garantia['cda'],
      'TaxInDiscussion' => garantia['tributo'], 'ViolationNotice' => garantia['auto_de_infracao'] }
  end

  def respostas(*valores)
    valores.map.with_index(1) { |resposta, pergunta| { 'questionId' => pergunta.to_s, 'answer' => resposta } }
  end

  def valor(garantia)
    garantia['valor_da_garantia'].to_s('F')
  end

  def data(dia)
    dia.strftime(DATA)
  end
end
