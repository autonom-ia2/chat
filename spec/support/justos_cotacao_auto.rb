# #3273 (T12): a Justos de mentira das specs da cotação de auto (a ferramenta e os gatilhos do `recusa_registro_spec`).
# Só WebMock e as fixtures anonimizadas de `spec/fixtures/files/justos/`; nenhum exemplo chama a Justos. Incluído à
# mão (`include JustosCotacaoAuto`) só onde se usa.
module JustosCotacaoAuto
  API = 'https://api.justos.com.br'.freeze
  TOKEN_URL = 'https://parceiro.exemplo.test/token'.freeze
  PDF_URL = 'https://pdf.exemplo.test/cotacao'.freeze
  QUOTE_ID = '00000000-0000-4000-8000-000000000001'.freeze
  PLACA = 'ABC1D23'.freeze
  CPF = '12345678909'.freeze
  PDF = "%PDF-1.7\n#{'conteudo ' * 10}".b.freeze

  # Os parâmetros de quem manda tudo de uma vez (exemplo 1 do HTML); o CPF tem dígito verificador válido.
  def pedido_completo_auto(**troca)
    { 'placa' => PLACA, 'cpf' => CPF, 'cep_pernoite' => '30110000', 'ja_tem_seguro' => false }.merge(troca.transform_keys(&:to_s))
  end

  # Um código de seguradora que a lista da fixture não tem (o 9999 tem: `insurers.json`).
  def seguradora_ausente
    justos_fixture('insurers').pluck('code').max + 1
  end

  def justos_fixture(nome)
    JSON.parse(file_fixture("justos/#{nome}.json").read)
  end

  # O ambiente da Justos e um cache de verdade (o Bearer fica guardado, como em produção).
  def no_ambiente_da_justos(&)
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    with_modified_env(JUSTOS_TOKEN_URL: TOKEN_URL, JUSTOS_PDF_COTACAO_URL: PDF_URL, JUSTOS_ISS: nil, JUSTOS_API_URL: nil, &)
  ensure
    Rails.cache = original
  end

  def agente_justos(account)
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                              config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
    acesso_justos(agente)
    agente
  end

  def acesso_justos(agente, comissao: nil)
    Autonomia::Agents::AcessoDaSeguradora.create!(account: agente.account, agent: agente, seguradora: 'justos',
                                                  login: 'corretora-teste', senha: '12345678000190', estado: 'ok',
                                                  comissao_percentual: comissao)
  end

  # Todas as rotas da cotação respondendo. `ordem` recebe o nome de cada chamada, na ordem em que saiu. Cada resposta
  # pode ser trocada (Hash = corpo JSON; Integer = só o status).
  def stub_justos(ordem: [], veiculo: justos_fixture('veiculo_placa'), pessoa: justos_fixture('pessoa_cpf'),
                  cotacao: justos_fixture('cotacao_v2'), pdf: 200)
    stub_token_do_parceiro(ordem)
    stub_rota(:post, "#{API}/brokers/auth/api-token", :login, ordem, { 'token' => 'bearer-teste' })
    stub_rota(:get, "#{API}/brokers/vehicle/plate/#{PLACA}", :placa, ordem, veiculo)
    stub_rota(:get, "#{API}/brokers/user/personal-information/#{CPF}", :cpf, ordem, pessoa)
    stub_rota(:get, "#{API}/brokers/insurer", :seguradoras, ordem, justos_fixture('insurers'))
    stub_rota(:post, "#{API}/brokers/quote", :quote, ordem, cotacao)
    stub_rota(:post, "#{API}/brokers/quote/#{QUOTE_ID}/pricing", :pricing, ordem, justos_fixture('pricing_completo'))
    stub_rota(:put, "#{API}/brokers/quote/#{QUOTE_ID}/coverages", :put, ordem, justos_fixture('put_coverages_annual'))
    stub_pdf_da_cotacao(ordem, pdf)
  end

  # #3273 (T14): o convert da proposta e o link do app. `convert`/`link`: Hash = corpo JSON; Integer = só o status.
  def stub_proposta_justos(ordem: [], convert: justos_fixture('convert_formal_quote'), link: justos_fixture('checkout_link'))
    stub_rota(:post, "#{API}/brokers/quote/convert-formal-quote", :propor, ordem, convert)
    stub_rota(:get, "#{API}/brokers/quote/#{QUOTE_ID}/checkout-link", :link, ordem, link)
  end

  def stub_rota(metodo, url, nome, ordem, resposta)
    stub_request(metodo, url).to_return do
      ordem << nome
      resposta.is_a?(Integer) ? { status: resposta, body: '' } : { status: 200, body: resposta.to_json }
    end
  end

  def stub_token_do_parceiro(ordem)
    stub_request(:get, TOKEN_URL).with(query: { 'iss' => 'hub2you' }).to_return do
      ordem << :token
      { status: 200, body: { 'token' => 'jwt-teste' }.to_json }
    end
  end

  def stub_pdf_da_cotacao(ordem, status)
    stub_request(:get, PDF_URL).with(query: { 'id' => QUOTE_ID }).to_return do
      ordem << :pdf
      { status: status, body: status == 200 ? PDF : '', headers: { 'Content-Type' => 'application/pdf' } }
    end
  end
end
