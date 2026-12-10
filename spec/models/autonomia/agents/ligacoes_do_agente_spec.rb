require 'rails_helper'

# #3530 — as ligações de voz do agente: `config['calls']`, a gaveta "Ligações" da página do agente.
RSpec.describe Autonomia::Agents::LigacoesDoAgente do
  let(:account) { conta_da_fase2 }
  let(:agent) { criar_principal(account, config: { 'with_knowledge' => false, 'handoff_strategy' => 'none' }) }

  def gravar(calls)
    agent.update!(config: agent.config.merge('calls' => calls))
    agent.reload
  end

  it 'grava a regra e devolve completa, com o padrão no que falta' do
    gravar('inbound' => true, 'answer' => { 'business_hours' => 'now' })

    expect(agent.ligacoes).to eq(
      'inbound' => true, 'outbound' => false, 'escreve_depois' => false, 'greeting' => '',
      'answer' => { 'business_hours' => 'now', 'outside' => 'now', 'rings' => 4 }
    )
    expect(agent.config['handoff_strategy']).to eq('none')
  end

  it 'tira chave estranha e os espaços sobrando da saudação' do
    gravar('inbound' => true, 'voz' => 'x', 'greeting' => '  Oi!   Aqui é a Bia.  ',
           'answer' => { 'business_hours' => 'after_rings', 'rings' => 6, 'x' => 1 })

    expect(agent.config['calls']).to eq('inbound' => true, 'greeting' => 'Oi! Aqui é a Bia.',
                                        'answer' => { 'business_hours' => 'after_rings', 'rings' => 6 })
  end

  it 'recusa toques fora de 2 a 8, opção desconhecida e valor que não é sim ou não' do
    [{ 'answer' => { 'rings' => 9 } }, { 'answer' => { 'rings' => 1 } }, { 'answer' => { 'rings' => 4.5 } },
     { 'answer' => { 'outside' => 'after_rings' } }, { 'answer' => { 'business_hours' => 'sempre' } },
     { 'inbound' => 'sim' }, { 'escreve_depois' => 'sim' }, 'ligado'].each do |calls|
      agent.reload
      agent.config = agent.config.merge('calls' => calls)

      expect(agent).not_to be_valid
      expect(agent.errors[:base]).to include(I18n.t('autonomia.agents.ligacoes.invalido'))
    end
  end

  it 'escreve depois da ligação só quando o dono liga (#3606 C1): desligado por padrão' do
    gravar('inbound' => true)
    expect(agent.ligacoes['escreve_depois']).to be(false)

    gravar('inbound' => true, 'escreve_depois' => true)
    expect(agent.ligacoes['escreve_depois']).to be(true)
  end

  it 'recusa saudação longa demais' do
    agent.config = agent.config.merge('calls' => { 'greeting' => 'a' * 301 })

    expect(agent).not_to be_valid
    expect(agent.errors[:base]).to include(I18n.t('autonomia.agents.ligacoes.saudacao_longa', maximo: 300))
  end

  it 'não confere as ligações quando salva outra coisa' do
    agent.update_columns(config: agent.config.merge('calls' => { 'answer' => { 'rings' => 99 } })) # rubocop:disable Rails/SkipsModelValidations

    expect { agent.reload.update!(config: agent.config.merge('handoff_strategy' => 'team')) }.not_to raise_error
  end

  it 'lê a regra gravada torta (answer que não é um objeto) com o padrão, sem quebrar a página' do
    torta = agent.config.merge('calls' => { 'inbound' => true, 'answer' => 'now' })
    agent.update_columns(config: torta) # rubocop:disable Rails/SkipsModelValidations

    expect(agent.reload.ligacoes['answer']).to eq(described_class::PADRAO['answer'])
  end

  it 'é nil quando o agente nunca ativou ligações' do
    expect(agent.ligacoes).to be_nil
  end
end
