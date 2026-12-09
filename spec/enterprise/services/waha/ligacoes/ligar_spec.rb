require 'rails_helper'

# #3509: o atendente liga para o cliente pelo painel.
describe Waha::Ligacoes::Ligar do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:contact) do
    create(:contact, account: account, name: 'Carlos Pereira', custom_attributes: { 'waha_whatsapp_chat_id' => '5511900000001@c.us' })
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:agent) do
    create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com')
  end
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, liga?: true, ligacao_pelo_ref: nil, endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
  end

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    account.update!(locale: 'pt_BR')
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(motor).to receive(:ligar).and_return({ 'id' => 'M1', 'status' => 'ringing', 'reason' => 'calling', 'ref' => 'r1' })
    allow(ActionCable.server).to receive(:broadcast)
  end

  def ligar(ref = 'r1', quem = agent)
    described_class.new(conversation: conversation, agent: quem, ref: ref, motor: motor).ligar
  end

  def nao_ligou(motivo)
    raise_error(described_class::NaoLigou) { |erro| expect(erro.motivo).to eq(motivo) }
  end

  it 'liga para o chatId da conversa, registra quem ligou, cria a linha e devolve o áudio' do
    resposta = ligar

    expect(motor).to have_received(:ligar).with(to: '5511900000001@c.us', ref: 'r1')
    call = Call.last
    expect(call).to have_attributes(provider: 'waha', direction: 'outgoing', provider_call_id: 'M1', status: 'ringing',
                                    accepted_by_agent_id: agent.id, conversation_id: conversation.id)
    expect(call.meta).to include('ref' => 'r1')
    expect(resposta).to include(audio_url: 'wss://motor/c2y/calls/audio?token=t', call: hash_including(id: call.id, call_id: 'M1'))
    linha = Waha::Ligacoes::LinhaDaConversa.achar(inbox, 'M1')
    expect(linha.content).to eq('Ligação feita por Marina Alves')
    expect(linha.content_attributes['waha_call_summary']).to include('direcao' => 'saida', 'outcome' => 'ringing')
    expect(conversation.reload.assignee).to eq(agent)
  end

  it 'a linha fica ligada ao registro: a conversa mostra a gravação, inclusive "não gravada"' do
    ligar
    call = Call.last

    expect(call.message).to eq(Waha::Ligacoes::LinhaDaConversa.achar(inbox, 'M1'))
    Waha::Ligacoes::Gravacao.marcar!(call, estado: 'nao_gravada')
    expect(call.message.reload.push_event_data[:call]).to include(id: call.id, gravacao: hash_including('estado' => 'nao_gravada'))
  end

  describe 'o destino: só um endereço 1:1 do WhatsApp (#3509, revisão)' do
    def destino
      described_class.destino_de(conversation.reload)
    end

    before { conversation.contact_inbox.update!(source_id: SecureRandom.uuid) }

    it 'o chatId, o jid ou o @lid que a WAHA confirmou; o @s.whatsapp.net vai como @c.us' do
      expect(destino).to eq('5511900000001@c.us')

      contact.update!(custom_attributes: { 'waha_whatsapp_jid' => '5511900000001@s.whatsapp.net' })
      expect(destino).to eq('5511900000001@c.us')

      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '123456789012345@lid' })
      expect(destino).to eq('123456789012345@lid')
    end

    it 'contato criado no painel (o vínculo é um UUID) ou com o telefone trocado: liga para o telefone dele' do
      contact.update!(custom_attributes: {}, phone_number: '+5511900000002')
      allow(motor).to receive(:endereco_do_numero).with('5511900000002').and_return('5511900000002@c.us')

      expect(destino).to eq('5511900000002@c.us')
      ligar
      expect(motor).to have_received(:ligar).with(to: '5511900000002@c.us', ref: 'r1')
    end

    it 'telefone trocado com o número antigo no vínculo da caixa: liga para o telefone novo' do
      conversation.contact_inbox.update!(source_id: '5511900000001@c.us')
      contact.update!(custom_attributes: {}, phone_number: '+5511988887777')

      expect(destino).to eq('5511988887777@c.us')
    end

    it 'conversa de grupo não liga, nem se o contato do grupo tiver telefone' do
      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '120363000000000000@g.us' }, phone_number: '+5511900000009')

      expect(destino).to be_nil
    end

    it 'atributo gravado como número (sem aspas) não derruba a conferência do botão' do
      contact.update!(custom_attributes: { 'waha_whatsapp_jid' => 5_511_900_000_001 }, phone_number: '+5511900000002')

      expect(destino).to eq('5511900000002@c.us')
    end

    it 'sem endereço do WhatsApp nem telefone: o botão não aparece e não liga' do
      contact.update!(custom_attributes: {})

      expect(destino).to be_nil
      expect(described_class.disponivel?(conversation.reload)).to be(false)
      expect { ligar }.to nao_ligou('nao_ligou')
      expect(motor).not_to have_received(:ligar)
    end
  end

  describe 'o endereço real do número, perguntado ao WhatsApp antes de ligar (#3564)' do
    before { contact.update!(custom_attributes: { 'outro' => 'fica' }, phone_number: '+5511987654321') }

    # O que o motor responde à consulta do telefone do contato (só dígitos): o endereço, nil (sem WhatsApp) ou o bloco.
    def lido(resposta = nil, &bloco)
      allow(motor).to receive(:endereco_do_numero).with('5511987654321', &(bloco || proc { resposta }))
    end

    it 'celular antigo com o 9 no contato e sem o 9 no WhatsApp: liga para o que o WhatsApp devolveu e guarda no contato' do
      lido('551187654321@c.us')

      ligar

      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
      guardado = { 'waha_whatsapp_chat_id' => '551187654321@c.us', 'waha_whatsapp_jid' => '551187654321@c.us', 'outro' => 'fica' }
      expect(contact.reload.custom_attributes).to include(guardado)
      expect(described_class.destino_de(conversation.reload)).to eq('551187654321@c.us')
    end

    it 'o endereço guardado vale para a próxima ligação: não pergunta de novo' do
      lido('551187654321@c.us')
      allow(motor).to receive(:ligar).and_return({ 'id' => 'M1', 'status' => 'ringing' }, { 'id' => 'M2', 'status' => 'ringing' })
      ligar
      Call.last.update!(status: 'completed')

      described_class.new(conversation: conversation.reload, agent: agent, ref: 'r2', motor: motor).ligar

      expect(motor).to have_received(:endereco_do_numero).once
      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r2')
    end

    it 'o WhatsApp devolve um @lid: liga para ele e guarda como lid' do
      lido('123456789012345@lid')

      ligar

      expect(motor).to have_received(:ligar).with(to: '123456789012345@lid', ref: 'r1')
      guardado = { 'waha_whatsapp_chat_id' => '123456789012345@lid', 'waha_whatsapp_lid' => '123456789012345@lid' }
      expect(contact.reload.custom_attributes).to include(guardado)
    end

    it 'contato com o @lid que a WAHA já confirmou: liga para ele sem perguntar' do
      contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '123456789012345@lid' })
      lido('5511987654321@c.us')

      ligar

      expect(motor).to have_received(:ligar).with(to: '123456789012345@lid', ref: 'r1')
      expect(motor).not_to have_received(:endereco_do_numero)
    end

    it 'o número não tem WhatsApp: não liga, não guarda nada e não gasta a vez do limite' do
      lido(nil)
      Waha::Ligacoes::Limite.new(inbox).mudar!(1)

      expect { ligar }.to nao_ligou('sem_whatsapp')

      expect(motor).not_to have_received(:ligar)
      expect(Call.count).to eq(0)
      expect(contact.reload.custom_attributes).to eq('outro' => 'fica')
      limite = Waha::Ligacoes::Limite.new(inbox)
      expect(limite.reservar('depois')).to be(true)
      limite.liberar('depois')
    end

    it 'a caixa está desconectada (o motor responde 422 na consulta): diz isso, para o cartão levar a reconectar' do
      lido { raise Waha::Client::Error.new('x', status: 422) }

      expect { ligar }.to nao_ligou('caixa_desconectada')
      expect(motor).to have_received(:endereco_do_numero).once
      expect(motor).not_to have_received(:ligar)
    end

    it 'o motor falhou na consulta: tenta mais uma vez sozinho e liga' do
      respostas = [:erro, '551187654321@c.us']
      lido do
        resposta = respostas.shift
        raise Waha::Client::Error.new('x', status: 502) if resposta == :erro

        resposta
      end

      ligar

      expect(motor).to have_received(:endereco_do_numero).twice
      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
    end

    it 'o motor falhou duas vezes, ou respondeu fora do formato: não ligou (o cartão oferece Tentar de novo), sem registro' do
      lido { raise Waha::Client::Error.new('x', status: 502) }
      expect { ligar }.to nao_ligou('nao_ligou')
      expect(motor).to have_received(:endereco_do_numero).twice

      lido { raise Waha::Client::InvalidResponse, 'x' }
      expect { ligar }.to nao_ligou('nao_ligou')

      expect(motor).not_to have_received(:ligar)
      expect(Call.count).to eq(0)
    end

    it 'o motor não respondeu no prazo: não ligou, sem esperar outra vez (o pedido do painel tem 15 s)' do
      lido { raise Waha::Client::Timeout, 'x' }

      expect { ligar }.to nao_ligou('nao_ligou')
      expect(motor).to have_received(:endereco_do_numero).once
      expect(motor).not_to have_received(:ligar)
    end

    it 'o motor devolveu um endereço que não é de uma pessoa (grupo): não liga, não guarda nem pergunta de novo' do
      lido('120363000000000000@g.us')

      expect { ligar }.to nao_ligou('nao_ligou')
      expect(motor).to have_received(:endereco_do_numero).once
      expect(motor).not_to have_received(:ligar)
      expect(contact.reload.custom_attributes).to eq('outro' => 'fica')
    end

    it 'a consulta demorou: guarda o endereço e não liga neste pedido (tentar_ja); o pedido repetido liga sem perguntar' do
      lido('551187654321@c.us')
      stub_const("#{described_class}::CONSULTA_QUE_AINDA_LIGA", -1)

      expect { ligar }.to nao_ligou('tentar_ja')
      expect(motor).not_to have_received(:ligar)
      expect(contact.reload.custom_attributes['waha_whatsapp_chat_id']).to eq('551187654321@c.us')

      described_class.new(conversation: conversation.reload, agent: agent, ref: 'r1', motor: motor).ligar
      expect(motor).to have_received(:endereco_do_numero).once
      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
    end

    it 'cancelou no cartão durante a consulta: não liga, e o endereço achado fica no contato' do
      lido do
        described_class.desistir!(agent: agent, ref: 'r1')
        '551187654321@c.us'
      end

      expect { ligar }.to nao_ligou('cancelada')
      expect(motor).not_to have_received(:ligar)
      expect(contact.reload.custom_attributes['waha_whatsapp_chat_id']).to eq('551187654321@c.us')
    end

    it 'o motor falhou na primeira vez e o atendente cancelou antes da repetição: não liga de novo' do
      lido('551187654321@c.us')
      allow(motor).to receive(:ligar) do
        described_class.desistir!(agent: agent, ref: 'r1')
        raise Waha::Client::Error.new('x', status: 502)
      end

      expect { ligar }.to nao_ligou('cancelada')
      expect(motor).to have_received(:ligar).once
    end

    it 'o cancelamento vale só para aquele pedido daquele atendente' do
      outro = create(:user, account: account, role: :agent)
      described_class.desistir!(agent: agent, ref: 'r9')
      described_class.desistir!(agent: outro, ref: 'r1')
      lido('551187654321@c.us')

      ligar

      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
    end

    it 'o telefone foi trocado durante a consulta: liga, mas não guarda o endereço do número velho no contato' do
      lido do
        Contact.find(contact.id).update!(phone_number: '+5511900000003', custom_attributes: { 'outro' => 'fica' })
        '551187654321@c.us'
      end

      ligar

      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
      expect(contact.reload.custom_attributes).to eq('outro' => 'fica')
    end

    # O banco aceita o mesmo e-mail com outra caixa de letra; a validação do Contact, não.
    it 'contato antigo que não passa nas validações (e-mail repetido): liga mesmo assim, sem guardar' do
      create(:contact, account: account, email: 'repetido@example.com')
      contact.update_column(:email, 'Repetido@example.com') # rubocop:disable Rails/SkipsModelValidations
      lido('551187654321@c.us')

      ligar

      expect(motor).to have_received(:ligar).with(to: '551187654321@c.us', ref: 'r1')
      expect(contact.reload.custom_attributes).to eq('outro' => 'fica')
    end
  end

  it 'toque duplo (mesmo ref): devolve a mesma ligação sem chamar o motor de novo' do
    ligar
    expect { ligar }.not_to change(Call, :count)

    expect(motor).to have_received(:ligar).once
  end

  it 'não troca quem já cuida da conversa' do
    colega = create(:user, account: account, role: :agent)
    conversation.update!(assignee: colega)

    ligar

    expect(conversation.reload.assignee).to eq(colega)
  end

  it 'com outra ligação em curso deste atendente, não liga e diz qual' do
    outra = create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C0',
                          status: 'in_progress', accepted_by_agent: agent)

    expect { ligar('r2') }.to raise_error(described_class::NaoLigou) { |erro| expect(erro).to have_attributes(motivo: 'em_ligacao', ligacao: outra) }
    expect(motor).not_to have_received(:ligar)
  end

  it 'duas abas do mesmo atendente ao mesmo tempo: a segunda não passa pela conferência junto' do
    chave = "waha:ligacao:ligar:agente:#{agent.id}"
    Redis::Alfred.set(chave, 'outra-aba', nx: true, ex: 90)

    expect { ligar('r2') }.to nao_ligou('em_ligacao')
    expect(motor).not_to have_received(:ligar)
  ensure
    Redis::Alfred.delete(chave)
  end

  it 'limite: a vez reservada por outro atendente no último lugar do dia conta; a própria vez sai depois de registrar' do
    limite = Waha::Ligacoes::Limite.new(inbox)
    limite.mudar!(2)
    expect(limite.reservar('de-um-colega')).to be(true)

    ligar
    colega = create(:user, account: account, role: :agent)
    expect { ligar('r2', colega) }.to nao_ligou('limite')

    limite.liberar('de-um-colega')
    expect(Redis::Alfred.with { |conn| conn.zcard("waha:ligacao:limite:reservas:#{inbox.id}") }).to eq(0)
  end

  it 'limite da caixa esgotado: não liga' do
    Waha::Ligacoes::Limite.new(inbox).mudar!(1)
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C0',
                  direction: :outgoing, status: 'completed')

    expect { ligar }.to nao_ligou('limite')
    expect(motor).not_to have_received(:ligar)
  end

  it 'sem o motor que liga, sem a chave da caixa ou para um grupo: não liga' do
    allow(motor).to receive(:liga?).and_return(false)
    expect { ligar }.to nao_ligou('nao_ligou')

    allow(motor).to receive(:liga?).and_return(true)
    channel.update!(additional_attributes: channel.additional_attributes.merge('c2y_calls' => false))
    expect { ligar }.to nao_ligou('nao_ligou')

    channel.update!(additional_attributes: channel.additional_attributes.merge('c2y_calls' => true))
    contact.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '120363000000000000@g.us' })
    expect { ligar }.to nao_ligou('nao_ligou')
    expect(motor).not_to have_received(:ligar)
  end

  it 'o motor diz que o número não tem WhatsApp ou que a caixa está desconectada: nada é registrado' do
    allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 404))
    expect { ligar }.to nao_ligou('sem_whatsapp')

    allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 409))
    expect { ligar }.to nao_ligou('caixa_desconectada')

    expect(Call.count).to eq(0)
    expect(conversation.messages.where(message_type: :activity).count).to eq(0)
  end

  it 'erro do motor antes de chamar o cliente: tenta mais uma vez sozinho' do
    respostas = [:erro, { 'id' => 'M1', 'status' => 'ringing' }]
    allow(motor).to receive(:ligar) do
      resposta = respostas.shift
      raise Waha::Client::Error.new('x', status: 502) if resposta == :erro

      resposta
    end

    ligar

    expect(motor).to have_received(:ligar).twice
    expect(Call.last.provider_call_id).to eq('M1')
  end

  it 'erro do motor duas vezes: não ligou, sem registro' do
    allow(motor).to receive(:ligar).and_raise(Waha::Client::Error.new('x', status: 502))

    expect { ligar }.to nao_ligou('nao_ligou')
    expect(motor).to have_received(:ligar).twice
    expect(Call.count).to eq(0)
  end

  it 'o POST estourou o tempo: acha a ligação pelo ref antes de tentar de novo' do
    allow(motor).to receive(:ligar).and_raise(Waha::Client::Timeout.new('x'))
    allow(motor).to receive(:ligacao_pelo_ref).with('r1').and_return({ 'id' => 'M1', 'status' => 'ringing', 'ref' => 'r1' })

    ligar

    expect(motor).to have_received(:ligar).once
    expect(Call.last.provider_call_id).to eq('M1')
  end

  it 'o POST estourou o tempo e a consulta também falhou: tenta uma vez mais e desiste sem erro de servidor' do
    allow(motor).to receive(:ligar).and_raise(Waha::Client::Timeout.new('x'))
    allow(motor).to receive(:ligacao_pelo_ref).and_raise(Waha::Client::Timeout.new('x'))

    expect { ligar }.to nao_ligou('nao_ligou')
    expect(motor).to have_received(:ligar).twice
  end

  describe 'o motor andou antes de o registro ser gravado (#3509, revisão)' do
    before { account.enable_features!('ligacoes_no_painel') }

    it 'o POST estourou o tempo e a ligação achada pelo ref já foi atendida: registro em curso, linha atendida' do
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Timeout.new('x'))
      allow(motor).to receive(:ligacao_pelo_ref)
        .and_return({ 'id' => 'M1', 'status' => 'in_progress', 'answeredAt' => 1_700_000_000, 'ref' => 'r1' })

      resposta = ligar

      expect(Call.last).to have_attributes(status: 'in_progress', started_at: Time.zone.at(1_700_000_000))
      expect(resposta[:call]).to include(estado: 'in_progress')
      expect(Waha::Ligacoes::LinhaDaConversa.achar(inbox, 'M1').content_attributes['waha_call_summary']).to include('outcome' => 'accepted')
    end

    it 'o POST estourou o tempo e a ligação achada pelo ref já acabou (ocupado): fim registrado, sem áudio' do
      allow(motor).to receive(:ligar).and_raise(Waha::Client::Timeout.new('x'))
      allow(motor).to receive(:ligacao_pelo_ref).and_return({ 'id' => 'M1', 'status' => 'no_answer', 'reason' => 'busy', 'ref' => 'r1' })

      resposta = ligar

      expect(Call.last).to have_attributes(status: 'no_answer', end_reason: 'busy')
      expect(resposta).to include(audio_url: nil, call: hash_including(estado: 'no_answer', end_reason: 'busy'))
      expect(Waha::Ligacoes::LinhaDaConversa.achar(inbox, 'M1').content_attributes['waha_call_summary'])
        .to include('outcome' => 'missed', 'motivo' => 'ocupado')
    end

    it 'o aviso do motor chegou antes do registro: é aplicado quando o registro é gravado' do
      allow(motor).to receive(:ligar) do
        evento = { 'id' => 'M1', 'direction' => 'outgoing', 'status' => 'in_progress', 'answeredAt' => 1_700_000_000 }
        Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform
        { 'id' => 'M1', 'status' => 'ringing', 'reason' => 'calling', 'ref' => 'r1' }
      end

      resposta = ligar

      expect(Call.last).to have_attributes(status: 'in_progress', started_at: Time.zone.at(1_700_000_000))
      expect(resposta[:call]).to include(estado: 'in_progress')
    end
  end
end
