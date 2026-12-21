# #3967: a Akad de mentira das specs do Seguro Garantia (as ferramentas e os gatilhos do `recusa_registro_spec`). Só WebMock e as
# fixtures fictícias de `spec/fixtures/files/akad/`. Incluído à mão (`include AkadGarantia`) só onde se usa.
module AkadGarantia
  API = 'https://akad.exemplo.test'.freeze
  EMPRESA = '12345678000195'.freeze
  ORGAO = '11222333000181'.freeze
  CPF = '12345678909'.freeze
  MINUTA = '1000010000020260001'.freeze
  CERTIFICADO = '0001202600000000001'.freeze
  PDF_DA_MINUTA = 'https://exemploakad.blob.core.windows.net/minutas/1/minuta.pdf'.freeze
  AMBIENTE = { AKAD_API_URL: API, AKAD_CHAVE_DE_ASSINATURA: 'assinatura-teste', AKAD_CLIENT_ID: 'cliente-teste',
               AKAD_CLIENT_SECRET: 'segredo-teste', AKAD_CORRETORA_ID: '1', AKAD_EMPRESA_DE_TESTE: nil }.freeze
  ROTAS = {
    login: [:post, '/security/connect/token'],
    corretora: [:get, '/partyadmin/api/brokeragefirm/1'],
    empresas: [:get, '/partyAdmin/api/obligee/listTakerByUserLogged'],
    analise: [:post, '/rating/api/enterprise-legal-data/brokerage-firm-taker-analysis'],
    cotacao: [:post, '/quotation/api/quotation'],
    minuta: [:get, '/quotation/api/quotation/100001/quotation-document'],
    proposta: [:post, '/quotation/api/proposal'],
    emissao: [:post, '/checkout/api/checkout']
  }.freeze

  def akad_fixture(nome)
    JSON.parse(file_fixture("akad/#{nome}.json").read)
  end

  # O ambiente da Akad e um cache de verdade (o Bearer e o cadastro da empresa ficam guardados, como em produção).
  def no_ambiente_da_akad(&)
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    with_modified_env(AMBIENTE, &)
  ensure
    Rails.cache = original
  end

  def acesso_akad(agente)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: agente.account, agent: agente, seguradora: 'akad', login: 'corretora-teste',
                                                  senha: SecureRandom.hex(4), estado: 'ok')
  end

  # Todas as rotas respondendo. `ordem` recebe o nome de cada chamada. `respostas` troca a de uma rota: Hash ou Array é o corpo;
  # Integer, só o status. -> os pedidos, pelo nome da rota.
  def stub_akad(ordem: [], **respostas)
    stub_request(:get, PDF_DA_MINUTA).to_return(status: 200, body: '%PDF-1.7 teste')
    stub_empresas_privadas
    stub_orgao
    ROTAS.to_h do |nome, (metodo, caminho)|
      resposta = respostas.fetch(nome) { resposta_padrao(nome) }
      [nome, stub_request(metodo, "#{API}#{caminho}").to_return do
        ordem << nome
        resposta.is_a?(Integer) ? { status: resposta, body: '' } : { status: 200, body: resposta.to_json }
      end]
    end
  end

  def resposta_padrao(nome)
    case nome
    when :login then { access_token: JWT.encode({ 'preferred_username' => 'corretora-teste' }, nil, 'none'), expires_in: 3600 }
    when :corretora then { id: 1, name: 'Corretora Exemplo', susepNumber: '000000001' }
    when :analise then { name: 'CONSTRUTORA EXEMPLO LTDA', status: 'APPROVED', deniedReasons: [] }
    when :proposta then akad_fixture('cotacao')
    else akad_fixture(nome)
    end
  end

  # #3991: a ferramenta confere se o CNPJ dado como o da empresa é de um órgão. Qualquer outro CNPJ é de empresa privada; o do órgão
  # (`stub_orgao`), declarado depois, vale mais.
  def stub_empresas_privadas
    dados = { razao_social: 'CONSTRUTORA EXEMPLO LTDA', codigo_natureza_juridica: 2062, descricao_tipo_de_logradouro: 'RUA', logradouro: 'UM',
              numero: '1', bairro: 'CENTRO', cep: 1_000_000, municipio: 'VALE SERENO', uf: 'SP' }
    stub_request(:get, ->(uri) { uri.host == 'brasilapi.com.br' && uri.path.start_with?('/api/cnpj/v1/') })
      .to_return(status: 200, body: dados.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def stub_orgao(status: 200, **troca)
    dados = { razao_social: 'MUNICIPIO DE VALE SERENO', codigo_natureza_juridica: 1244, descricao_tipo_de_logradouro: 'RUA',
              logradouro: 'DAS ACACIAS', numero: '1', bairro: 'CENTRO', cep: 1_000_000, municipio: 'VALE SERENO', uf: 'SP',
              ddd_telefone_1: '1130000000' }.merge(troca)
    stub_request(:get, "https://brasilapi.com.br/api/cnpj/v1/#{ORGAO}")
      .to_return(status: status, body: dados.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, "https://api.opencnpj.org/#{ORGAO}").to_return(status: status == 200 ? 404 : status)
    resolver_hosts_das_prontas
  end

  def licitacao(**troca)
    { 'modalidade' => 'licitante', 'cnpj_da_empresa' => '12.345.678/0001-95', 'documento_de_quem_pede' => ORGAO,
      'numero_do_documento' => 'Pregão 012/2026', 'valor_da_garantia' => 12_000, 'valor_do_documento' => 240_000,
      'data_do_documento' => '2026-12-01', 'objeto' => 'Reforma da escola', 'inicio' => '2026-12-20', 'fim' => '2027-06-20' }
      .merge(troca.transform_keys(&:to_s))
  end

  def recursal(**troca)
    { 'modalidade' => 'recursal', 'cnpj_da_empresa' => EMPRESA, 'documento_de_quem_pede' => CPF, 'nome_de_quem_pede' => 'Fulana de Teste',
      'cep_de_quem_pede' => '01310-100', 'numero_de_quem_pede' => '10', 'numero_do_documento' => '0001234-56.2026.5.02.0001',
      'valor_da_garantia' => 10_000, 'inicio' => '2026-12-20', 'recurso' => 'ordinario', 'tribunal' => '2ª Região - São Paulo/SP' }
      .merge(troca.transform_keys(&:to_s))
  end

  # #4021: a outra parte de um processo cível ou trabalhista, quando é uma empresa.
  OUTRA_PARTE = '11444777000161'.freeze

  # #4021: as garantias de processo. Na cível e na trabalhista, quem recebe é a outra parte; nas fiscais, o órgão.
  def judicial(modalidade, **troca)
    acao = { 'civel' => 'cobranca', 'trabalhista' => 'reclamacao_trabalhista', 'execucao_fiscal' => 'execucao_fiscal',
             'fiscal_antecipatoria' => 'antecipacao_de_garantia' }.fetch(modalidade)
    quem = %w[civel trabalhista].include?(modalidade) ? OUTRA_PARTE : ORGAO
    { 'modalidade' => modalidade, 'cnpj_da_empresa' => EMPRESA, 'documento_de_quem_pede' => quem, 'acao' => acao,
      'numero_do_documento' => '5001234-56.2026.4.03.6100', 'valor_da_garantia' => 20_000, 'inicio' => '2026-12-20',
      'tribunal' => '1ª Vara de Execuções Fiscais de São Paulo', 'cda' => '80.2.26.000123-45', 'tributo' => 'IPI',
      'auto_de_infracao' => '0815600-2026-00123' }.merge(troca.transform_keys(&:to_s))
  end

  def adiantamento(**troca)
    licitacao('modalidade' => 'adiantamento', 'numero_do_documento' => 'Contrato 045/2026', 'objeto' => 'Fornecimento de cadeiras',
              **troca.transform_keys(&:to_s))
  end

  # Uma cotação guardada, sem chamar a Akad.
  def cotacao_de_garantia(conversa, agente, garantia: {}, **troca)
    opcoes = [{ 'vezes' => 1, 'valor' => 250.0, 'total' => 250.0 }, { 'vezes' => 2, 'valor' => 125.0, 'total' => 250.0 }]
    dados = { 'id' => 100_001, 'identificador' => 'abc', 'numero' => MINUTA, 'operacao' => 'PROTECTOR_LICITANTE', 'preco' => 250.0,
              'valor_garantido' => 12_000.0, 'parcelas' => opcoes, 'pendente' => false, 'empresa' => 'CONSTRUTORA EXEMPLO LTDA',
              'garantia' => { 'modalidade' => 'licitante', 'numero_do_documento' => '012/2026', 'inicio' => '2026-12-20',
                              'fim' => '2027-06-20' }.merge(garantia.transform_keys(&:to_s)) }
    pessoais = { 'para_emitir' => Autonomia::Seguradoras::Akad::Recortes.para_emitir(akad_fixture('cotacao')),
                 'quem_pede' => 'MUNICIPIO DE VALE SERENO' }
    colunas = { chave_do_pedido: 'p-1', chave_da_garantia: 'g-1', expira_em: 10.days.from_now }.merge(troca.slice(:chave_da_garantia, :expira_em))
    Autonomia::Agents::CotacaoDeGarantia.create!(account: conversa.account, conversation: conversa, agent: agente, dados_pessoais: pessoais,
                                                 cotacao: dados.merge(troca.except(*colunas.keys).transform_keys(&:to_s)), **colunas)
  end

  # A minuta desta cotação já na conversa, há tempo de o cliente ter visto.
  def minuta_na_conversa(cotacao, **atributos)
    create(:message, account: cotacao.account, inbox: cotacao.conversation.inbox, conversation: cotacao.conversation, message_type: :outgoing,
                     sender: create(:agent_bot, account: cotacao.account), content: nil,
                     content_attributes: { 'autonomia_minuta_garantia' => cotacao.id }, created_at: 1.minute.ago, **atributos)
  end

  # O turno aberto pelo "sim" do cliente, depois de tudo o que já está na conversa.
  def turno_do_sim(conversa, agent_inbox: nil)
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: agent_inbox,
                                           origin_message_id: cliente_escreve(conversa, 'Pode emitir').id)
  end

  def cliente_escreve(conversa, texto)
    create(:message, account: conversa.account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming, sender: conversa.contact,
                     content: texto)
  end

  def aceite_da_garantia(**troca)
    { 'numero_da_minuta' => MINUTA, 'valor_garantido' => 12_000, 'parcelas' => 2, 'email' => 'cliente@exemplo.test', 'resumo_confirmado' => true }
      .merge(troca.transform_keys(&:to_s))
  end
end
