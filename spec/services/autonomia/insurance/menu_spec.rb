require 'rails_helper'

# #3719 PR 4 (decisão 8) — a pílula do item Cotação no menu segue a faixa da página: a oferta, os dias grátis, o último
# dia e a pausa; some com o OK, pagando e liberado.
RSpec.describe Autonomia::Insurance::Menu do
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account) }
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
  let(:config) { Autonomia::Insurance::Config }
  # Meio-dia em São Paulo (o fuso padrão da conta), para o dia do calendário não virar no meio do exemplo.
  let(:comeco) { Time.zone.parse('2026-12-01 15:00 UTC') }

  around { |example| with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { example.run } }

  before do
    marcar_corretora!(account)
    account.enable_features!('cotacao_oferta')
    preco = Autonomia::PrecosDosAgentes.de(chave).with(oferta_ligada: true)
    allow(Autonomia::PrecosDosAgentes).to receive(:de).and_call_original
    allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco)
  end

  def comecar_e_criar_o_agente
    travel_to(comeco) do
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: nil)
      Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'insurance_quote', status: :active, enabled: true)
    end
  end

  def pilula_em(dia)
    travel_to(dia) { described_class.para(account) }
  end

  it 'a conta com a oferta: os dias grátis da página de preços' do
    expect(described_class.para(account)).to eq('pilula' => 'oferta', 'dias' => 7)
  end

  it 'sem a ENV da Cotação, sem pílula' do
    with_modified_env(INSURANCE_QUOTING_ENABLED: 'false') { expect(described_class.para(account)).to be_nil }
  end

  it 'a Cotação de antes da oferta (marca sem plano): sem pílula' do
    account.disable_features!('cotacao_oferta')
    config.enable_for!(account)

    expect(described_class.para(account)).to be_nil
  end

  it 'começou e ainda não criou o agente: os dias estão guardados' do
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: nil)

    expect(described_class.para(account)).to eq('pilula' => 'gratis', 'dias' => 7)
  end

  it 'conta os dias, avisa o último e mostra a pausa, como a faixa' do
    comecar_e_criar_o_agente

    expect(pilula_em(comeco + 3.days)).to eq('pilula' => 'gratis', 'dias' => 4)
    expect(pilula_em(comeco + 7.days)).to eq('pilula' => 'ultimo_dia', 'dias' => nil)
    expect(pilula_em(comeco + 8.days)).to eq('pilula' => 'pausa', 'dias' => nil)
  end

  it 'com o OK, a pílula some nos dias grátis e depois deles' do
    comecar_e_criar_o_agente
    travel_to(comeco + 2.days) do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: Autonomia::Agents::Agent.last, user: admin)
      cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
    end

    expect(pilula_em(comeco + 7.days)).to be_nil
    expect(pilula_em(comeco + 20.days)).to be_nil
  end

  it 'a conta liberada pelo super admin não tem pílula' do
    comecar_e_criar_o_agente
    config.plano(account).update!(liberado: true)

    expect(pilula_em(comeco + 7.days)).to be_nil
  end

  it 'a Cotação suspensa pelo super admin fica "em pausa", com plano ou com a marca' do
    comecar_e_criar_o_agente
    config.bloquear!(account)

    expect(pilula_em(comeco + 2.days)).to eq('pilula' => 'pausa', 'dias' => nil)
  end
end
