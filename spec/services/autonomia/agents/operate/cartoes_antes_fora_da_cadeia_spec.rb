require 'rails_helper'

# #3273 (T11, correção 2): fora da cadeia de pedaços, o PDF do cartão `antes` também sai antes do texto NO CANAL. O turno
# da passagem (o 1º turno quando a conversa chega ao agente), os turnos de evento e a resposta sem pedaço vão pelo
# `classic_deliver`: o PDF sai sob o lock, o turno espera o canal (`CartoesAntesDaFala.esperar_no_turno`) e só então o
# texto sai pelo `post_reply!` da classe, com a chave dela. A prova é o estado da conversa em cada leitura do canal (a
# pausa dublada), não o id. Sem cartão `antes`, as três classes postam como sempre, sem espera e sem consulta.
RSpec.describe 'Cartão antes da fala fora da cadeia de pedaços' do # rubocop:disable RSpec/DescribeClass
  let(:account) { conta_da_fase2.tap { |conta| conta.disable_features!('agentes_enviar_local_e_contato') } }
  let(:cloud) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { cloud.inbox }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, source_id: '5511900000000') }
  # Lida do banco, como o Responder a recebe em produção (o job a busca): o `display_id` vem de um gatilho do banco e o
  # `Conversation#load_attributes_created_by_db_triggers` o grava no objeto recém-criado, que fica sujo, e o `with_lock`
  # recusa registro com mudança não salva (CI 226bb57acb). Nos outros specs do Responder a conversa é salva antes (a
  # mensagem do cliente criada no `let!` a atualiza) ou relida (`reload`).
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox, assignee: nil).reload }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) { criar_principal(account) }
  let(:agent_inbox) { Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot) }
  let(:entrega) { Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao }
  let(:antes) { Autonomia::Agents::Operate::CartoesAntesDaFala }
  let(:degradadas) { [] }
  let(:resultado) do
    Autonomia::Agents::AnswerResult.new(reply: 'Seguem as 3 opções.', confidence: 0.9, handoff: { should: false, reason: nil })
  end

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: 'false', AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    allow(Rails.logger).to receive(:info).and_call_original
    allow(Rails.logger).to receive(:info).with(a_string_including('fala_degradada')) { |linha| degradadas << linha }
    allow(antes).to receive(:postar!).and_call_original
  end

  def cotacao_de_auto
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("%PDF-1.4\n%%EOF\n"), filename: entrega::NOME_DO_ARQUIVO, content_type: 'application/pdf', identify: false,
      metadata: Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: entrega::FINALIDADE)
    )
    Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversation, agent: agent, quote_id: 'q-teste',
                                             chave_do_pedido: 'chave-teste', pdf: { 'blob_id' => blob.id, 'gravacao' => 1 },
                                             gravado: { 'chave' => 'completo', 'gravacao' => 1 })
  end

  def enviadas
    conversation.messages.outgoing.order(:id).to_a
  end

  def pdfs
    enviadas.select { |mensagem| mensagem.content_attributes.key?(entrega::CHAVE) }
  end

  def sair_para_o_canal(mensagem)
    mensagem.update_column(:source_id, "wamid.#{mensagem.id}") # rubocop:disable Rails/SkipsModelValidations
  end

  def passagem
    Autonomia::Agents::Operate::ResponderAPassagem.new(conversation: conversation, agent_inbox: agent_inbox,
                                                       passagem: Struct.new(:id, :em).new(4242, 1.minute.ago))
  end

  def evento
    falso = instance_double(Autonomia::Agents::Tools::Evento, tipo: 'valores_guardados', run: nil, marca: 'evento:teste',
                                                              publicado?: false)
    Autonomia::Agents::Operate::ResponderAoEvento.new(conversation: conversation, agent_inbox: agent_inbox, evento: falso)
  end

  def evento_da_viagem
    falso = instance_double(Autonomia::Agents::Tools::EventoDaViagem, tipo: 'pagamento_confirmado', marca: 'viagem:teste',
                                                                      publicado?: false, voucher_coberto_agora?: false)
    Autonomia::Agents::Operate::ResponderAoEventoDaViagem.new(conversation: conversation, agent_inbox: agent_inbox, evento: falso)
  end

  # O turno com o cartão do PDF marcado (como a ferramenta faria durante a resposta), entregue pelo caminho clássico.
  def entregar(responder, com_cartao: true)
    responder.send(:delivery).trocar_cartao(entrega.cartao(cotacao_de_auto)) if com_cartao
    responder.send(:classic_deliver, resultado)
  end

  # Cada leitura do canal durante a espera anota o que já estava na conversa; na 2ª, o PDF sai (o `source_id` da Cloud).
  def canal_confirma_na_segunda_leitura(leituras)
    allow(antes).to receive(:pausar) do
      leituras << enviadas.map { |mensagem| mensagem.content_attributes.key?(entrega::CHAVE) ? :pdf : :texto }
      sair_para_o_canal(pdfs.sole) if leituras.size == 2
    end
  end

  shared_examples 'o texto espera o PDF sair para o canal' do |construtor, chave, valor|
    it 'durante a espera só o PDF está na conversa; o texto sai depois do source_id, com a chave da classe' do
      leituras = []
      canal_confirma_na_segunda_leitura(leituras)

      outcome = entregar(send(construtor))

      expect(leituras).to eq([[:pdf], [:pdf]])
      expect(enviadas.size).to eq(2)
      expect(enviadas.last.content).to eq('Seguem as 3 opções.')
      expect(enviadas.last.content_attributes).to include(chave => valor)
      expect(outcome.status).to eq(:replied)
      expect(degradadas).to be_empty
    end

    it 'sem cartão antes: uma mensagem com a chave da classe, sem espera e sem passar por CartoesAntesDaFala' do
      allow(antes).to receive(:pausar)

      entregar(send(construtor), com_cartao: false)

      expect(enviadas.map(&:content)).to eq(['Seguem as 3 opções.'])
      expect(enviadas.sole.content_attributes).to include(chave => valor)
      expect(enviadas.sole.content_attributes.keys).not_to include(entrega::CHAVE, 'autonomia_cartao_token')
      expect(antes).not_to have_received(:postar!)
      expect(antes).not_to have_received(:pausar)
    end
  end

  describe 'turno da passagem (ResponderAPassagem)' do
    it_behaves_like 'o texto espera o PDF sair para o canal', :passagem, 'autonomia_passagem_id', 4242

    # T11 correção 3: a espera no turno tem teto próprio (20 s, abaixo do desligamento do Sidekiq), menor que o da cadeia
    # (60 s), e devolve a conexão ao pool antes de cada pausa (`ConexaoDoBanco.soltar`, como a `ConsultaNoTurno`).
    it 'no TETO_NO_TURNO (antes do TETO da cadeia) com o PDF pendente: solta a conexão e o texto sai degradado' do
      allow(Autonomia::Agents::Tools::ConexaoDoBanco).to receive(:soltar).and_call_original
      allow(antes).to receive(:pausar) { travel(antes::TETO_NO_TURNO + 1.second) }

      entregar(passagem)

      expect(antes::TETO_NO_TURNO).to be < antes::TETO
      expect(Autonomia::Agents::Tools::ConexaoDoBanco).to have_received(:soltar).once
      expect(enviadas.size).to eq(2)
      expect(degradadas.sole).to include("conv=#{conversation.id}", 'motivo=anterior_pendente')
    end

    it 'o PDF falhou no canal durante a espera: o texto sai assim mesmo, degradado' do
      allow(antes).to receive(:pausar) { pdfs.sole.update_column(:status, Message.statuses[:failed]) } # rubocop:disable Rails/SkipsModelValidations

      entregar(passagem)

      expect(enviadas.size).to eq(2)
      expect(degradadas.sole).to include('motivo=anterior_falhou')
    end

    it 'o turno não pode responder (o cliente escreveu depois da passagem): nem o PDF nem o texto' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'oi?')

      outcome = entregar(passagem)

      expect(outcome.status).to eq(:silenced)
      expect(enviadas).to be_empty
    end
  end

  describe 'turno de evento (ResponderAoEvento)' do
    it_behaves_like 'o texto espera o PDF sair para o canal', :evento, Autonomia::Agents::Tools::Evento::CHAVE, 'evento:teste'
  end

  describe 'turno do evento da viagem (ResponderAoEventoDaViagem)' do
    it_behaves_like 'o texto espera o PDF sair para o canal', :evento_da_viagem, Autonomia::Agents::Tools::EventoDaViagem::CHAVE,
                    'viagem:teste'
  end

  describe 'CartoesAntesDaFala.saida' do
    it 'o PDF em nota privada (há responsável) conta como saído: não segura o texto nem degrada' do
      cartao = { 'token' => 'passagem:4242:cartao:cotacao_auto:1:1' }
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent_bot,
                       private: true, content: nil, content_attributes: { 'autonomia_cartao_token' => cartao['token'] })

      expect(antes.saida(conversation, [cartao])).to eq(:pode)
    end
  end
end
