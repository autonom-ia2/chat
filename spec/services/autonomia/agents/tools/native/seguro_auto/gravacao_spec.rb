require 'rails_helper'

# #3273 (T11): a gravação anual de um plano na Justos e o PDF da cotação logo depois. Só WebMock, a fixture anonimizada do
# PUT e um PDF fictício: nenhum exemplo chama a Justos.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao do
  let(:api) { 'https://api.justos.com.br' }
  let(:token_url) { 'https://parceiro.exemplo.test/token' }
  let(:pdf_url) { 'https://pdf.exemplo.test/cotacao' }
  let(:quote_id) { '00000000-0000-4000-8000-000000000001' }
  let(:coverages_url) { "#{api}/brokers/quote/#{quote_id}/coverages" }
  let(:pdf) { "%PDF-1.7\n#{'conteudo ' * 10}".b }
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, inbox: create(:inbox, account: account)) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Justos', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => 'seguro_auto_justos' } })
  end
  let(:selecao_completo) { { 'roubo-e-furto' => 'theft-total-loss', 'colisao-e-desastres-naturais' => 'franquia-10' } }
  let(:selecao_roubo) { { 'roubo-e-furto' => 'theft-total-loss' } }
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeAuto.create!(
      account: account, conversation: conversation, agent: agent, quote_id: quote_id, chave_do_pedido: 'chave-teste',
      planos: [{ 'chave' => 'completo', 'nome' => 'Completo', 'selecao' => selecao_completo },
               { 'chave' => 'roubo_e_furto', 'nome' => 'Roubo e Furto', 'selecao' => selecao_roubo }]
    )
  end
  let(:cliente) { Autonomia::Seguradoras::Justos::Cliente.new(broker_id: 'corretora-teste', cnpj: '12.345.678/0001-90') }
  let(:ordem) { [] }

  around do |exemplo|
    with_modified_env(JUSTOS_TOKEN_URL: token_url, JUSTOS_PDF_COTACAO_URL: pdf_url, JUSTOS_ISS: nil, JUSTOS_API_URL: nil) do
      exemplo.run
    end
  end

  before do
    stub_request(:get, token_url).with(query: { 'iss' => 'hub2you' }).to_return(status: 200, body: { 'token' => 'jwt-teste' }.to_json)
    stub_request(:post, "#{api}/brokers/auth/api-token").to_return(status: 200, body: { 'token' => 'bearer-teste' }.to_json)
  end

  def stub_put(selecao)
    stub_request(:put, coverages_url).with(body: { 'coverages_selected' => selecao, 'policy_type' => 'annual' })
                                     .to_return do
      ordem << :put
      { status: 200, body: file_fixture('justos/put_coverages_annual.json').read }
    end
  end

  def stub_pdf(**resposta)
    stub_request(:get, pdf_url).with(query: { 'id' => quote_id }).to_return do
      ordem << :pdf
      { status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' } }.merge(resposta)
    end
  end

  def gravar(chave_do_plano: 'completo', com_pdf: true, registro: cotacao)
    described_class.gravar!(cliente: cliente, cotacao: registro, chave_do_plano: chave_do_plano, com_pdf: com_pdf)
  end

  it 'PUT sempre com policy_type annual antes do PDF' do
    put = stub_put(selecao_completo)
    stub_pdf

    resultado = gravar

    expect(put).to have_been_requested.once
    expect(ordem).to eq(%i[put pdf])
    expect(resultado).to include(gravado: true, pdf: true)
  end

  it 'gravacao sobe a cada PUT, e o PDF guardado aponta a gravação dele' do
    stub_put(selecao_completo)
    stub_put(selecao_roubo)
    stub_pdf

    primeira = gravar[:cotacao]
    segunda = gravar(chave_do_plano: 'roubo_e_furto')[:cotacao]

    expect(primeira.gravado['gravacao']).to eq(1)
    expect(segunda.gravado).to include('chave' => 'roubo_e_furto', 'selecao' => selecao_roubo, 'gravacao' => 2)
    expect(segunda.pdf['gravacao']).to eq(2)
    expect(cotacao.reload.gravado['gravacao']).to eq(2)
  end

  it 'PDF guardado é o do plano recém-gravado: os bytes do GET depois do PUT, com a finalidade da entrega' do
    stub_put(selecao_roubo)
    stub_pdf

    gravada = gravar(chave_do_plano: 'roubo_e_furto')[:cotacao]
    blob = ActiveStorage::Blob.find(gravada.pdf['blob_id'])

    expect(gravada.gravado['chave']).to eq('roubo_e_furto')
    expect(blob.download).to eq(pdf)
    expect(blob.content_type).to eq('application/pdf')
    expect(blob.filename.to_s).to eq('cotacao-seguro-auto.pdf')
    expect(blob.metadata).to include('autonomia_finalidade' => 'cotacao_auto_do_turno')
    expect(blob.metadata).not_to have_key('autonomia_tool_run_id')
  end

  it 'PDF falhou: pdf false e gravado true; o pdf guardado não muda e o log leva só ids e o código' do
    stub_put(selecao_completo)
    stub_pdf(status: 500, body: 'erro')
    avisos = []
    allow(Rails.logger).to receive(:warn) { |linha| avisos << linha }

    resultado = gravar

    expect(resultado).to include(gravado: true, pdf: false)
    expect(resultado[:cotacao].gravado['gravacao']).to eq(1)
    expect(cotacao.reload.pdf).to eq({})
    linha = avisos.find { |texto| texto.include?('pdf_nao_saiu') }
    expect(linha).to include("cotacao=#{cotacao.id}", 'codigo=indisponivel')
    expect(linha).not_to include(quote_id)
  end

  it 'erro no PUT sobe, nada é gravado e o PDF não é pedido' do
    stub_request(:put, coverages_url).to_return(status: 422, body: { 'message' => 'cobertura inválida' }.to_json)
    pdf_pedido = stub_pdf

    expect { gravar }.to raise_error(Autonomia::Seguradoras::Justos::Cliente::Erro) { |erro| expect(erro.codigo).to eq('pedido_invalido') }
    expect(cotacao.reload.gravado).to eq({})
    expect(pdf_pedido).not_to have_been_requested
  end

  it 'sem PDF (antes do convert): só o PUT anual' do
    stub_put(selecao_completo)
    pdf_pedido = stub_pdf

    expect(gravar(com_pdf: false)).to include(gravado: true, pdf: false)
    expect(pdf_pedido).not_to have_been_requested
  end

  it 'trava uma cópia lida do banco: a cotação suja de quem chama não levanta e não é a devolvida' do
    stub_put(selecao_completo)
    stub_pdf
    suja = cotacao.tap { |registro| registro.expira_em = 1.hour.from_now }

    resultado = gravar(registro: suja)

    expect(resultado[:cotacao]).not_to equal(suja)
    expect(resultado[:cotacao].id).to eq(suja.id)
  end

  it 'dentro do lock da mesma linha (a proposta): reentrante' do
    stub_put(selecao_completo)

    resultado = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id).with_lock { gravar(com_pdf: false) }

    expect(resultado[:cotacao].gravado['gravacao']).to eq(1)
  end

  it 'plano que não existe na cotação é erro de programação, sem chamar a Justos' do
    expect { gravar(chave_do_plano: 'ajuste_9') }.to raise_error(ArgumentError)
    expect(a_request(:put, coverages_url)).not_to have_been_made
  end
end
