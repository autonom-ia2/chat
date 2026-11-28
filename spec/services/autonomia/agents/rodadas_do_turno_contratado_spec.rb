require 'rails_helper'

# #3273 (R-P21): o contratado cujo modelo diz `rodadas` (o Seguro Auto Justos: 3) tem essas rodadas no turno, com uma
# escrita por turno (`Tools::UmaEscritaPorTurno`). Para todo o resto nada muda: a Bia segue com as rodadas das prontas,
# o agente comum com uma rodada e a Lia com a regra dela.
RSpec.describe Autonomia::Agents::RodadasDoTurno do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_insurance_enabled' => true }) }
  let(:tres_com_uma_escrita) do
    { max_rodadas: 3, max_segundos: Autonomia::FerramentasProntas::PRAZO_DAS_RODADAS, uma_escrita_por_turno: true }
  end

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', INSURANCE_QUOTING_ENABLED: 'true') { example.run } }

  def contratado(modelo, nome, **extras)
    marca = { 'modelo' => modelo, 'nome_agente' => nome, 'nome_corretora' => 'Corretora Exemplo',
              'sobre_corretora' => 'Corretora de seguros desde 2010.' }
    Autonomia::Agents::Agent.create!({ account: account, name: nome, agent_type: 'sdr', instruction: 'retrato',
                                       config: { 'contratado' => marca } }.merge(extras))
  end

  it 'contratado Justos: 3 rodadas e uma escrita por turno', :aggregate_failures do
    justos = contratado('seguro_auto_justos', 'Ana')

    expect(described_class.para(justos)).to eq(tres_com_uma_escrita)
    expect(Autonomia::Agents::Contratados.rodadas(justos)).to eq(tres_com_uma_escrita)
  end

  # Nada barra o ajudante no contratado (ele é `sdr`). Sem esta regra, o ajudante vinha antes e o turno do Justos
  # perdia a trava: a mesma escrita na Justos (PUT, convert) podia rodar várias vezes no turno.
  it 'Justos com ajudante ligado: as rodadas do ajudante, mas mantém uma escrita por turno', :aggregate_failures do
    account.update!(internal_attributes: account.internal_attributes.merge('autonomia_agents_fase2' => true))
    justos = contratado('seguro_auto_justos', 'Ana', status: :active, enabled: true)
    vincular(justos, criar_ajudante(account))
    comum = criar_principal(account, nome: 'Bot', agent_type: 'sdr')
    vincular(comum, criar_ajudante(account, nome: 'Outro ajudante'))

    expect(Autonomia::Agents::Ajudantes.rodadas(justos)).to eq(max_rodadas: 6, max_segundos: 900)
    expect(described_class.para(justos)).to eq(max_rodadas: 6, max_segundos: 900, uma_escrita_por_turno: true)
    expect(described_class.para(comum)).to eq(max_rodadas: 6, max_segundos: 900)
  end

  it 'Bia (com prontas) continua com as rodadas das prontas', :aggregate_failures do
    resolver_hosts_das_prontas
    ligar_consultas(account)
    bia = contratado('seguro_viagem_universal', 'Bia')
    pronta_ja_incluida('cep', conta: account, agente: bia)

    expect(Autonomia::Agents::Contratados.rodadas(bia)).to be_nil
    expect(described_class.para(bia)).to eq(Autonomia::FerramentasProntas.rodadas(bia))
    expect(described_class.para(bia)[:max_rodadas]).to eq(Autonomia::FerramentasProntas::RODADAS_POR_RESPOSTA)
  end

  it 'Bia sem pronta no turno segue com a regra de sempre (o modelo dela não diz rodadas)' do
    bia = contratado('seguro_viagem_universal', 'Bia')

    expect(described_class.para(bia)).to eq(max_rodadas: 1, max_segundos: nil)
  end

  it 'agente comum e Lia: mesmo retorno de antes', :aggregate_failures do
    comum = Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'sdr', instruction: 'Atenda.',
                                             config: { 'with_knowledge' => false })
    lia = Autonomia::Insurance::QuoteAgent::Builder.new(account: account, nome_agente: 'Lia', nome_corretora: 'X').call

    expect(Autonomia::Agents::Contratados.rodadas(comum)).to be_nil
    expect(Autonomia::Agents::Contratados.rodadas(lia)).to be_nil
    expect(described_class.para(comum)).to eq(max_rodadas: 1, max_segundos: nil)
    expect(described_class.para(lia)).to eq(Autonomia::Insurance::QuoteAgent::Builder.rodadas_do_turno(lia))
  end
end
