require 'rails_helper'

# #3273 (T12 correção 1): as falhas da Justos DEPOIS da cotação aberta, no Seguro Auto Justos: o preço em paralelo
# (401 num futuro, o personalizado recusado), o 4xx fora do `POST /brokers/quote` e a validade da cotação. Só WebMock
# (`JustosCotacaoAuto`).
RSpec.describe Autonomia::Agents::Tools::Native::CotarSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:delivery) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:falhas) { Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto }
  let(:recusa) { Autonomia::Agents::Tools::Recusa }
  let(:pricing_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/pricing" }
  let(:put_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/coverages" }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    allow(recusa).to receive(:registrar).and_call_original
  end

  def cotar(argumentos = pedido_completo_auto)
    described_class.new(agent: agente, params: argumentos, delivery: delivery).call
  end

  def cotacao_com(**troca)
    justos_fixture('cotacao_v2').merge(troca.transform_keys(&:to_s))
  end

  describe 'preços em paralelo (R-P22)' do
    it '401 num futuro de preço: indisponível, sem marcar o acesso como recusado e sem login de novo' do
      stub_justos(ordem: ordem)
      stub_request(:post, pricing_url).to_return(status: 401)

      expect(cotar).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(agente.acesso_da_seguradora.reload.estado).to eq('ok')
      expect(ordem.count(:login)).to eq(1)
      expect(recusa).to have_received(:registrar).with('indisponivel', hash_including(slug: 'cotar_seguro_auto'))
      expect(recusa).not_to have_received(:registrar).with('acesso_recusado', anything)
      expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(0)
    end

    it '4xx no preço do personalizado: os prontos seguem, o PDF é de um pronto e o modelo é avisado' do
      stub_justos(ordem: ordem)
      stub_request(:post, pricing_url)
        .with { |requisicao| JSON.parse(requisicao.body).dig('coverages_selected', 'backup-car') == 'backup-car-30days' }
        .to_return(status: 422, body: { 'message' => 'combinação inválida' }.to_json)

      saida = JSON.parse(cotar(pedido_completo_auto(coberturas: { 'carro_reserva' => '30' })))

      cotacao = Autonomia::Agents::CotacaoDeAuto.sole
      expect(saida['planos'].pluck('plano')).to eq(%w[roubo_e_furto terceiros completo])
      expect(saida).to include('plano_do_pdf' => 'completo', 'pdf_vai_junto' => true,
                               'personalizado' => Autonomia::Agents::Tools::Native::SeguroAuto::ResumoDaCotacaoAuto::AVISO_PERSONALIZADO)
      expect(cotacao.plano('personalizado')).to be_nil
      expect(cotacao.condicoes['personalizado_recusado']).to be(true)
      expect(saida.to_json).not_to include('combinação inválida')
    end

    it 'sem personalizado pedido: nenhum aviso de personalizado' do
      stub_justos

      expect(JSON.parse(cotar)).not_to have_key('personalizado')
    end
  end

  describe '4xx fora da cotação: indisponível, nunca "peça o dado ao cliente"' do
    it '4xx no preço de um plano pronto (obrigatório)' do
      stub_justos
      stub_request(:post, pricing_url).to_return(status: 422, body: { 'message' => 'CPF inválido' }.to_json)

      texto = cotar

      expect(texto).to eq(falhas::TEXTO_INDISPONIVEL)
      expect(texto).not_to include('CPF inválido', 'peça só esse dado')
      expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(0)
    end

    it '4xx no PUT anual do plano' do
      stub_justos
      stub_request(:put, put_url).to_return(status: 422, body: { 'message' => 'plano inválido' }.to_json)

      expect(cotar).to eq(falhas::TEXTO_INDISPONIVEL)
    end
  end

  describe 'validade da cotação (expira_em)' do
    it 'só a data: vale até o fim desse dia no fuso da conta' do
      stub_justos(cotacao: cotacao_com(expiration_date: '2026-12-29'))

      cotar

      fim = Crm::Timezone::Resolver.new(account: account).zone_or_default.local(2026, 12, 29).end_of_day
      expect(Autonomia::Agents::CotacaoDeAuto.sole.expira_em).to be_within(1.second).of(fim)
    end

    it 'com hora (ISO 8601): a hora da Justos' do
      stub_justos

      cotar

      expect(Autonomia::Agents::CotacaoDeAuto.sole.expira_em).to eq(Time.iso8601('2026-12-29T02:59:59.999Z'))
    end

    [nil, 'amanhã', '29/12/2026', '2026-11-28T10:00:00Z', '2026-11-28'].each do |validade|
      it "ausente, ilegível ou vencida (#{validade.inspect}): indisponível antes dos preços, nada gravado, log só com ids" do
        stub_justos(ordem: ordem, cotacao: cotacao_com(expiration_date: validade))
        allow(Rails.logger).to receive(:warn).and_call_original

        expect(cotar).to eq(falhas::TEXTO_INDISPONIVEL)
        expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(0)
        expect(ordem).not_to include(:pricing, :put)
        expect(Rails.logger).to have_received(:warn).with(a_string_including('expiracao_ilegivel', "conv=#{conversa.id}"))
        expect(Rails.logger).not_to have_received(:warn).with(a_string_including(JustosCotacaoAuto::CPF))
        expect(recusa).to have_received(:registrar).with('indisponivel', hash_including(slug: 'cotar_seguro_auto'))
      end
    end
  end
end
