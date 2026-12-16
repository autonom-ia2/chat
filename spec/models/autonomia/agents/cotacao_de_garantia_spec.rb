require 'rails_helper'

RSpec.describe Autonomia::Agents::CotacaoDeGarantia do
  let(:account) { create(:account) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'custom') }
  let(:conversa) { create(:conversation, account: account) }

  before { enable_test_encryption! }

  def nova(**atributos)
    described_class.new({ account: account, conversation: conversa, agent: agente, chave_do_pedido: 'p', chave_da_garantia: 'g' }.merge(atributos))
  end

  it 'o que a emissão devolve à Akad sai cifrado no banco', :aggregate_failures do
    cotacao = nova(dados_pessoais: { 'para_emitir' => { 'segurado' => { 'email' => 'pessoa@exemplo.test' } } }).tap(&:save!)

    cru = ActiveRecord::Base.connection.select_value("SELECT dados_pessoais FROM autonomia_cotacoes_de_garantia WHERE id = #{cotacao.id}")
    expect(cru).not_to include('pessoa@exemplo.test')
    expect(described_class.find(cotacao.id).para_emitir.dig('segurado', 'email')).to eq('pessoa@exemplo.test')
  end

  it 'recusa dado pessoal sem cofre, conversa ou agente de outra conta e estado desconhecido', :aggregate_failures do
    expect(nova(conversation: create(:conversation))).not_to be_valid
    expect(nova(agent: Autonomia::Agents::Agent.create!(account: create(:account), name: 'Alheio', agent_type: 'custom'))).not_to be_valid
    expect(nova(emissao_estado: 'outro')).not_to be_valid
    expect(nova).to be_valid

    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    expect(nova(dados_pessoais: { 'nome' => 'x' })).not_to be_valid
  end

  it 'sem validade vale como vencida, e só parcela que a Akad ofereceu', :aggregate_failures do
    expect(nova(expira_em: nil)).to be_vencida
    expect(nova(expira_em: 1.day.from_now)).not_to be_vencida
    expect(nova(cotacao: { 'parcelas' => [{ 'vezes' => 1 }] }).parcela?(1)).to be(true)
    expect(nova(cotacao: { 'parcelas' => [{ 'vezes' => 1 }] }).parcela?(2)).to be(false)
  end
end
