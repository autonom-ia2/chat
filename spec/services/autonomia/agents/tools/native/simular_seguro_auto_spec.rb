require 'rails_helper'

# #3273 (T13): a simulação sobre um plano da última cotação do Seguro Auto Justos. Só WebMock e as fixtures anonimizadas
# (`JustosCotacaoAuto`): a cotação de partida sai do próprio `cotar_seguro_auto`, num turno anterior. Nenhum exemplo
# chama a Justos nem IA paga.
RSpec.describe Autonomia::Agents::Tools::Native::SimularSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:turno) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:leitura) { Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto }
  let(:pricing_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/pricing" }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    stub_justos(ordem: ordem)
  end

  # A cotação de partida (o Completo gravado, com o PDF), num turno próprio; a ordem das chamadas recomeça.
  def primeira_cotacao
    Autonomia::Agents::Tools::Native::CotarSeguroAuto
      .new(agent: agente, params: pedido_completo_auto, delivery: Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil))
      .call
    ordem.clear
    Autonomia::Agents::CotacaoDeAuto.sole
  end

  def simular(plano_base = 'completo', **coberturas)
    described_class.new(agent: agente, params: { 'plano_base' => plano_base, 'coberturas' => coberturas.transform_keys(&:to_s) },
                        delivery: turno).call
  end

  def selecoes_precificadas
    selecoes = []
    expect(a_request(:post, pricing_url).with { |requisicao| selecoes << JSON.parse(requisicao.body)['coverages_selected'] })
      .to have_been_made.at_least_once
    selecoes
  end

  # O anual com outro total (R$ 3.600,00 em 2 a 10x; R$ 3.240,00 à vista), para provar de onde vem o preço.
  def pricing_de_3600
    parcelas = (1..10).map do |meses|
      total = meses == 1 ? 3240.0 : 3600.0
      { 'months' => meses, 'amount' => (total / meses).round(3), 'total_amount' => total, 'commission_amount' => 99.0 }
    end
    justos_fixture('pricing_completo').merge('annual' => { 'total' => 3600.0, 'installments' => parcelas })
  end

  it 'escreve? falso: só lê na Justos e roda mais de uma vez no turno (R-P21)' do
    expect(described_class.escreve?).to be(false)
  end

  it 'carro reserva 30 dias no Completo: só o pricing, sem cotação nova, sem PUT nem PDF (exemplo 5)' do
    cotacao = primeira_cotacao

    saida = JSON.parse(simular(carro_reserva: '30'))

    expect(ordem).to eq(%i[pricing])
    expect(selecoes_precificadas.last).to include('backup-car' => 'backup-car-30days')
    expect(saida).to include('plano' => 'ajuste_1', 'nome' => 'Completo ajustado', 'ajustes' => [])
    expect(saida['coberturas']).to include('Carro reserva de 30 dias')
    expect(turno.cartoes).to be_empty
    expect(cotacao.reload.gravado).to include('chave' => 'completo', 'gravacao' => 1)
  end

  it 'preço é o do pricing anual da simulação (R2), sem comissão no retorno' do
    primeira_cotacao
    stub_request(:post, pricing_url).to_return(status: 200, body: pricing_de_3600.to_json)

    saida = simular(carro_reserva: '30')

    expect(JSON.parse(saida)).to include('preco_anual' => 'R$ 3.600,00', 'a_vista' => 'R$ 3.240,00')
    expect(saida).not_to include('commission')
    expect(saida).not_to include(JustosCotacaoAuto::CPF, JustosCotacaoAuto::PLACA)
  end

  it 'duas simulações no mesmo turno rodam e ficam guardadas como ajuste_1 e ajuste_2' do
    cotacao = primeira_cotacao

    primeira = JSON.parse(simular(carro_reserva: '30'))
    segunda = JSON.parse(simular(colisao: 'majorada'))

    expect(ordem).to eq(%i[pricing pricing])
    expect([primeira['plano'], segunda['plano']]).to eq(%w[ajuste_1 ajuste_2])
    expect(cotacao.reload.planos.pluck('chave')).to eq(%w[roubo_e_furto terceiros completo ajuste_1 ajuste_2])
  end

  it 'simulação repetida ou igual à base: devolve o plano que já existe, sem pricing nem ajuste novo (T13 correção 1)' do
    cotacao = primeira_cotacao
    simular(carro_reserva: '30')
    ordem.clear

    repetida = JSON.parse(simular(carro_reserva: '30'))
    igual_a_base = JSON.parse(simular('ajuste_1'))

    expect(ordem).to eq([])
    expect([repetida['plano'], igual_a_base['plano']]).to eq(%w[ajuste_1 ajuste_1])
    expect(cotacao.reload.planos.pluck('chave')).to eq(%w[roubo_e_furto terceiros completo ajuste_1])
  end

  it 'ajuste guardado com a seleção, o preço anual e os ajustes; o plano gravado e o PDF não mudam' do
    cotacao = primeira_cotacao
    pdf = cotacao.pdf

    saida = JSON.parse(simular(carro_reserva: '60'))

    ajuste = cotacao.reload.plano('ajuste_1')
    expect(ajuste['selecao']).to include('backup-car' => 'backup-car-30days', 'colisao-e-desastres-naturais' => 'franquia-5')
    expect(ajuste['precos']).to include('total' => '3454.08', 'max_parcelas' => 10)
    expect(ajuste['ajustes']).to eq([{ 'cobertura' => 'carro_reserva', 'pedido' => '60', 'usado' => 'Carro reserva de 30 dias' }])
    expect(saida['ajustes']).to eq(ajuste['ajustes'])
    expect(cotacao.gravado).to include('chave' => 'completo', 'gravacao' => 1)
    expect(cotacao.pdf).to eq(pdf)
  end

  # #3287: 15 dias não existe; o preço sai com 7 (o que o Completo já tem) e os 21 vão como opcao_acima na saída,
  # para o agente perguntar, sem chamar a Justos.
  it 'carro reserva de 15 dias no Completo: devolve o Completo com o ajuste e a opcao_acima' do
    primeira_cotacao

    saida = JSON.parse(simular(carro_reserva: '15'))

    expect(saida['plano']).to eq('completo')
    expect(saida['ajustes']).to eq([{ 'cobertura' => 'carro_reserva', 'pedido' => '15', 'usado' => 'Carro reserva de 7 dias',
                                      'opcao_acima' => 'Carro reserva de 21 dias' }])
    expect(ordem).to eq([])
  end

  it 'simulação sobre um ajuste parte da seleção dele' do
    primeira_cotacao
    simular(carro_reserva: '30')

    simular('ajuste_1', vidros: false)

    expect(selecoes_precificadas.last).to include('backup-car' => 'backup-car-30days')
    expect(selecoes_precificadas.last).not_to have_key('assistencia-vidros')
  end

  it 'a Justos recusa a combinação (4xx no preço): nada guardado e o modelo lê o aviso, sem recusa' do
    cotacao = primeira_cotacao
    stub_request(:post, pricing_url).to_return(status: 422, body: { 'message' => 'combinação inválida' }.to_json)
    allow(Autonomia::Agents::Tools::Recusa).to receive(:registrar).and_call_original
    allow(Rails.logger).to receive(:info).and_call_original

    saida = JSON.parse(simular(carro_reserva: '30'))

    expect(saida).to eq('aviso' => described_class::TEXTO_SEM_COMBINACAO)
    expect(cotacao.reload.planos.pluck('chave')).to eq(%w[roubo_e_furto terceiros completo])
    expect(Autonomia::Agents::Tools::Recusa).not_to have_received(:registrar)
    expect(Rails.logger).to have_received(:info)
      .with("[autonomia][seguro_auto] simulacao_sem_combinacao conv=#{conversa.id} cotacao=#{cotacao.id}")
  end

  it 'Justos fora no preço: indisponível pelas falhas do auto, nada guardado' do
    cotacao = primeira_cotacao
    stub_request(:post, pricing_url).to_return(status: 500)

    expect(simular(carro_reserva: '30')).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::TEXTO_INDISPONIVEL)
    expect(cotacao.reload.planos.size).to eq(3)
  end

  describe 'recusas (nada vai à Justos)' do
    it 'sem cotação deste agente na conversa: sem_cotacao_auto' do
      expect(simular(carro_reserva: '30')).to eq(leitura::TEXTO_SEM_COTACAO)
      expect(ordem).to eq([])
    end

    it 'cotação vencida: cotacao_auto_vencida' do
      primeira_cotacao
      travel_to Time.utc(2026, 12, 30, 12, 0, 0)

      expect(simular(carro_reserva: '30')).to eq(leitura::TEXTO_VENCIDA)
      expect(ordem).to eq([])
    end

    it 'plano_base que a cotação não tem: plano_auto_inexistente com as chaves' do
      primeira_cotacao

      saida = JSON.parse(simular('ajuste_9', carro_reserva: '30'))

      expect(saida).to include('faltando' => ['plano_base'], 'planos' => %w[roubo_e_furto terceiros completo])
      expect(ordem).to eq([])
    end
  end
end
