require 'rails_helper'

# #3824 PR 2: `consultar_historico` entra no catálogo do agente que fala com o cliente por texto, só com a Fase 2 e a
# flag `memoria_sob_demanda`. A flag desligada deixa o turno como antes. Quem acha é `HistoricoDoCliente` (PR 1).
RSpec.describe Autonomia::Agents::Tools::Native::ConsultarHistorico do
  let(:account) { conta_da_fase2.tap { |conta| conta.enable_features!(described_class::FLAG) } }
  let(:agent) { criar_principal(account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          contact_inbox: create(:contact_inbox, contact: contact, inbox: inbox))
  end
  let(:delivery) { Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: 1) }

  def catalogo(agente = agent)
    Autonomia::Agents::Tools::Registry.for_agent(agente.reload)
  end

  def lia
    Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active,
                                     enabled: true, instruction: 'Atenda.')
  end

  def contratado
    marca = { 'modelo' => 'seguro_auto_justos', 'nome_agente' => 'Ana', 'nome_corretora' => 'Corretora Exemplo',
              'sobre_corretora' => 'Corretora de seguros desde 2010.' }
    Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'sdr', instruction: 'retrato',
                                     status: :active, enabled: true, config: { 'contratado' => marca })
  end

  describe 'quem recebe' do
    it 'o principal, com a Fase 2 e a flag, e só lendo' do
      expect(catalogo).to include(described_class)
      expect(described_class.escreve?).to be(false)
      expect(described_class.args_registraveis).to be_empty
    end

    it 'sem a flag ou sem a Fase 2: ninguém, e as nativas ficam as de antes', :aggregate_failures do
      account.disable_features!(described_class::FLAG)
      expect(catalogo).not_to include(described_class)
      expect(agent.reload.ferramentas_nativas).to eq(
        Autonomia::Agents::Tools::Native::CartaoDaPagina.com_cartoes(
          agent, Autonomia::Agents::Tools::Native::Agenda.com_agenda(agent, agent.ferramentas_da_base)
        )
      )

      account.enable_features!(described_class::FLAG)
      Autonomia::Agents::Fase2.desligar!(account)
      expect(catalogo).not_to include(described_class)
    end

    it 'o contratado também, por cima das do modelo', :aggregate_failures do
      with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', INSURANCE_QUOTING_ENABLED: 'true') do
        account.update!(internal_attributes: account.internal_attributes.merge('autonomia_insurance_enabled' => true))
        ana = contratado
        do_modelo = Autonomia::Agents::Contratados.ferramentas(ana)
        expect(do_modelo).to be_present
        expect(ana.ferramentas_nativas).to include(*do_modelo, described_class::SLUG)
      end
    end

    it 'o agente com uma ferramenta própria de mesmo slug fica com a dele' do
      # Gravada antes de o slug virar reservado (`Tool#slug_reservado` recusa agora): a do dono ganha.
      propria = Autonomia::Agents::Tool.create!(account: account, agent: agent, name: 'Histórico do CRM', slug: 'historico_crm',
                                                endpoint_url: 'https://adapters.example.com/historico', param_schema: [])
      propria.update_column(:slug, described_class::SLUG) # rubocop:disable Rails/SkipsModelValidations
      expect(agent.reload.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
    end

    it 'a Lia também (PR 2b), por cima da lista do deploy' do
      expect(lia.ferramentas_nativas.to_a).to include(described_class::SLUG)
    end

    it 'fora: o interno (e com ele o ajudante e o Copiloto antigo) e o Guia', :aggregate_failures do
      expect(criar_ajudante(account).ferramentas_nativas.to_a).not_to include(described_class::SLUG)
      expect(criar_copiloto(account).ferramentas_nativas.to_a).not_to include(described_class::SLUG)
      guia = criar_principal(account, nome: 'Guia', config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY })
      expect(guia.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
    end

    it 'o ajudante não a herda do principal pelo vínculo' do
      ajudante = criar_ajudante(account)
      vinculo = vincular(agent, ajudante)
      expect(vinculo.tools.map(&:slug)).not_to include(described_class::SLUG)
    end

    it 'a API não aceita o slug na escolha da tela' do
      permitidas = Autonomia::Agents::Tools::Registry.permitidas_para(agent).map(&:slug)
      expect(permitidas).not_to include(described_class::SLUG)
    end

    it 'vai à ligação do principal (PR 3), e não à da Lia', :aggregate_failures do
      tools = Autonomia::Agents::Tools::Bound.for_agent(agent.reload)
      expect(Autonomia::Agents::Voz::Ferramentas::DoModelo.na_ligacao(agent, tools).map(&:slug)).to include(described_class::SLUG)

      com_lia = lia
      da_lia = Autonomia::Agents::Tools::Bound.for_agent(com_lia)
      expect(da_lia.map(&:slug)).to include(described_class::SLUG)
      expect(Autonomia::Agents::Voz::Ferramentas::DoModelo.na_ligacao(com_lia, da_lia).map(&:slug)).not_to include(described_class::SLUG)
    end

    it 'o Copiloto (sem a instrução do atendimento) e o grupo ficam sem ela; o atendimento e o Testar, com ela' do
      no_turno = lambda do |confia, entrega = nil|
        Autonomia::Agents::Answerer.new(agent: agent.reload, query: 'oi', trust_instruction: confia, delivery: entrega)
                                   .send(:enabled_agent_tools).map(&:slug)
      end
      expect(no_turno.call(true)).to include(described_class::SLUG)
      expect(no_turno.call(true, delivery)).to include(described_class::SLUG)
      expect(no_turno.call(false)).not_to include(described_class::SLUG)

      allow(Crm::WhatsappGroupDetector).to receive(:group_conversation?).with(conversation).and_return(true)
      expect(no_turno.call(true, delivery)).not_to include(described_class::SLUG)
    end
  end

  describe 'rodadas' do
    it 'com a ferramenta, 2 rodadas e uma escrita; sem ela, a rodada única de sempre', :aggregate_failures do
      expect(Autonomia::Agents::RodadasDoTurno.para(agent.reload))
        .to eq(max_rodadas: 2, max_segundos: nil, uma_escrita_por_turno: true)

      account.disable_features!(described_class::FLAG)
      expect(Autonomia::Agents::RodadasDoTurno.para(agent.reload)).to eq(max_rodadas: 1, max_segundos: nil)
    end

    it 'a Lia, com a ferramenta, fica com as rodadas dela' do
      com_lia = lia
      expect(com_lia.ferramentas_nativas.to_a).to include(described_class::SLUG)
      expect(Autonomia::Agents::RodadasDoTurno.para(com_lia))
        .to eq(Autonomia::Insurance::QuoteAgent::Builder.rodadas_do_turno(com_lia))
    end
  end

  describe '#call' do
    def chamar(params, entrega: delivery)
      described_class.new(agent: agent, params: params, delivery: entrega).call
    end

    it 'devolve os trechos do histórico em JSON, sem a janela do turno', :aggregate_failures do
      antiga = create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming,
                                content: 'O plano anual ficou em R$ 1.200', created_at: 20.days.ago)
      da_janela = create(:message, account: account, conversation: conversation, inbox: inbox, message_type: :incoming,
                                   content: 'Oi, voltei', created_at: 1.minute.ago)
      delivery.janela = [da_janela.id]
      historico = instance_double(Autonomia::Agents::HistoricoDoCliente)
      allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new)
        .with(conversation: conversation, agent: agent, janela: [da_janela.id]).and_return(historico)
      allow(historico).to receive(:buscar)
        .and_return(Autonomia::Agents::HistoricoDoCliente::Resultado.new({ aviso: 'a', trechos: [antiga.id], tem_mais: false }, {}))

      saida = JSON.parse(chamar({ 'pergunta' => 'valor do plano anual', 'desde' => '2026-11-01', 'ate' => 'ontem' }))

      expect(saida).to eq('aviso' => 'a', 'trechos' => [antiga.id], 'tem_mais' => false)
      fuso = Crm::Timezone::Resolver.new(account: account).name_or_default
      expect(historico).to have_received(:buscar)
        .with('valor do plano anual', desde: Date.new(2026, 11, 1).in_time_zone(fuso), ate: nil,
                                      teto: Autonomia::Agents::HistoricoDoCliente::TETO_TEXTO)
    end

    it 'na ligação, com o teto da voz e o rastro no meta da ligação, sem a pergunta', :aggregate_failures do
      call = create(:call, conversation: conversation, status: 'in_progress')
      delivery.na_ligacao!(call)
      historico = instance_double(Autonomia::Agents::HistoricoDoCliente)
      allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new).and_return(historico)
      rastro = { alcance: 'contato', itens: 9, lidos: 9, achados: [42], caiu: nil, ms: 812 }
      allow(historico).to receive(:buscar).and_return(Autonomia::Agents::HistoricoDoCliente::Resultado.new({ trechos: [] }, rastro))

      chamar({ 'pergunta' => 'o valor do plano anual' })

      expect(historico).to have_received(:buscar)
        .with('o valor do plano anual', desde: nil, ate: nil, teto: Autonomia::Agents::HistoricoDoCliente::TETO_VOZ)
      consulta = call.reload.meta[described_class::CONSULTAS_NA_LIGACAO].sole
      expect(consulta).to include('alcance' => 'contato', 'achados' => [42], 'caiu' => nil, 'ms' => 812)
      expect(consulta.to_json).not_to include('plano anual')
    end

    [ActiveRecord::LockWaitTimeout, ActiveRecord::ConnectionTimeoutError].each do |falha|
      it "na ligação, o rastro que falha no banco (#{falha.name.demodulize}) vai ao log e a resposta segue" do
        delivery.na_ligacao!(create(:call, conversation: conversation, status: 'in_progress'))
        historico = instance_double(Autonomia::Agents::HistoricoDoCliente)
        allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new).and_return(historico)
        allow(historico).to receive(:buscar).and_return(Autonomia::Agents::HistoricoDoCliente::Resultado.new({ trechos: [42] }, {}))
        allow(Autonomia::Agents::Voz::RastroNaLigacao).to receive(:anotar).and_raise(falha)

        expect(JSON.parse(chamar({ 'pergunta' => 'o valor' }))).to eq('trechos' => [42])
      end
    end

    it 'na ligação, erro de código no rastro vai ao rastreador e a resposta segue', :aggregate_failures do
      delivery.na_ligacao!(create(:call, conversation: conversation, status: 'in_progress'))
      historico = instance_double(Autonomia::Agents::HistoricoDoCliente)
      allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new).and_return(historico)
      allow(historico).to receive(:buscar).and_return(Autonomia::Agents::HistoricoDoCliente::Resultado.new({ trechos: [42] }, {}))
      erro = NoMethodError.new('bug no rastro')
      allow(Autonomia::Agents::Voz::RastroNaLigacao).to receive(:anotar).and_raise(erro)
      rastreador = instance_double(ChatwootExceptionTracker, capture_exception: nil)
      allow(ChatwootExceptionTracker).to receive(:new).with(erro, account: account).and_return(rastreador)

      expect(JSON.parse(chamar({ 'pergunta' => 'o valor' }))).to eq('trechos' => [42])
      expect(rastreador).to have_received(:capture_exception)
    end

    it 'no texto, com o teto do texto' do
      historico = instance_double(Autonomia::Agents::HistoricoDoCliente)
      allow(Autonomia::Agents::HistoricoDoCliente).to receive(:new).and_return(historico)
      allow(historico).to receive(:buscar).and_return(Autonomia::Agents::HistoricoDoCliente::Resultado.new({ trechos: [] }, {}))

      chamar({ 'pergunta' => 'o valor' })

      expect(historico).to have_received(:buscar).with('o valor', desde: nil, ate: nil, teto: Autonomia::Agents::HistoricoDoCliente::TETO_TEXTO)
    end

    it 'no Testar, sem conversa, diz que não há cliente' do
      expect(chamar({ 'pergunta' => 'o valor' }, entrega: nil)).to eq(described_class::SEM_CLIENTE)
    end
  end
end
