require 'rails_helper'

# #3530 — as ferramentas da agente na ligação: as do dono e as três da voz.
RSpec.describe Autonomia::Agents::Voz::Ferramentas do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  # Como nasce: suja (display_id gravado pelo gatilho do banco). O código trava o registro relido e aguenta.
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:agent) { criar_principal(account) }
  let(:ferramentas) { described_class.new(agent: agent, conversation: conversation) }

  it 'oferece as três ferramentas da voz' do
    expect(ferramentas.schemas.pluck(:name)).to include('consultar_base', 'chamar_alguem_da_equipe', 'encerrar_ligacao')
  end

  it 'encerrar_ligacao pede para desligar' do
    expect(ferramentas.executar('encerrar_ligacao', '{"combinado":"visita marcada"}', call_id: 'c1')).to eq(['{"ok":true}', :encerrar])
  end

  it 'chamar alguém avisa a equipe pela Atribuição' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    saida, acao = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(acao).to be_nil
    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).to have_received(:fala_comecou!)
      .with(agent: agent, conversation: conversation, reason: 'human_requested', message: nil)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'o que o cliente pediu vira nota privada na conversa, para quem for atender saber para quê (#3530)' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    robo = create(:agent_bot, account: account)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: robo)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer mudar a data da visita"}', call_id: 'c1')

    nota = conversation.messages.where(private: true).last
    expect(nota.content).to eq('Na ligação, o cliente pediu para falar com uma pessoa: quer mudar a data da visita')
    expect(nota.content_attributes).to include(Autonomia::Agents::Voz::AvisoAEquipe::MARCA_DA_NOTA => true)
    expect(nota.sender).to eq(robo)
    expect(conversation.messages.where(private: false, message_type: :outgoing)).to be_empty
  end

  it 'sem motivo, não há nota' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('agendada')

    ferramentas.executar('chamar_alguem_da_equipe', '{}', call_id: 'c1')

    expect(conversation.messages.where(private: true)).to be_empty
  end

  it 'sem conseguir avisar e sem motivo, não diz que ficou registrado' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => false)
    expect(JSON.parse(saida)['aviso']).not_to include('registrado')
  end

  it 'sem conseguir avisar, com o motivo anotado, diz que o pedido ficou registrado' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)['aviso']).to include('ficou registrado na conversa')
  end

  it 'sem conseguir avisar e com a nota deste pedido falhando, não diz que ficou registrado (mesmo com outra nota recente)' do
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(false)
    ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"pedido anterior"}', call_id: 'c1')
    allow(Messages::MessageBuilder).to receive(:new).and_raise(StandardError)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"pedido novo"}', call_id: 'c2')

    expect(JSON.parse(saida)['aviso']).not_to include('registrado')
  end

  %w[adiada_pelo_intervalo ja_adiada].each do |desfecho|
    it "a avaliação da Atribuição ficou para o fim do intervalo (#{desfecho}): conta como aviso, sem pedido aos administradores" do
      account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
      create(:user, account: account, role: :administrator)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return(desfecho)

      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

      expect(JSON.parse(saida)).to include('ok' => true)
      expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
    end
  end

  it 'a Atribuição não vai avaliar (sem passagem configurada): os administradores recebem o pedido' do
    account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
    admin = create(:user, account: account, role: :administrator)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).with(conversation).and_return('sem_passagem')

    saida = nil
    expect do
      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(JSON.parse(saida)).to include('ok' => true)
  end

  it 'sem a flag agente_so_informa, chamar alguém passa a conversa para a equipe, como no texto' do
    account.disable_features!('agente_so_informa')
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
    allow(Autonomia::Agents::Operate).to receive(:espelho_no_comando?).and_return(true)
    allow(conversation).to receive(:bot_handoff!)
    allow(Autonomia::Agents::NotaDoEncaminhamento).to receive(:postar)

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Autonomia::Agents::AgenteSoInforma).not_to have_received(:fala_comecou!)
    expect(conversation).to have_received(:bot_handoff!)
    expect(Autonomia::Agents::NotaDoEncaminhamento).to have_received(:postar).with(conversation)
  end

  it 'sem a flag, a conversa não é desta agente e ninguém está nela: os administradores recebem o pedido' do
    account.disable_features!('agente_so_informa')
    admin = create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida = nil
    expect do
      saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(JSON.parse(saida)).to include('ok' => true)
    expect(conversation.reload.assignee_agent_bot_id).to be_nil
  end

  it 'sem a flag, uma pessoa já está na conversa: a equipe já está com o cliente, sem pedido aos administradores' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    atendente = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: inbox, user: atendente)
    conversation.update!(assignee: atendente)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'sem a flag, a conversa já espera uma pessoa: sem pedido aos administradores' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    conversation.update!(additional_attributes: { Conversation::BOT_HANDOFF_WAITING_SINCE_KEY => Time.current.iso8601 })
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => true)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'o banco falha ao passar a conversa: os administradores recebem o pedido e o erro aparece' do
    account.disable_features!('agente_so_informa')
    admin = create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    allow(conversation).to receive(:with_lock).and_raise(ActiveRecord::LockWaitTimeout)
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: nil)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect do
      ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')
    end.to change { Notification.where(user: admin, notification_type: 'conversation_handoff_request', primary_actor: conversation).count }.by(1)
    expect(tracker).to have_received(:capture_exception)
  end

  it 'ninguém pôde ser avisado (contato bloqueado e banco falhando): a agente não diz que avisou' do
    account.disable_features!('agente_so_informa')
    create(:user, account: account, role: :administrator)
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
    conversation.contact.update!(blocked: true)
    allow(conversation).to receive(:with_lock).and_raise(ActiveRecord::LockWaitTimeout)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(instance_double(ChatwootExceptionTracker, capture_exception: nil))

    saida, = ferramentas.executar('chamar_alguem_da_equipe', '{"motivo":"quer falar com o gerente"}', call_id: 'c1')

    expect(JSON.parse(saida)).to include('ok' => false)
    expect(Notification.where(notification_type: 'conversation_handoff_request').count).to eq(0)
  end

  it 'consultar a base sem pergunta não busca nada' do
    expect(ferramentas.executar('consultar_base', '{}', call_id: 'c1')).to eq(['{"trechos":[]}', nil])
  end

  describe 'consultar a base (#3630)' do
    let(:longo) { "### Cláusula longa\n#{'a' * 2_000} resposta do fim" }
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C3630',
                    status: 'in_progress', meta: { 'agente_ia' => agent.id })
    end
    let(:ferramentas) { described_class.new(agent: agent, conversation: conversation, call: call) }
    let(:retriever) { instance_double(Autonomia::Agents::Retriever) }
    let(:do_sistema) { trecho(11, { Autonomia::Agents::Contratados::Base::MARCA_DA_FONTE => true }, distancia: 0.21) }
    let(:do_cliente) { trecho(12, {}, distancia: 0.4) }

    def trecho(id, metadata, distancia:)
      source = Autonomia::Agents::Source.new(source_type: 'md', metadata: metadata)
      Autonomia::Agents::KnowledgeEntry.new(id: id, content: longo, source: source).tap do |entrada|
        entrada.define_singleton_method(:neighbor_distance) { distancia }
      end
    end

    def consultas = call.reload.meta[described_class::CONSULTAS]

    before do
      allow(Autonomia::Agents::Retriever).to receive(:new).with(agent: agent).and_return(retriever)
      allow(retriever).to receive(:retrieve).and_return([do_sistema, do_cliente])
    end

    it 'o trecho da base do sistema chega inteiro e o material do cliente cortado, buscando 5 trechos' do
      saida, acao = ferramentas.executar('consultar_base', '{"pergunta":"o que cobre o fim da cláusula"}', call_id: 'b1')

      expect(acao).to be_nil
      expect(JSON.parse(saida)['trechos']).to eq([longo, longo[0, Autonomia::Agents::PromptBuilder::SNIPPET_MAX_CHARS]])
      expect(JSON.parse(saida)['trechos'].first).to end_with('resposta do fim')
      expect(retriever).to have_received(:retrieve).with('o que cobre o fim da cláusula', top_k: 5)
    end

    it 'a ligação guarda a pergunta, os trechos que voltaram e a distância de cada um' do
      ferramentas.executar('consultar_base', '{"pergunta":"  o que cobre   o fim da cláusula "}', call_id: 'b1')

      expect(consultas.sole).to include('pergunta' => 'o que cobre o fim da cláusula', 'trechos' => [11, 12],
                                        'distancias' => [0.21, 0.4], 'indisponivel' => false)
      expect(consultas.sole['em']).to be_a(Integer)
    end

    it 'grava só a chave das consultas: o combinado e o resto do meta gravados por outro processo ficam' do
      ferramentas
      Call.find(call.id).merge_meta!(described_class::COMBINADO => 'a equipe manda a cotação', 'espera_desde' => 123)

      ferramentas.executar('consultar_base', '{"pergunta":"primeira"}', call_id: 'b1')

      expect(call.reload.meta).to include('agente_ia' => agent.id, 'espera_desde' => 123,
                                          described_class::COMBINADO => 'a equipe manda a cotação')
      expect(consultas.pluck('pergunta')).to eq(%w[primeira])
    end

    it 'quem grava o meta sob o lock da ligação depois de uma consulta mantém o rastro' do
      ferramentas.executar('consultar_base', '{"pergunta":"primeira"}', call_id: 'b1')
      outro = Call.find(call.id)

      outro.with_lock { outro.update!(meta: outro.meta.to_h.merge('espera_desde' => 123)) }

      expect(consultas.pluck('pergunta')).to eq(%w[primeira])
      expect(call.meta).to include('espera_desde' => 123)
    end

    it 'o combinado gravado ao desligar convive com as consultas de antes e de depois' do
      ferramentas.executar('consultar_base', '{"pergunta":"primeira"}', call_id: 'b1')
      ferramentas.executar('encerrar_ligacao', '{"combinado":"retorno amanhã","depende_da_equipe":true}', call_id: 'e1')
      ferramentas.executar('consultar_base', '{"pergunta":"segunda"}', call_id: 'b2')

      expect(call.reload.meta).to include(described_class::COMBINADO => 'retorno amanhã', described_class::DA_EQUIPE => true)
      expect(consultas.pluck('pergunta')).to eq(%w[primeira segunda])
    end

    it 'a base fora do ar também fica no rastro' do
      allow(retriever).to receive(:retrieve).and_raise(Autonomia::Agents::Retriever::RetrievalError)

      saida, = ferramentas.executar('consultar_base', '{"pergunta":"horário"}', call_id: 'b1')

      expect(JSON.parse(saida)).to eq('erro' => 'base_indisponivel')
      expect(consultas.sole).to include('pergunta' => 'horário', 'trechos' => [], 'indisponivel' => true)
    end

    it 'o banco falhando ao ler as fontes dos trechos vira base indisponível, com rastro' do
      sem_fonte_carregada = Autonomia::Agents::KnowledgeEntry.new(id: 13, content: longo, source_id: 999)
      allow(retriever).to receive(:retrieve).and_return([sem_fonte_carregada])
      allow(ActiveRecord::Associations::Preloader).to receive(:new).and_raise(ActiveRecord::ConnectionNotEstablished)

      saida, = ferramentas.executar('consultar_base', '{"pergunta":"horário"}', call_id: 'b1')

      expect(JSON.parse(saida)).to eq('erro' => 'base_indisponivel')
      expect(consultas.sole).to include('pergunta' => 'horário', 'indisponivel' => true)
    end

    it 'passando de 20 consultas na ligação, as novas não entram no meta' do
      call.merge_meta!(described_class::CONSULTAS => Array.new(described_class::CONSULTAS_MAX) { |i| { 'pergunta' => "p#{i}" } })

      ferramentas.executar('consultar_base', '{"pergunta":"mais uma"}', call_id: 'b1')

      expect(consultas.size).to eq(described_class::CONSULTAS_MAX)
      expect(consultas.pluck('pergunta')).not_to include('mais uma')
    end

    it 'deixa a linha de log do texto, sem a pergunta' do
      linhas = []
      allow(Rails.logger).to receive(:info) { |linha| linhas << linha.to_s }

      ferramentas.executar('consultar_base', '{"pergunta":"pergunta da conta de teste"}', call_id: 'b1')

      linha = linhas.find { |texto| texto.include?('autonomia.agents.retrieval') }
      expect(JSON.parse(linha)).to include('feature' => 'voz', 'agent_id' => agent.id, 'conversation_id' => conversation.id,
                                           'call_id' => call.id, 'retrieved_snippet_ids' => [11, 12], 'base_indisponivel' => false)
      expect(linha).not_to include('pergunta da conta de teste')
    end

    it 'falhar ao gravar o rastro não quebra a consulta: o erro vai para o log' do
      call
      allow(Call).to receive(:where).and_raise(ActiveRecord::StatementInvalid, 'falhou')
      allow(Rails.logger).to receive(:error).and_call_original

      saida, = ferramentas.executar('consultar_base', '{"pergunta":"horário"}', call_id: 'b1')

      expect(JSON.parse(saida)['trechos'].size).to eq(2)
      expect(Rails.logger).to have_received(:error).with(a_string_including('rastro da base falhou', 'erro=ActiveRecord::StatementInvalid'))
    end

    it 'fora de uma ligação, só a linha de log' do
      sem_ligacao = described_class.new(agent: agent, conversation: conversation)

      saida, = sem_ligacao.executar('consultar_base', '{"pergunta":"horário"}', call_id: 'b1')

      expect(JSON.parse(saida)['trechos'].size).to eq(2)
    end
  end

  it 'ferramenta que o agente não tem é recusada' do
    saida, acao = ferramentas.executar('apagar_tudo', '{}', call_id: 'c1')

    expect(acao).to be_nil
    expect(saida).to eq(Autonomia::Agents::Tools::Recusa.saida('unknown_tool'))
  end

  describe 'mandar por escrito durante a ligação (#3606 C1)' do
    let(:robo) { create(:agent_bot, account: account) }
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                    status: 'in_progress', meta: { 'agente_ia' => agent.id })
    end
    let(:ferramentas) { described_class.new(agent: agent, conversation: conversation, call: call) }

    before { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: robo) }

    def escritas = conversation.messages.reload.where(private: false, message_type: :outgoing)

    it 'oferece a ferramenta à voz' do
      expect(ferramentas.schemas.pluck(:name)).to include('mandar_por_escrito')
    end

    it 'o texto do modelo sai na conversa em nome do robô-espelho, marcado com a ligação, e a saída diz o que foi' do
      saida, acao = ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100. Até amanhã às 10h!"}', call_id: 'f1')

      expect(acao).to be_nil
      expect(JSON.parse(saida)).to include('ok' => true, 'enviado' => 'Rua das Flores, 100. Até amanhã às 10h!')
      expect(escritas.sole).to have_attributes(content: 'Rua das Flores, 100. Até amanhã às 10h!', sender: robo)
      expect(escritas.sole.content_attributes).to include(described_class::MARCA_DO_ENVIO => call.id, 'autonomia_agent_id' => agent.id)
    end

    it 'a mesma chamada ou o mesmo texto na mesma ligação não sai duas vezes (defeito, não uso)' do
      ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100"}', call_id: 'f1')
      repetida, = ferramentas.executar('mandar_por_escrito', '{"texto":"outro texto"}', call_id: 'f1')
      mesmo_texto, = ferramentas.executar('mandar_por_escrito', '{"texto":" rua das flores, 100 "}', call_id: 'f2')
      ferramentas.executar('mandar_por_escrito', '{"texto":"E o horário é às 10h"}', call_id: 'f3')

      expect(JSON.parse(repetida)).to include('ok' => true, 'ja_mandado' => true)
      expect(JSON.parse(mesmo_texto)).to include('ja_mandado' => true)
      expect(escritas.pluck(:content)).to eq(['Rua das Flores, 100', 'E o horário é às 10h'])
    end

    it 'fora da janela de resposta do canal, nada sai e a agente sabe dizer' do
      allow(conversation).to receive(:can_reply_automatically?).and_return(false)

      saida, = ferramentas.executar('mandar_por_escrito', '{"texto":"Rua das Flores, 100"}', call_id: 'f1')

      expect(JSON.parse(saida)).to include('ok' => false)
      expect(escritas).to be_empty
    end

    it 'texto vazio não sai' do
      saida, = ferramentas.executar('mandar_por_escrito', '{"texto":"  "}', call_id: 'f1')

      expect(JSON.parse(saida)).to include('ok' => false)
      expect(escritas).to be_empty
    end

    it 'encerrar guarda o combinado e se ele depende da equipe, para o turno de depois (#3606 C1/E4)' do
      saida, acao = ferramentas.executar('encerrar_ligacao', '{"combinado":"a corretora manda a cotação amanhã","depende_da_equipe":true}',
                                         call_id: 'e1')

      expect([saida, acao]).to eq(['{"ok":true}', :encerrar])
      expect(call.reload.meta).to include(described_class::COMBINADO => 'a corretora manda a cotação amanhã',
                                          described_class::DA_EQUIPE => true)
    end

    it 'encerrar sem combinado não guarda combinado' do
      ferramentas.executar('encerrar_ligacao', '{"combinado":""}', call_id: 'e1')

      expect(call.reload.meta[described_class::COMBINADO]).to be_nil
      expect(call.meta[described_class::DA_EQUIPE]).to be(false)
    end
  end

  # #3642 A1 — como a Ponte espera cada ferramenta na ligação.
  describe 'a espera de cada ferramenta' do
    let(:espera) { Waha::Ligacoes::Ia::EsperaDaFerramenta }

    def com_a_ferramenta(**atributos)
      tool = instance_double(Autonomia::Agents::Tools::Bound, timeout_seconds: nil, escreve?: false, native?: false, slug: 'a_ferramenta',
                                                              **atributos)
      allow(ferramentas).to receive(:do_dono).and_return('a_ferramenta' => tool)
    end

    it 'a HTTP cadastrada: o prazo dela mais a folga, a janela padrão e se escreve' do
      com_a_ferramenta(timeout_seconds: 10, escreve?: true)

      expect(ferramentas.espera('a_ferramenta')).to eq(janela: espera::JANELA, prazo: 10 + espera::FOLGA, escreve: true)
    end

    it 'o prazo longo da ferramenta não passa do teto da ligação' do
      com_a_ferramenta(timeout_seconds: 300)

      expect(ferramentas.espera('a_ferramenta')[:prazo]).to eq(espera::PRAZO)
    end

    it 'a cotação lenta medida tem a janela dela e não roda duas ao mesmo tempo; a consulta da Universal repete' do
      com_a_ferramenta(native?: true, slug: 'cotar_seguro_auto', escreve?: true)
      expect(ferramentas.espera('a_ferramenta')).to eq(janela: 20, prazo: espera::PRAZO, escreve: true)

      com_a_ferramenta(native?: true, slug: 'situacao_do_pagamento', escreve?: true)
      expect(ferramentas.espera('a_ferramenta')).to eq(janela: espera::JANELA, prazo: espera::PRAZO, escreve: false)
    end

    it 'a HTTP do dono com o nome de uma nativa não pega a medida dela' do
      com_a_ferramenta(slug: 'cotar_seguro_auto')

      expect(ferramentas.espera('a_ferramenta')[:janela]).to eq(espera::JANELA)
    end

    it 'as da voz (fora do dono) usam o padrão; a de chamar a equipe não roda duas vezes ao mesmo tempo' do
      expect(ferramentas.espera('encerrar_ligacao')).to eq(janela: espera::JANELA, prazo: espera::PRAZO, escreve: false)
      expect(ferramentas.espera('chamar_alguem_da_equipe')).to eq(janela: espera::JANELA, prazo: espera::PRAZO, escreve: true)
    end

    it 'na ligação, o turno das ferramentas do dono é marcado: a consulta não vai para segundo plano' do
      call = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C3642',
                           status: 'in_progress', meta: { 'agente_ia' => agent.id })

      expect(described_class.new(agent: agent, conversation: conversation, call: call).send(:delivery)).to be_na_ligacao
      expect(ferramentas.send(:delivery)).not_to be_na_ligacao
    end
  end

  # #3642 PR 0 — a Lia e o contratado atendem ligação sem as ferramentas de cotação e emissão do modelo (vêm nos PRs 1 a
  # 3). As do dono e a agenda continuam, nos dois motores, e o nome tirado, chamado mesmo assim, é recusado.
  describe 'Lia e contratado: sem as ferramentas de cotação na ligação (#3642)' do
    def ferramenta(slug, native: true)
      schema = { type: 'function', name: slug, description: slug, parameters: { type: 'object', properties: {} }, strict: true }
      instance_double(Autonomia::Agents::Tools::Bound, slug: slug, native?: native, openai_schema: schema, timeout_seconds: nil, escreve?: true)
    end

    def contratado(modelo)
      marca = { 'modelo' => modelo, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                       config: { 'contratado' => marca })
    end

    let(:lia) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active,
                                       enabled: true, instruction: 'Cote o seguro.')
    end

    def nomes(agente, tools)
      allow(Autonomia::Agents::Tools::Bound).to receive(:for_agent).with(agente).and_return(tools)
      ferramentas = described_class.new(agent: agente, conversation: conversation)
      { realtime: ferramentas.schemas.pluck(:name), apoio: ferramentas.schemas_do_apoio.pluck(:name), ferramentas: ferramentas }
    end

    it 'a Universal sem voz.md: as coberturas dos planos (só lê, a instrução manda usar antes de cotar) ficam', :aggregate_failures do
      agente = contratado('seguro_viagem_universal')
      allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).with(agente).and_return(nil)
      lista = nomes(agente, [ferramenta('coberturas_dos_planos'), ferramenta('cotar_seguro_viagem')])

      expect(lista[:realtime]).to include('coberturas_dos_planos')
      expect(lista[:apoio]).to include('coberturas_dos_planos')
      expect(lista[:realtime]).not_to include('cotar_seguro_viagem')
    end

    {
      'seguro_viagem_universal' => %w[cotar_seguro_viagem gerar_proposta_seguro_viagem situacao_do_pagamento],
      'seguro_auto_justos' => %w[cotar_seguro_auto gerar_proposta_seguro_auto],
      'seguro_garantia_akad' => %w[cotar_seguro_garantia emitir_seguro_garantia]
    }.each do |modelo, do_modelo|
      it "o contratado #{modelo} sem voz.md: tira as do modelo e deixa a do dono e a agenda", :aggregate_failures do
        agente = contratado(modelo)
        allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).with(agente).and_return(nil)
        tools = do_modelo.map { |slug| ferramenta(slug) } + [ferramenta('consultar_pedido', native: false), ferramenta('agendar_reuniao')]
        lista = nomes(agente, tools)

        [lista[:realtime], lista[:apoio]].each do |nomes_do_motor|
          expect(nomes_do_motor).not_to include(*do_modelo)
          expect(nomes_do_motor).to include('consultar_pedido', 'agendar_reuniao', 'mandar_por_escrito', 'chamar_alguem_da_equipe')
        end
        saida, acao = lista[:ferramentas].executar(do_modelo.first, '{}', call_id: 'c1')
        expect(saida).to eq(Autonomia::Agents::Tools::Recusa.saida('unknown_tool'))
        expect(acao).to be_nil
      end
    end

    # #3642: com o voz.md, o contratado atende só no GPT-Live, e o backend cota e emite como no texto.
    {
      'seguro_viagem_universal' => [%w[cotar_seguro_viagem gerar_proposta_seguro_viagem], 20],
      'seguro_auto_justos' => [%w[cotar_seguro_auto gerar_proposta_seguro_auto], 20],
      'seguro_garantia_akad' => [%w[cotar_seguro_garantia emitir_seguro_garantia], 25]
    }.each do |modelo, ((cotar, proposta), janela)|
      it "o contratado #{modelo} com voz.md: fica com as do modelo, com a espera medida, e a proposta nunca roda duas vezes",
         :aggregate_failures do
        lista = nomes(contratado(modelo), [ferramenta(cotar), ferramenta(proposta), ferramenta('agendar_reuniao')])

        expect(lista[:apoio]).to include(cotar, proposta, 'agendar_reuniao')
        expect(lista[:realtime]).to include(cotar, proposta)
        [cotar, proposta].each do |nome|
          expect(lista[:ferramentas].espera(nome)).to eq(janela: janela, prazo: Waha::Ligacoes::Ia::EsperaDaFerramenta::PRAZO, escreve: true)
        end
      end
    end

    it 'a Lia: tira as do deploy e deixa as condições gerais', :aggregate_failures do
      lista = nomes(lia, [ferramenta('consultar_produtos_cotacao'), ferramenta('enviar_proposta_da_seguradora'),
                          ferramenta('consultar_condicoes_gerais'), ferramenta('consultar_pedido', native: false)])

      expect(lista[:realtime]).not_to include('consultar_produtos_cotacao', 'enviar_proposta_da_seguradora')
      expect(lista[:apoio]).not_to include('consultar_produtos_cotacao', 'enviar_proposta_da_seguradora')
      expect(lista[:realtime]).to include('consultar_pedido', 'consultar_condicoes_gerais')
    end

    it 'o agente comum segue com as nativas dele' do
      expect(nomes(agent, [ferramenta('agendar_reuniao')])[:realtime]).to include('agendar_reuniao')
    end
  end
end
