require 'rails_helper'

# #3273 (T14 correção 3): as falhas do convert que o cliente resolve, medidas na Justos em 29/11 (o e-mail de outro CPF;
# a versão FIPE que não confere com a placa, só na primeira vez no carro) e o prazo da proposta em curso. Só WebMock e
# fixtures anonimizadas (`JustosCotacaoAuto`); dados de contato e versões fictícios. Nenhum exemplo chama a Justos.
RSpec.describe Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil).reload }
  let(:agente) { agente_justos(account) }
  let(:ordem) { [] }
  let(:seguro_auto) { Autonomia::Agents::Tools::Native::SeguroAuto }
  let(:falhas) { seguro_auto::FalhasDoAuto }
  let(:convert_url) { "#{JustosCotacaoAuto::API}/brokers/quote/convert-formal-quote" }
  # A placa com duas versões FIPE com preço (a segunda é fictícia).
  let(:duas_versoes) do
    veiculo = justos_fixture('veiculo_placa')
    segunda = { 'fipe_code' => '000000-1', 'description' => 'Nissan - MARCH SV 1.6 16V Flex Fuel 5p', 'fipe_price' => 35_000 }
    veiculo.merge('fipes_info' => veiculo['fipes_info'] + [segunda])
  end

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    conversa.contact.update!(phone_number: '+5531988887777')
    stub_justos(ordem: ordem)
    stub_proposta_justos(ordem: ordem)
  end

  def turno
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
  end

  # Uma cotação (nova a cada pedido diferente); as requisições já feitas são zeradas para cada `a_request` contar só o
  # que vem depois.
  def cotar(**troca)
    Autonomia::Agents::Tools::Native::CotarSeguroAuto.new(agent: agente, params: pedido_completo_auto(**troca), delivery: turno).call
    ordem.clear
    WebMock::RequestRegistry.instance.reset!
    Autonomia::Agents::CotacaoDeAuto.order(:id).last
  end

  def propor(**troca)
    params = { 'plano' => 'completo', 'parcelas' => 1, 'email' => 'joana@exemplo.test', 'telefone' => nil,
               'inicio_vigencia' => nil, 'cliente_confirmou_resumo' => true }.merge(troca.transform_keys(&:to_s))
    described_class.new(agent: agente, params: params, delivery: turno).call
  end

  def convert_com(status, fixture)
    stub_request(:post, convert_url).to_return(status: status, body: file_fixture("justos/#{fixture}.json").read)
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  def nota(chave, **valores)
    I18n.t("autonomia.contratados.justos.notas.#{chave}", **valores)
  end

  describe 'e-mail de outro CPF na Justos (cpf_does_not_match)' do
    it 'recusa nova, a marca sai, o e-mail recusado sai da ficha e nenhuma nota' do
      cotacao = cotar
      convert_com(400, 'convert_email_de_outro_cpf')

      expect(propor).to eq(seguro_auto::FalhasDoConvert::TEXTO_EMAIL_DE_OUTRO_CPF)
      expect(cotacao.reload.proposta).to be_nil
      expect(cotacao.dados_pessoais).not_to have_key('email')
      expect(notas).to be_empty
    end

    it 'o e-mail guardado na ficha, diferente do recusado, continua' do
      cotacao = cotar
      cotacao.update!(dados_pessoais: cotacao.dados_pessoais.merge('email' => 'guardado@exemplo.test'))
      convert_com(400, 'convert_email_de_outro_cpf')

      expect(propor(email: 'recusado@exemplo.test')).to eq(seguro_auto::FalhasDoConvert::TEXTO_EMAIL_DE_OUTRO_CPF)
      expect(cotacao.reload.dados_pessoais['email']).to eq('guardado@exemplo.test')
    end

    it 'com outro e-mail: a chave muda e a proposta sai (nada de proposta_ja_gerada); a repetição sem e-mail é a mesma' do
      cotacao = cotar
      convert_com(400, 'convert_email_de_outro_cpf')
      propor

      stub_proposta_justos(ordem: ordem)
      saida = JSON.parse(propor(email: 'outro@exemplo.test'))

      expect(saida['link_do_app']).to eq('https://justos.app.link/exemplo')
      corpos = []
      expect(a_request(:post, convert_url).with { |requisicao| corpos << JSON.parse(requisicao.body) }).to have_been_made.twice
      expect(corpos.map { |corpo| corpo['email'] }).to eq(%w[joana@exemplo.test outro@exemplo.test])
      expect(cotacao.reload.dados_pessoais['email']).to eq('outro@exemplo.test')

      ordem.clear
      expect(JSON.parse(propor(email: nil))['link_do_app']).to eq('https://justos.app.link/exemplo')
      expect(ordem).to eq([])
    end
  end

  describe 'versão FIPE que não confere com a placa (vehicle_not_found)' do
    before { stub_justos(ordem: ordem, veiculo: duas_versoes) }

    it 'placa de duas versões, a primeira vez: recusa nova, a marca sai, sem nota; a cotação fica marcada' do
      cotacao = cotar(versao_fipe: 1)
      convert_com(404, 'convert_veiculo_nao_confere')

      expect(propor).to eq(seguro_auto::FalhasDoConvert::TEXTO_VERSAO_NAO_CONFERE)
      expect(cotacao.reload.proposta).to be_nil
      expect(cotacao.veiculo).to include('versoes' => 2, 'versao_nao_conferiu' => true)
      expect(notas).to be_empty
    end

    it 'a lista de versões de novo (versao_fipe null, sem PUT); a nova cotação com outra versão também não confere: recusada' do
      cotar(versao_fipe: 1)
      convert_com(404, 'convert_veiculo_nao_confere')
      propor

      ordem.clear
      cotar_sem_versao = Autonomia::Agents::Tools::Native::CotarSeguroAuto.new(agent: agente, params: pedido_completo_auto(versao_fipe: nil),
                                                                               delivery: turno)
      expect(JSON.parse(cotar_sem_versao.call)['versoes'].pluck('indice')).to eq([1, 2])
      expect(ordem).not_to include(:put, :quote)

      nova = cotar(versao_fipe: 2, manter_plano: 'completo')
      convert_com(404, 'convert_veiculo_nao_confere')

      expect(nova.veiculo['fipe_code']).to eq('000000-1')
      expect(propor).to eq(falhas::TEXTO_PROPOSTA_RECUSADA)
      expect(notas).to eq([nota('proposta_recusada', codigo: '404')])
    end

    it 'a mesma cotação de novo, sem cotar outra versão: proposta_recusada' do
      cotar(versao_fipe: 1)
      convert_com(404, 'convert_veiculo_nao_confere')

      expect(propor).to eq(seguro_auto::FalhasDoConvert::TEXTO_VERSAO_NAO_CONFERE)
      expect(propor).to eq(falhas::TEXTO_PROPOSTA_RECUSADA)
    end
  end

  it 'placa de uma versão só: o veículo que não confere segue proposta_recusada' do
    cotacao = cotar
    convert_com(404, 'convert_veiculo_nao_confere')

    expect(cotacao.veiculo['versoes']).to eq(1)
    expect(propor).to eq(falhas::TEXTO_PROPOSTA_RECUSADA)
    expect(cotacao.reload.veiculo).not_to have_key('versao_nao_conferiu')
  end

  it 'EM_CURSO de 90 s: enviando há 80 s está em andamento; há 91 s, incerta; nenhum converte' do
    cotacao = cotar
    marca = ->(atras) { cotacao.update!(proposta: { 'chave' => 'k', 'estado' => 'enviando', 'tentada_em' => atras.ago.iso8601 }) }

    expect(seguro_auto::PropostaNoMesmoCarro::EM_CURSO).to eq(90.seconds)
    marca.call(80.seconds)
    expect(propor).to eq(described_class::TEXTO_EM_ANDAMENTO)
    marca.call(91.seconds)
    expect(propor).to eq(falhas::TEXTO_PROPOSTA_INCERTA)
    expect(a_request(:post, convert_url)).not_to have_been_made
  end
end
