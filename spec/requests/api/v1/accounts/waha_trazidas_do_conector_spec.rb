require 'rails_helper'

# #3326 — a rota por onde o conector entrega o histórico. Cada caso do "não pode": repetir, entrar sem ser pedido, entrar por
# quem não é o conector.
RSpec.describe 'Histórico entregue pelo conector do WhatsApp', :aggregate_failures, type: :request do
  include_context 'with caixa que voltou'

  let!(:trazida) { trazida_em_andamento }
  let(:do_conector) { { api_access_token: dono.access_token.token } }
  let(:ontem) { agora - 1.day }

  def endereco(inbox: caixa, id: trazida.id, passo: 'mensagens')
    "/api/v1/accounts/#{inbox.account_id}/waha_inboxes/#{inbox.id}/trazidas/#{id}/#{passo}"
  end

  def entregar(mensagem, headers: do_conector, arquivos: nil, run: trazida.rodada, **onde)
    post endereco(**onde), params: { run: run, message_content: mensagem.to_json, attachments: arquivos }.compact, headers: headers
    response.parsed_body
  end

  def terminar_de_ler(**dados)
    post endereco(passo: 'fim'), params: { run: trazida.rodada, **dados }, headers: do_conector, as: :json
  end

  def foto
    Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png')
  end

  describe 'o que entra' do
    it 'a recebida e a nossa entram com a data e o lado delas, e o painel devolve os números para o conector guardar' do
      recebida = entregar(do_historico('A1', hora: ontem, texto: 'Quero renovar'))
      nossa = entregar(do_historico('A2', hora: ontem + 1.minute, texto: 'Claro!', nossa: true))

      expect(response).to have_http_status(:ok)
      mensagens = Message.importadas(trazida.id).reorder(:created_at).to_a
      expect(mensagens.map { |m| [m.message_type, m.content, m.created_at, m.source_id] })
        .to eq([['incoming', 'Quero renovar', ontem, "false_#{chat}_A1"], ['outgoing', 'Claro!', ontem + 1.minute, "true_#{chat}_A2"]])
      expect([recebida, nossa].map { |corpo| corpo['message_id'] }).to eq(mensagens.map(&:id))
      expect(recebida).to include('resultado' => 'criada', 'motivo' => nil, 'continuar' => true, 'created_at' => ontem.to_i,
                                  'conversation_id' => mensagens.first.conversation.display_id, 'esperar_ms' => be_between(100, 5000))
      expect(trazida.reload).to have_attributes(trazidas: 2, ja_existiam: 0, falharam: 0, chegou_em: ontem + 1.minute,
                                                chegou_id: "true_#{chat}_A2")
    end

    it 'o arquivo vem junto, e o que o WhatsApp não guarda mais vira aviso, dos dois lados' do
      com_foto = entregar(do_historico('F1', hora: ontem, texto: nil), arquivos: [foto])
      falta = { 'kind' => 'image', 'caption' => nil }
      faltou = [false, true].map.with_index do |nossa, i|
        entregar(do_historico("F#{i + 2}", hora: ontem + 1.minute, texto: nil, nossa: nossa, media_missing: falta))
      end

      expect(Message.find(com_foto['message_id']).attachments.map(&:file_type)).to eq(['image'])
      avisos = Message.find(faltou.map { |corpo| corpo['message_id'] })
      aviso = Waha::RichNative::Inbound::MediaFailed.notice(account, 'image')
      expect(avisos.map { |m| [m.message_type, m.content] }).to contain_exactly(['incoming', aviso], ['outgoing', aviso])
      expect(trazida.reload).to have_attributes(trazidas: 3, sem_arquivo: 2, falharam: 0)
    end

    it 'a citação aponta para a mensagem original, e a que não está aqui leva o trecho do celular' do
      original = entregar(do_historico('Q1', hora: ontem, texto: 'Segunda ou terça?', nossa: true))
      resposta = entregar(do_historico('Q2', hora: ontem + 1.minute, texto: 'Terça', quote: { wa_id: "true_#{chat}_Q1", body: 'Segunda ou terça?' }))
      sem_alvo = entregar(do_historico('Q3', hora: ontem + 2.minutes, quote: { wa_id: "true_#{chat}_ZZ", body: 'Frase antiga', from_me: true }))

      expect(Message.find(resposta['message_id']).content_attributes['in_reply_to']).to eq(original['message_id'])
      expect(Message.find(sem_alvo['message_id']).content_attributes[Waha::RichNative::Inbound::Quote::KEY])
        .to include('content' => 'Frase antiga', 'unverified' => true)
    end
  end

  describe 'não repete' do
    it 'o mesmo id duas vezes: uma mensagem, e a segunda responde que já existia' do
      primeira = entregar(do_historico('R1', hora: ontem))
      segunda = entregar(do_historico('R1', hora: ontem))

      expect(segunda).to include('resultado' => 'ja_existia', 'message_id' => primeira['message_id'], 'continuar' => true)
      expect(Message.where(inbox_id: caixa.id).count).to eq(1)
      expect(trazida.reload).to have_attributes(trazidas: 1, ja_existiam: 1)
    end

    it 'a mesma mensagem com outro nome do chat, ou só com o id curto, também já existia, e a original não muda' do
      conversa = conversa_da_caixa
      ids = ['3EB0AA', 'true_99887766554433@lid_3EB0BB']
      antes = ids.map { |id| ao_vivo(conversa, :outgoing, hora: ontem, source_id: id).reload.attributes }
      contato = { chat_id: chat, lid: '99887766554433@lid', phone_number: '+5511900000010' }

      respostas = %w[3EB0AA 3EB0BB].map { |id| entregar(do_historico(id, hora: ontem, nossa: true, contact: contato)) }

      expect(respostas.pluck('resultado')).to eq(%w[ja_existia ja_existia])
      expect(Message.where(inbox_id: caixa.id).reorder(:id).map(&:attributes)).to eq(antes)
    end
  end

  describe 'o que é recusado, sem parar a importação' do
    it 'grupo só entra quando a pessoa pediu' do
      grupo = do_historico('G1', hora: ontem, quem: '120363000000000001@g.us')
      expect(entregar(grupo)).to include('resultado' => 'recusada', 'motivo' => 'grupo', 'continuar' => true)

      trazida.update!(com_grupos: true)
      expect(entregar(grupo)).to include('resultado' => 'criada')
      expect(trazida.reload).to have_attributes(trazidas: 1, falharam: 0)
    end

    it 'status, lista de transmissão, canal e data fora do período não entram e não contam como falta' do
      fora = [do_historico('S1', hora: ontem, quem: 'status@broadcast'), do_historico('S2', hora: ontem, quem: '1200000001@newsletter'),
              do_historico('S3', hora: caiu - 1.second), do_historico('S4', hora: voltou + 1.second)]

      expect(fora.map { |mensagem| entregar(mensagem)['motivo'] }).to eq(%w[canal canal fora_do_periodo fora_do_periodo])
      expect(Message.where(inbox_id: caixa.id)).to be_empty
      # O ponto de parada anda com o que está no período, mesmo recusado: continuar não relê isso.
      expect(trazida.reload).to have_attributes(trazidas: 0, falharam: 0, chegou_em: ontem)
    end

    it 'a mensagem sem nada dentro conta como falta, e as próximas continuam entrando' do
      expect(entregar(do_historico('V1', hora: ontem, texto: nil))).to include('resultado' => 'recusada', 'motivo' => 'vazia')
      expect(entregar(do_historico('V2', hora: ontem))).to include('resultado' => 'criada')
      expect(trazida.reload).to have_attributes(trazidas: 1, falharam: 1)
    end

    it 'o pacote que não é uma mensagem é recusado' do
      ['isto não é json', '[]'].each do |texto|
        post endereco, params: { run: trazida.rodada, message_content: texto }, headers: do_conector
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(Message.where(inbox_id: caixa.id)).to be_empty
    end
  end

  describe 'quem pode entregar' do
    def expect_recusa(status, **opcoes)
      expect { entregar(do_historico('P1', hora: ontem), **opcoes) }.not_to change(Message, :count)
      expect(response).to have_http_status(status)
    end

    it 'só o token do dono do conector: nem outro administrador, nem atendente, nem robô, nem a sessão do dono no painel' do
      outro = create(:user, account: account, role: :administrator)
      atendente = create(:user, account: account, role: :agent)
      create(:inbox_member, inbox: caixa, user: atendente)
      robo = create(:agent_bot, account: account)
      create(:agent_bot_inbox, inbox: caixa, agent_bot: robo)

      [outro, atendente].each { |pessoa| expect_recusa(:forbidden, headers: { api_access_token: pessoa.access_token.token }) }
      expect_recusa(:forbidden, headers: dono.create_new_auth_token)
      expect_recusa(:unauthorized, headers: { api_access_token: robo.access_token.token })
      expect_recusa(:unauthorized, headers: {})
    end

    it 'caixa sem o dono gravado: ninguém' do
      canal.update!(additional_attributes: canal.additional_attributes.except('account_token_owner_user_id'))
      expect_recusa(:forbidden)
    end

    it 'a importação de outra caixa, de outra conta ou que não existe não é achada' do
      outra_caixa = caixa_do_motor(account, dono, sessao: '5511900000002').inbox
      outra_conta = create(:account)
      create(:account_user, account: outra_conta, user: dono, role: :administrator)
      de_outra_conta = caixa_do_motor(outra_conta, dono, sessao: '5511900000003').inbox

      expect_recusa(:not_found, inbox: outra_caixa)
      expect_recusa(:not_found, inbox: de_outra_conta)
      expect_recusa(:not_found, id: trazida.id + 1)
    end

    it 'caixa API que não é do WhatsApp por QR Code: não' do
      outro_canal = create(:channel_api, account: account)
      expect_recusa(:unprocessable_entity, inbox: outro_canal.inbox)
    end

    it 'importação na fila, terminada ou que já parou de receber: o conector para na primeira' do
      [{ situacao: :fila }, { situacao: :pronta }, { situacao: :parou }, { situacao: :falhou }, { situacao: :desfeita },
       { situacao: :trazendo, desfecho: 'pronta' }].each do |estado|
        trazida.update!(estado)
        expect_recusa(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => 'encerrada', 'continuar' => false)
      end
    end
  end

  it 'a leitura de antes de a pessoa continuar não entrega nem encerra a nova' do
    antiga = trazida.rodada
    trazida.update!(comecou_em: agora + 10.minutes)

    expect { entregar(do_historico('W1', hora: ontem), run: antiga) }.not_to change(Message, :count)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'encerrada', 'continuar' => false)
    terminar_de_ler(run: antiga, result: 'done')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(trazida.reload.desfecho).to be_nil

    expect(entregar(do_historico('W1', hora: ontem))).to include('resultado' => 'criada')
  end

  it 'a mensagem do cliente não vai para o log do painel' do
    filtro = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(filtro.filter('message_content' => 'Meu CPF é este')).to eq('message_content' => '[FILTERED]')
  end

  describe 'o fim' do
    it 'guarda como terminou e soma o que o conector contou, e nada mais entra' do
      entregar(do_historico('E1', hora: ontem))

      expect { terminar_de_ler(result: 'done', failed: 3, already_there: 7) }.to have_enqueued_job(Waha::Trazidas::ArrumarJob).with(trazida.id)

      expect(response).to have_http_status(:ok)
      expect(trazida.reload).to have_attributes(situacao: 'trazendo', desfecho: 'pronta', trazidas: 1, falharam: 3, ja_existiam: 7)
      expect { entregar(do_historico('E2', hora: ontem)) }.not_to change(Message, :count)
    end

    it 'repetido, não conta de novo nem muda como terminou' do
      terminar_de_ler(result: 'stopped', reason: 'session_disconnected', failed: 1)

      expect { terminar_de_ler(result: 'done', failed: 9) }.not_to have_enqueued_job(Waha::Trazidas::ArrumarJob)

      expect(response).to have_http_status(:ok)
      expect(trazida.reload).to have_attributes(desfecho: 'parou', erro: 'session_disconnected', falharam: 1)
    end

    it 'só guarda motivo conhecido, e recusa um fim que não existe' do
      terminar_de_ler(result: 'sei lá')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(trazida.reload.desfecho).to be_nil

      terminar_de_ler(result: 'failed', reason: 'erro com o telefone 5511900000010')
      expect(trazida.reload).to have_attributes(desfecho: 'falhou', erro: nil)
    end
  end
end
