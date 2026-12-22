require 'rails_helper'

# #4030 — `seguros_do_cliente` entra no catálogo só com a flag, na conta que tem a carteira, e só no agente da própria
# conta que fala com o cliente. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Tools::Native::SegurosDoCliente, :aggregate_failures do
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(described_class::FLAG) } }
  let(:agent) { criar_principal(account) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversa) { conversa_na(canal.inbox, source_id: '5511900000031') }
  let(:cpf) { '10020030088' }

  before do
    create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000111', numero_chave: 'EX000111', placa: 'ABC1D23')
  end

  def conversa_na(inbox, **vinculo)
    contato = create(:contact, account: account)
    create(:conversation, account: account, inbox: inbox, contact: contato,
                          contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox, **vinculo))
  end

  def catalogo(agente = agent)
    Autonomia::Agents::Tools::Registry.for_agent(agente.reload)
  end

  def consultar(conversation = conversa, **params)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: 1)
    JSON.parse(described_class.new(agent: agent, params: params.stringify_keys, delivery: delivery).call)
  end

  describe 'quem recebe' do
    it 'o agente da conta, com a flag, só lendo e sem registrar argumento' do
      expect(catalogo).to include(described_class)
      expect(described_class.escreve?).to be(false)
      expect(described_class.args_para_registro('cpf' => cpf)).to eq({})
    end

    it 'ninguém sem a flag ou sem a carteira de seguros' do
      account.disable_features!(described_class::FLAG)
      expect(catalogo).not_to include(described_class)

      account.enable_features!(described_class::FLAG)
      sem_a_carteira!(account)
      expect(catalogo).not_to include(described_class)
    end

    it 'fora: o interno e a Lia' do
      lia = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active, enabled: true,
                                             instruction: 'Atenda.')

      expect(catalogo(criar_ajudante(account))).not_to include(described_class)
      expect(lia.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
    end

    it 'no turno: o atendimento no WhatsApp oficial e o Testar; não o Copiloto nem os outros canais' do
      no_turno = lambda do |confia, conversation = nil|
        entrega = conversation && Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: 1)
        Autonomia::Agents::Answerer.new(agent: agent.reload, query: 'oi', trust_instruction: confia, delivery: entrega)
                                   .send(:enabled_agent_tools).map(&:slug)
      end

      expect(no_turno.call(true)).to include(described_class::SLUG)
      expect(no_turno.call(true, conversa)).to include(described_class::SLUG)
      expect(no_turno.call(false)).not_to include(described_class::SLUG)
      expect(no_turno.call(true, conversa_na(create(:inbox, account: account)))).not_to include(described_class::SLUG)
    end
  end

  describe 'a jornada' do
    it 'pede a confirmação, responde na hora quando bate e reconhece o número da próxima vez' do
      expect(consultar['situacao']).to eq('precisa_confirmar')

      resposta = consultar(cpf: '100.200.300-88', placa: 'ABC1D23')
      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['seguros'].pluck('numero_da_apolice')).to eq(['EX-000111'])
      expect(resposta.to_json).not_to include(cpf)

      expect(consultar['situacao']).to eq('seguros')
    end

    it 'cada caminho que não dá certo diz o que fazer, sem contar se existe seguro' do
      expect(consultar(cpf: '10020030000')['situacao']).to eq('cpf_invalido')
      expect(consultar(cpf: cpf)['situacao']).to eq('falta_dado')
      errado = consultar(cpf: cpf, placa: 'XYZ9A87')
      expect(errado['situacao']).to eq('nao_bateu')
      expect(consultar(cpf: '40050060007', placa: 'XYZ9A87')).to eq(errado)
      consultar(cpf: cpf, placa: 'XYZ9A87')
      expect(consultar(cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('muitas_tentativas')
    end

    it 'o cliente confirmado sem seguro atual vai para a equipe' do
      consultar(cpf: cpf, placa: 'ABC1D23')
      Carteira::Apolice.where(account_id: account.id).find_each { |apolice| apolice.update!(fim_vigencia: 2.years.ago.to_date) }

      expect(consultar['situacao']).to eq('sem_seguro')
    end

    it 'no Testar e fora do WhatsApp oficial não consulta nada' do
      expect(JSON.parse(described_class.new(agent: agent, params: {}).call)['situacao']).to eq('teste')

      no_site = conversa_na(create(:inbox, account: account))
      expect(consultar(no_site, cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('outro_canal')
      expect(Carteira::Confirmacao.count).to eq(0)
    end
  end
end
