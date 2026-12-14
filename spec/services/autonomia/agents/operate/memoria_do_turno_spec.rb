require 'rails_helper'

# #3713: quem volta numa conversa nova encontra o que ficou combinado na última ligação, no bloco "antes desta
# conversa", como resumo de ligação (nunca fato gravado nem "cliente informou", #3637); e a voz recebe a mesma memória.
RSpec.describe Autonomia::Agents::Operate::MemoriaDoTurno do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:contact) { create(:contact, account: account, name: 'Carla') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:anterior) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:bia) { criar_principal(account, nome: 'Bia', config: { 'with_knowledge' => false }) }
  let(:produto) { linha_da_memoria(id: 77, rotulo: 'produto', valor: 'higienização de 2 splits') }
  let(:resumo) { { 'estado' => 'pronto', 'quis' => 'Remarcar a visita', 'combinado' => 'Visita no sábado, dia 19, às 9h' } }

  def ligacao(conversa, ha_dias:, **atributos)
    quando = ha_dias.days.ago
    create(:call, { account: account, inbox: inbox, conversation: conversa, contact: conversa.contact, provider: :waha,
                    provider_call_id: SecureRandom.hex(6), direction: :incoming, status: 'completed', started_at: quando,
                    duration_seconds: 360, created_at: quando, meta: { 'agente_ia' => bia.id, 'resumo' => resumo } }.merge(atributos))
  end

  def ultima_linha_do_antes
    JSON.parse(described_class.blocos(conversation: conversation, agent: bia).antes.lines.last)
  end

  before { memoria_do_crm(leitura_da_memoria(antes: [produto])) }

  it 'a última ligação de outra conversa vai no "antes", depois dos fatos, como resumo de ligação e com o combinado' do
    ligacao(anterior, ha_dias: 2)

    blocos = described_class.blocos(conversation: conversation, agent: bia)

    expect(blocos.antes).to include('higienização de 2 splits')
    expect(ultima_linha_do_antes).to include('o_que' => 'Última ligação, em outra conversa', 'origem' => 'resumo de ligação', 'situacao' => 'vigente')
    expect(ultima_linha_do_antes['valor']).to eq('Ligação do cliente, atendida por você (6 min). O cliente quis: "Remarcar a visita". ' \
                                                 'Ficou combinado: "Visita no sábado, dia 19, às 9h".')
    expect(blocos.ids).to eq([77])
  end

  it 'a que ninguém atendeu não toma o lugar da que teve conversa; passada uma semana, vai como antigo' do
    ligacao(anterior, ha_dias: 10)
    ligacao(anterior, ha_dias: 1, status: 'no_answer', started_at: nil, duration_seconds: 0, meta: {})

    expect(ultima_linha_do_antes).to include('situacao' => 'antigo')
    expect(ultima_linha_do_antes['valor']).to include('Visita no sábado')
  end

  it 'fora da janela, a ligação desta conversa e a de outro contato não entram' do
    ligacao(anterior, ha_dias: 31)
    ligacao(conversation, ha_dias: 1)
    ligacao(create(:conversation, account: account, inbox: inbox), ha_dias: 1)

    expect(described_class.blocos(conversation: conversation, agent: bia).antes).not_to include('Última ligação')
  end

  it 'com a memória desligada (leitura vazia), nada entra, nem a ligação' do
    memoria_do_crm(Crm::Memoria::Leitor::Leitura.vazia)
    ligacao(anterior, ha_dias: 2)

    expect(described_class.blocos(conversation: conversation, agent: bia)).to be_vazio
    expect(Autonomia::Agents::Voz::Instrucao.memoria(bia, conversation)).to be_empty
  end

  # #3727: em peças, para o orçamento da voz tirar uma inteira de cada vez.
  it 'a voz recebe os mesmos blocos em peças: o que veio antes, os fatos e o estado com a regra' do
    memoria_do_crm(leitura_da_memoria(antes: [produto], agora_fatos: [linha_da_memoria(id: 5, rotulo: 'aparelhos', valor: '2 splits')]))
    blocos = described_class.blocos(conversation: conversation, agent: bia)

    expect(Autonomia::Agents::Voz::Instrucao.memoria(bia, conversation)).to eq([blocos.antes, blocos.fatos, blocos.sistema])
    expect(blocos.sistema).to include(Autonomia::Agents::PromptParts::Memoria::REGRA)
  end
end
