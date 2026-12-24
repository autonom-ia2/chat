require 'rails_helper'

# #4147: a ficha passa para outro WhatsApp enquanto a IA escreve sobre o seguro. A resposta não sai para o número novo, por nenhum caminho
# de entrega, e ninguém fica parado: o turno é refeito, ou a equipe assume. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Operate::Responder, :aggregate_failures, :um_turno do
  include_context 'with crm responsible agent'

  let(:humanizado) { 'false' }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:do_numero) { '5511900000031@c.us' }
  let(:codigo) { '700000000001@lid' }
  let(:contact) do
    create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => do_numero, 'waha_whatsapp_jid' => do_numero,
                                                            'waha_whatsapp_lid' => codigo })
  end
  let(:destino) { Autonomia::Agents::Operate::DestinoDoSeguro }
  let(:mudou) { have_attributes(status: :silenced, error: 'destino_mudou') }
  let(:perguntas) { [] }
  let(:do_seguro) { 'Seu seguro vale até 10 de março.' }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_HUMANIZE_DELIVERY: humanizado, AI_AGENT_MEDIA: 'false') { example.run }
  end

  before do
    contrato!
    clear_enqueued_jobs
  end

  after { Redis::Alfred.scan_each(match: 'autonomia:destino_do_seguro:*') { |chave| Redis::Alfred.delete(chave) } }

  # consulta: o turno mostrou os seguros, e guardou para onde e quando. durante: o que acontece enquanto a IA escreve.
  def ia_escreve!(consulta: true, durante: nil)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |delivery:, query:, **|
      perguntas << query
      resposta = instance_double(Autonomia::Agents::Answerer)
      allow(resposta).to receive(:answer) do
        if consulta
          delivery.seguro_para!
          Carteira::Confirmacao.mostrou?(conversation.contact_inbox, account)
          travel 1.second # o job roda com o relógio parado
        end
        durante&.call
        Autonomia::Agents::AnswerResult.new(reply: do_seguro, confidence: 0.9, handoff: { should: false, reason: nil }, used_knowledge: [],
                                            answered_from_knowledge: false)
      end
      resposta
    end
  end

  def outro_whatsapp!(final = '99')
    Contact.find(contact.id).update!(custom_attributes: { 'waha_whatsapp_chat_id' => "55119000000#{final}@c.us" })
  end

  # O mesmo WhatsApp, que passa a ser chamado pelo código.
  def pelo_codigo! = Waha::ContactChatId.store!(Contact.find(contact.id), codigo)

  def turno! = gatilho(cliente_escreve('Até quando vale meu seguro?'))
  def com_a_equipe = be_bot_handoff_waiting

  it 'o mesmo WhatsApp mudou de endereço: o turno é refeito com a mesma pergunta, e responde' do
    trocas = 0
    ia_escreve!(durante: -> { pelo_codigo! if (trocas += 1) == 1 })
    turno!
    rodar_turno!

    expect(trocas).to eq(2)
    expect(perguntas).to all(include('Até quando vale meu seguro?'))
    expect(respostas.sole.content).to eq(do_seguro)
    expect(conversation.reload).not_to com_a_equipe
  end

  it 'passou a outro número: quem perguntou não é quem lê, nada sai, e a equipe assume' do
    ia_escreve!(durante: -> { outro_whatsapp! })
    turno!
    rodar_turno!

    expect(perguntas.size).to eq(1)
    expect(respostas).to be_empty
    expect(conversation.reload).to com_a_equipe
  end

  it 'mudou de novo no turno refeito: nada sai, e a equipe assume' do
    trocas = 0
    ia_escreve!(durante: -> { (trocas += 1) == 1 ? pelo_codigo! : outro_whatsapp! })
    turno!
    rodar_turno!

    expect(trocas).to eq(2)
    expect(respostas).to be_empty
    expect(conversation.reload).to com_a_equipe
  end

  it 'a resposta tirada do que já estava na conversa, sem consulta nova, também não sai para o número novo' do
    Carteira::Confirmacao.mostrou?(conversation.contact_inbox, account)
    ia_escreve!(consulta: false, durante: -> { outro_whatsapp! })

    expect(described_class.new(conversation: conversation, agent_inbox: vinculo_da_porta,
                               reply_to_message_id: cliente_escreve('E o valor?').id).perform).to mudou
    expect(respostas).to be_empty
  end

  it 'o turno que não falou de seguro responde como sempre' do
    ia_escreve!(consulta: false, durante: -> { outro_whatsapp! })
    turno!
    rodar_turno!

    expect(respostas.sole.content).to eq(do_seguro)
  end

  it 'a resposta em voz não sai' do
    ia_escreve!(durante: -> { outro_whatsapp! })
    responder = described_class.new(conversation: conversation, agent_inbox: vinculo_da_porta, reply_to_message_id: cliente_escreve('Oi').id)
    allow(responder).to receive_messages(voice_reply_applies?: true, synthesize_audio: 'audio')

    expect(responder.perform).to mudou
    expect(respostas).to be_empty
  end

  context 'with the answer in pieces' do
    let(:humanizado) { 'true' }

    it 'os pedaços levam a marca da consulta, sem o número' do
      ia_escreve!
      turno!
      rodar_turno!

      meta = ActiveJob::Arguments.deserialize(jobs_de(UmTurnoHelper::CHUNK_JOB).sole[:args]).last
      expect(meta[destino::META]).to eq(destino.marca(conversation.reload))
      expect(meta.to_json).not_to include('5511900000031')
    end
  end

  it 'no turno de um evento, o silêncio volta com o motivo, e o job dele tenta de novo' do
    evento = instance_double(Autonomia::Agents::Tools::Evento, tipo: 'conclusao', run: nil, nota_do_sistema: 'A apólice foi lida.',
                                                               marca: 'evento:1', publicado?: false)
    ia_escreve!(durante: -> { outro_whatsapp! })
    turno = Autonomia::Agents::Operate::ResponderAoEvento.new(conversation: conversation, agent_inbox: vinculo_da_porta, evento: evento)

    expect(turno.perform).to mudou
    expect(respostas).to be_empty
    expect(Autonomia::Agents::Voz::DepoisDaLigacaoJob::FALHAS).to include('destino_mudou')
  end

  it 'no turno da passagem, que não tem mensagem para refazer, a equipe assume' do
    passagem = instance_double(Crm::Passagem, id: 7, em: Time.current)
    allow(Autonomia::Agents::Operate::AoReceberPassagem).to receive_messages(pendente: nil, contexto: nil)
    ia_escreve!(durante: -> { outro_whatsapp! })
    conversation.update!(ai_assignee: porta)
    turno = Autonomia::Agents::Operate::ResponderAPassagem.new(conversation: conversation, agent_inbox: vinculo_da_porta, passagem: passagem)

    expect(turno.perform).to mudou
    expect(respostas).to be_empty
    expect(conversation.reload).to com_a_equipe
  end
end
