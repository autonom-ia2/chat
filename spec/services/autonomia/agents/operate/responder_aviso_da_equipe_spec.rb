require 'rails_helper'

# #4010: a pessoa da equipe responde ao aviso pelo WhatsApp. Com a IA dublada marcando o aviso, o link certo chega a ela. Prova o caminho
# do link, não o que a IA marca.
RSpec.describe Autonomia::Agents::Operate::Responder do
  let(:account) { conta_da_fase2.tap { |conta| conta.update!(locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo') } }
  let(:conversation) { conversa_pelo_celular(account, '5511987654321') }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) { criar_principal(account, config: { 'with_knowledge' => false }) }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: conversation.inbox, account: account, agent_bot: agent_bot) }
  let(:direct) { create(:channel_instagram, account: account).inbox }
  let(:clientes) { create_list(:conversation, 2, account: account, inbox: direct, contact: create(:contact, account: account, name: 'Mari')) }
  let(:pedidos) { [] }
  let(:humanizar) { 'false' }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: humanizar, AI_AGENT_MEDIA: 'false',
                      FRONTEND_URL: 'https://painel.example') { example.run }
  end

  before do
    travel_to(Time.utc(2026, 12, 24, 17, 30))
    conversation.update!(assignee: nil, ai_assignee: agent_bot)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'cred'))
  end

  def a_ia_responde(marcou: nil, reply: 'Por aqui não chega a ela.', interacao: nil)
    client = instance_double(Crm::Ai::ResponsesClient)
    allow(client).to receive(:create_with_tool_executor) do |**pedido|
      pedidos << pedido
      { text: { aviso_da_equipe: marcou, reply: reply, confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                answered_from_knowledge: false, interacao: interacao }.compact.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
  end

  def avisar(caso, cliente: nil, atras: 10.minutes, numero: '+5511987654321')
    dados = { 'caso' => caso, 'conversation_id' => cliente&.id, 'inbox_id' => (direct.id if caso == 'direct_stopped') }.compact
    travel_to(atras.ago) { Crm::AvisoNoWhatsapp::Marca.gravar(account.id, numero, dados) }
  end

  def turno(texto = 'e agora?')
    pergunta = create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: texto)
    described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: pergunta.id).perform
    conversation.messages.reload.outgoing.where(private: false).order(:id).pluck(:content).join("\n\n")
  end

  def da_conversa(cliente) = "https://painel.example/app/accounts/#{account.id}/conversations/#{cliente.display_id}"

  it 'compra, preço, Direct parado, resumo e alerta: o link certo sai no fim (E1 a E5 e E9)', :aggregate_failures do
    esperado = { 'wants' => da_conversa(clientes.first), 'price' => da_conversa(clientes.first),
                 'direct_stopped' => "https://painel.example/app/accounts/#{account.id}/settings/inboxes/#{direct.id}",
                 'summary' => "https://painel.example/app/accounts/#{account.id}/campaigns/meta-ads?aba=resultado",
                 'alert' => "https://painel.example/app/accounts/#{account.id}/campaigns/meta-ads?aba=resultado" }
    a_ia_responde(marcou: 'aviso_1')
    esperado.each_with_index do |(caso, link), i|
      avisar(caso, cliente: (clientes.first if %w[wants price].include?(caso)), atras: (9 - i).minutes)
      expect([caso, turno]).to match([caso, end_with("Por aqui não chega a ela.\n#{link}")])
    end
  end

  it 'no Direct parado, a IA sabe que o link abre a escolha de quem responde, e não uma conversa (E3 e N4)', :aggregate_failures do
    avisar('direct_stopped')
    a_ia_responde(marcou: 'aviso_1')
    turno

    expect(pedidos.sole.to_s).to include('a tela de escolher quem responde o Direct, e não uma conversa')
    expect(pedidos.sole.to_s).not_to include(Autonomia::Agents::AvisosDaEquipe::ABRE_A_CONVERSA)
  end

  it 'com dois avisos e o segundo marcado, o link é o do segundo', :aggregate_failures do
    avisar('wants', cliente: clientes.first, atras: 40.minutes)
    avisar('price', cliente: clientes.last, atras: 5.minutes)
    a_ia_responde(marcou: 'aviso_2')

    saiu = turno
    expect(saiu).to end_with(da_conversa(clientes.first))
    expect(saiu).not_to include(da_conversa(clientes.last))
  end

  it 'sem saber qual, saem os dois, com o tipo e a hora, sem nome' do
    avisar('wants', cliente: clientes.first, atras: 70.minutes)
    avisar('price', cliente: clientes.last, atras: 5.minutes)
    a_ia_responde(marcou: 'nao_sei_qual')

    expect(turno).to eq("Por aqui não chega a ela.\nPerguntou o preço, às 14:25: #{da_conversa(clientes.last)}\n" \
                        "Quis comprar, às 13:20: #{da_conversa(clientes.first)}")
  end

  it 'com "nenhum", ela é atendida como cliente, sem link do painel, nem no botão (E7, E8 e E12)', :aggregate_failures do
    avisar('wants', cliente: clientes.first)
    a_ia_responde(marcou: 'nenhum', reply: 'Fica R$ 205.', interacao: { tipo: 'link', header: nil, pergunta: nil, opcoes: [], botao: nil,
                                                                        link: { rotulo: 'Abrir', url: da_conversa(clientes.first) } })

    expect(turno('quanto fica com entrega?')).to eq('Fica R$ 205.')
    expect(conversation.messages.outgoing.last.content_attributes).not_to have_key('rich_message')
  end

  it 'com "nenhum", o endereço copiado também não sai na pergunta das opções, e as opções ficam', :aggregate_failures do
    avisar('wants', cliente: clientes.first)
    opcoes = %w[Hoje Amanhã].each_with_index.map { |titulo, i| { id: "op#{i}", titulo: titulo, descricao: nil } }
    interacao = { tipo: 'opcoes', header: nil, pergunta: "Entrego quando? #{da_conversa(clientes.first)}", opcoes: opcoes, botao: nil, link: nil }
    a_ia_responde(marcou: 'nenhum', reply: 'Temos sim.', interacao: interacao)
    turno('tem bolo de cenoura?')

    enviado = conversation.messages.outgoing.map { |mensagem| [mensagem.content, mensagem.content_attributes].to_s }.join
    expect(enviado).to include('Entrego quando?', 'Hoje', 'Amanhã')
    expect(enviado).not_to include('/conversations/')
  end

  it 'a IA não lê o link que já saiu na conversa nem o que ela cola, lê os de outros sites, e o gravado não muda', :aggregate_failures do
    avisar('wants', cliente: clientes.first)
    a_ia_responde(marcou: 'aviso_1')
    turno('e agora?')
    turno("abri #{da_conversa(clientes.first)} e vi https://loja.example/bolo")

    lido = pedidos.last.to_s
    expect(lido).to include('Por aqui não chega a ela.', 'abri e vi https://loja.example/bolo')
    expect(lido).not_to include('painel.example')
    expect(conversation.messages.where('content LIKE ?', "%#{da_conversa(clientes.first)}%").count).to eq(3)
  end

  # #4188: o áudio de antes entra no histórico, e o link que saiu na resposta dele continua fora.
  context 'when o áudio dela já foi respondido, e agora ela escreve' do
    around { |example| with_modified_env(AI_AGENT_MEDIA: 'true') { example.run } }

    def turno_em_audio(falado)
      audio = build(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming, content: nil)
      audio.attachments.new(account: account, file_type: :audio, meta: { 'transcribed_text' => falado })
           .file.attach(io: StringIO.new('OggS'), filename: 'a.ogg', content_type: 'audio/ogg')
      audio.save!
      described_class.new(conversation: conversation, agent_inbox: agent_inbox, reply_to_message_id: audio.id).perform
    end

    # O histórico e a pergunta que o modelo leu no último turno.
    def lido = pedidos.last[:input].to_s

    it 'na equipe, a IA lê o que ela falou e não lê o link', :aggregate_failures do
      avisar('wants', cliente: clientes.first)
      a_ia_responde(marcou: 'aviso_1')
      turno_em_audio('fala para ela que entrego no sábado')
      expect(conversation.messages.outgoing.last.content).to end_with(da_conversa(clientes.first))
      turno('e agora?')

      expect(lido).to include('fala para ela que entrego no sábado', 'Por aqui não chega a ela.', 'e agora?')
      expect(lido).not_to include('painel.example')
    end

    it 'no cliente comum, a IA lê o que ele falou, e nada sai da conversa', :aggregate_failures do
      a_ia_responde(reply: "Veja aqui: #{da_conversa(clientes.first)}")
      turno_em_audio('tem bolo de cenoura?')
      turno('e de limão?')

      expect(lido).to include('tem bolo de cenoura?', "Veja aqui: #{da_conversa(clientes.first)}", 'e de limão?')
    end
  end

  it 'com o aviso marcado e nenhum texto, ela ainda recebe o link' do
    avisar('wants', cliente: clientes.first)
    a_ia_responde(marcou: 'aviso_1', reply: '')

    expect(turno).to eq(da_conversa(clientes.first))
  end

  context 'with an event turn' do
    let(:evento) do
      emissao = Autonomia::Agents::EmissaoDeGarantia.create!(account: account, conversation: conversation, chave_da_garantia: 'g-1', parcelas: 1,
                                                             estado: 'emitida', tentativa: 't', tentada_em: 30.days.ago,
                                                             vence_em: Date.new(2027, 6, 20))
      Autonomia::Agents::Tools::EventoDaGarantia.new(emissao: emissao, garantia: 'do contrato 45/2026', data: '20/06/2027')
    end

    def turno_do_evento
      Autonomia::Agents::Operate::ResponderAoEventoDaGarantia.new(conversation: conversation, agent_inbox: agent_inbox, evento: evento).perform
    end

    before { avisar('wants', cliente: clientes.first) }

    it 'o link do aviso também entra' do
      a_ia_responde(marcou: 'aviso_1')
      expect(turno_do_evento.message.content).to eq("Por aqui não chega a ela.\n#{da_conversa(clientes.first)}")
    end

    it 'sem a fala do evento, o link sozinho não conta como resposta: o turno falha e volta' do
      a_ia_responde(marcou: 'aviso_1', reply: '')
      expect(turno_do_evento).to have_attributes(status: :silenced, error: 'vazio', message: nil)
    end
  end

  # #4148: a volta do seguro pede outro campo, obriga a consulta e tenta de novo quando a fala não responde. Aqui o agente tem o seguro ligado.
  context 'with the insurance answers on, um campo não liga o outro' do
    let(:segundas) { [] }
    let(:seguros) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
    let!(:apolice) { create(:carteira_apolice, account: account, contact: create(:contact, account: account)) }

    before do
      com_a_carteira!(account).enable_features!(seguros::FLAG)
      ligar_o_seguro_no!(agent)
      allow(seguros).to receive(:na_conversa?).and_return(true)
      allow_any_instance_of(seguros).to receive(:call).and_return({ 'vidros' => 'contratada' }) # rubocop:disable RSpec/AnyInstance
    end

    # primeira: o que o modelo diz na ida do turno, depois de chamar a ferramenta obrigatória. segunda: na ida a mais.
    def idas(primeira, segunda = {})
      campos = { confidence: 0.9, should_handoff: false, handoff_reason: nil, used_snippet_ids: [], answered_from_knowledge: false }
      client = instance_double(Crm::Ai::ResponsesClient)
      { create_with_tool_executor: [pedidos, primeira], create: [segundas, segunda] }.each do |ida, (lista, resposta)|
        allow(client).to receive(ida) do |**pedido, &ferramentas|
          lista << pedido
          ferramentas.call([{ 'name' => pedido[:primeira_ferramenta], 'arguments' => '{}', 'call_id' => 'c1' }]) if pedido[:primeira_ferramenta]
          { text: campos.merge(resposta).to_json }
        end
      end
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(client)
    end

    def volta_do_seguro
      pergunta = create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                                  content: 'E o vidro?')
      lida = Autonomia::Agents::Tools::EventoDaCobertura.new(apolice_id: apolice.id, apolice: apolice, pedida_em: 1.minute.ago.to_i, lida: true,
                                                             mensagem_id: pergunta.id)
      Autonomia::Agents::Operate::ResponderAoEventoDaCobertura.new(conversation: conversation, agent_inbox: agent_inbox, evento: lida).perform
    end

    def a_mais(pedido) = pedido[:schema][:schema][:required] & %w[aviso_da_equipe desfecho_da_volta]

    def oferecidas = pedidos.sole[:tools].pluck(:name)

    it 'turno da equipe: só o campo do aviso, sem consulta obrigatória nem segunda ida, mesmo com a fala vazia', :aggregate_failures do
      avisar('wants', cliente: clientes.first)
      idas({ aviso_da_equipe: 'aviso_1', reply: '' })

      expect(turno).to eq(da_conversa(clientes.first))
      expect(a_mais(pedidos.sole)).to eq(['aviso_da_equipe'])
      expect(oferecidas).to include('seguros_do_cliente')
      expect(pedidos.sole).not_to have_key(:primeira_ferramenta)
      expect(segundas).to be_empty
    end

    it 'volta do seguro: só o campo dela, a consulta continua obrigatória, e a segunda ida acontece', :aggregate_failures do
      idas({ reply: 'Não posso.', desfecho_da_volta: 'nao_respondeu' }, { reply: 'Cobre, sim.', desfecho_da_volta: 'respondeu' })

      expect(volta_do_seguro.message.content).to eq('Cobre, sim.')
      expect(a_mais(pedidos.sole)).to eq(['desfecho_da_volta'])
      expect(pedidos.sole[:primeira_ferramenta]).to eq('seguros_do_cliente')
      expect(a_mais(segundas.sole)).to eq(['desfecho_da_volta'])
      expect(segundas.sole[:input].to_s).to include('O que as ferramentas devolveram', 'contratada')
    end

    it 'cliente comum: nenhum dos dois, e o formato é o de sempre', :aggregate_failures do
      idas({ reply: 'Oi!' })

      expect(turno).to eq('Oi!')
      expect(pedidos.sole[:schema]).to equal(Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA_COM_INTERACAO)
      expect(oferecidas).to include('seguros_do_cliente')
      expect(pedidos.sole).not_to have_key(:primeira_ferramenta)
      expect(segundas).to be_empty
    end

    # Quem é da equipe também pode ser cliente da corretora.
    it 'os dois no mesmo turno: a marcação da primeira ida vale para a segunda, e o link sai uma vez', :aggregate_failures do
      avisar('wants', cliente: clientes.first)
      idas({ aviso_da_equipe: 'aviso_1', reply: 'Não posso.', desfecho_da_volta: 'nao_respondeu' },
           { reply: 'Cobre, sim.', desfecho_da_volta: 'respondeu' })

      expect(volta_do_seguro.message.content).to eq("Cobre, sim.\n#{da_conversa(clientes.first)}")
      expect(a_mais(pedidos.sole)).to eq(%w[aviso_da_equipe desfecho_da_volta])
      expect(pedidos.sole[:primeira_ferramenta]).to eq('seguros_do_cliente')
      expect(a_mais(segundas.sole)).to eq(['desfecho_da_volta'])
    end
  end

  it 'o silêncio continua silêncio' do
    avisar('wants', cliente: clientes.first)
    a_ia_responde(marcou: 'aviso_1', reply: described_class::SILENCE_TOKEN)

    expect(turno('ok')).to eq('')
  end

  it 'o turno de um cliente vai ao modelo como sempre: o mesmo formato, e nada do aviso', :aggregate_failures do
    avisar('wants', cliente: clientes.first, numero: '+5511900000000')
    a_ia_responde

    expect(turno).to eq('Por aqui não chega a ela.')
    expect(pedidos.sole[:schema]).to equal(Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA_COM_INTERACAO)
    expect(pedidos.sole.to_s).not_to include(Autonomia::Agents::AvisosDaEquipe::CAMPO)
    expect(pedidos.sole.to_s).not_to include(Autonomia::Agents::AvisosDaEquipe::DA_EQUIPE)
    expect(pedidos.sole.to_s).not_to include('o_link_abre')
  end

  context 'with the humanized delivery' do
    let(:humanizar) { 'true' }

    it 'em mais de uma mensagem, o link sai uma vez, na última', :aggregate_failures do
      avisar('wants', cliente: clientes.first)
      longo = "#{'Por aqui não chega a ela, porque este é o número que recebe os avisos da loja. ' * 4}\n\nResponda na conversa dela."
      a_ia_responde(marcou: 'aviso_1', reply: longo)
      perform_enqueued_jobs(only: Autonomia::Agents::Operate::ChunkedDeliveryJob) { turno }

      saiu = conversation.messages.reload.outgoing.order(:id).pluck(:content)
      expect(saiu.size).to be > 1
      expect(saiu.last).to end_with(da_conversa(clientes.first))
      expect(saiu.join(' ').scan(da_conversa(clientes.first)).size).to eq(1)
    end
  end

  context 'when ela manda áudio e o agente responde em voz' do
    before do
      allow_any_instance_of(described_class).to receive(:voice_reply_applies?).and_return(true) # rubocop:disable RSpec/AnyInstance
      allow_any_instance_of(described_class).to receive(:synthesize_audio).and_return('OggS-bytes') # rubocop:disable RSpec/AnyInstance
      avisar('wants', cliente: clientes.first)
    end

    it 'com o aviso marcado, a resposta sai escrita, com o link uma vez', :aggregate_failures do
      a_ia_responde(marcou: 'aviso_1')

      expect(turno).to eq("Por aqui não chega a ela.\n#{da_conversa(clientes.first)}")
      expect(conversation.messages.outgoing.sole.content_attributes).not_to have_key('autonomia_voice')
    end

    it 'com "nenhum", a resposta segue em áudio' do
      a_ia_responde(marcou: 'nenhum', reply: 'Fica R$ 205.')
      turno

      expect(conversation.messages.outgoing.first.content_attributes['autonomia_voice']).to be(true)
    end
  end
end
