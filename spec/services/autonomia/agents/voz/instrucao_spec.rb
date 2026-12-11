require 'rails_helper'

# #3530 — o jeito de falar ao telefone. A voz troca o formato do texto (JSON) pelas fontes, então a regra de identidade
# do texto vem copiada no bloco de voz, e a agente não promete o que ninguém vai cumprir depois que a ligação acaba.
RSpec.describe Autonomia::Agents::Voz::Instrucao do
  let(:bloco) { described_class::BLOCO }

  it 'não se anuncia como IA e, perguntada direto, responde com honestidade' do
    expect(bloco).to include('NÃO se anuncie como "assistente virtual", "recepção virtual", "robô", "IA" ou "atendimento automático"')
    expect(bloco).to include('não finja ser humano')
    expect(bloco).to include('Se perguntarem DIRETO se você é uma IA/atendimento automático, responda com honestidade')
  end

  it 'não promete mandar nada depois da ligação nem ligar de volta' do
    expect(bloco).not_to include('mande depois da ligação')
    expect(bloco).to include('Nunca prometa mandar nada depois que a ligação acabar.')
    expect(bloco).to include('Nunca prometa ligar de volta')
  end

  describe '.partes (#3713)' do
    let(:account) { conta_da_fase2 }
    let(:conversation) { create(:conversation, account: account, contact: create(:contact, account: account, name: 'Carla')) }
    let(:bia) { criar_principal(account, nome: 'Bia', config: { 'with_knowledge' => false }) }
    let(:pedido) { linha_da_memoria(id: 9, rotulo: 'Pedido encerrado', valor: 'Higienização de 2 splits, R$ 360 no total') }

    before { memoria_do_crm(leitura_da_memoria(antes: [pedido])) }

    it 'a memória do CRM vai no contexto, para a voz e para o backend, e sai junto com ele no corte do Live' do
      partes = described_class.partes(agent: bia, conversation: conversation)

      expect(partes[:contexto]).to include('O QUE O CLIENTE JÁ CONTOU ANTES DESTA CONVERSA', 'R$ 360 no total')
      expect(described_class.do_apoio(described_class.juntar(partes))).to include('R$ 360 no total')

      cortadas = partes.merge(mensagens: [])
      expect(Autonomia::Agents::Voz::CabeNoLive.cortar!(cortadas, 1)).to eq(:contexto)
      expect(described_class.juntar(cortadas)).not_to include('R$ 360')
      expect(described_class.juntar(cortadas)).to include(Autonomia::Agents::Voz::CabeNoLive::AVISO)
    end
  end
end
