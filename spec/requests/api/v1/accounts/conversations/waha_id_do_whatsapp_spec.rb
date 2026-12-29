require 'rails_helper'

# #4262 — a mensagem ao vivo do WhatsApp passa a entrar com o id dela em `source_id`. O que já funcionava continua igual:
# citação, ✓✓, editar, apagar e o envio pelo próprio painel.
RSpec.describe 'A mensagem do WhatsApp entra com o id dela', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:conector) { create(:user, account: account, role: :administrator) }
  let(:canal) do
    create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'account_token_owner_user_id' => conector.id })
  end
  let(:conversa) { create(:conversation, inbox: canal.inbox, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages" }

  before { account.enable_features!(Waha::RichNative::FLAG) }

  def mandar(content, **dados)
    post url, params: { content: content, message_type: 'incoming', **dados }, headers: conector.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    Message.find(response.parsed_body['id'])
  end

  def eco(content, id)
    mandar(content, message_type: 'outgoing', source_id: id, content_attributes: { external_echo: true })
  end

  # O que vai ao motor para uma mensagem criada no bloco.
  def pedidos_ao_motor
    clear_enqueued_jobs
    perform_enqueued_jobs(only: EventDispatcherJob) { yield }
    enqueued_jobs.select { |job| job['job_class'] == 'WebhookJob' && job['arguments'].first == canal.webhook_url }
                 .map { |job| ActiveJob::Arguments.deserialize(job['arguments'])[1].with_indifferent_access }
                 .select { |pedido| pedido[:event] == 'message_created' }
  end

  it 'a resposta que cita acha a original pelo id do WhatsApp, mesmo sem o número dela no painel' do
    original = mandar('Qual o valor?', source_id: '3EB0A1')

    citando = mandar('E esse?', source_id: '3EB0A2', content_attributes: { waha_quote: { wa_id: '3EB0A1', body: 'Qual o valor?', from_me: false } })

    expect(citando.content_attributes['in_reply_to']).to eq(original.id)
  end

  it 'o cliente edita: muda a original, uma vez só, sem balão novo' do
    original = mandar('Quero renvar', source_id: '3EB0B1')

    mandar('Quero renovar', source_id: '3EB0B2',
                            content_attributes: { in_reply_to: original.id, waha_edit: { text: 'Quero renovar', from_me: false } })

    expect(original.reload).to have_attributes(content: 'Quero renovar', source_id: '3EB0B1')
    expect(conversa.messages.incoming.count).to eq(1)
  end

  it 'o cliente apaga: a original fica marcada, com o texto guardado' do
    original = mandar('Mandei errado', source_id: '3EB0C1')

    mandar('Apagada', message_type: 'outgoing', private: true, source_id: 'revoked_3EB0C1',
                      content_attributes: { in_reply_to: original.id, waha_revoke: { revoked_wa_id: '3EB0C1', from_me: false } })

    expect(original.reload.content).to eq('Mandei errado')
    expect(original.content_attributes).to have_key('deleted_by_contact_at')
  end

  it 'a que a equipe mandou pelo celular recebe o ✓✓ e pode ser apagada pelo painel' do
    do_celular = eco('Já te respondo', '3EB0D1')

    patch "#{url}/#{do_celular.id}", params: { status: 'read' }, headers: conector.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(do_celular.reload).to be_read

    delete "#{url}/#{do_celular.id}", headers: conector.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(do_celular.reload.content_attributes['deleted']).to be(true)
  end

  it 'a que veio do celular volta ao motor com o aviso de que já foi mandada' do
    pedidos = pedidos_ao_motor { eco('Já te respondo', '3EB0E1') }

    expect(pedidos.size).to eq(1)
    expect(pedidos.first.dig(:content_attributes, :external_echo)).to be(true)
  end

  it 'a que a equipe escreve no painel, citando a do cliente, segue sem id e vai ao motor' do
    original = mandar('Qual o valor?', source_id: '3EB0F1')
    atendente = create(:user, account: account, role: :administrator)

    pedidos = pedidos_ao_motor do
      post url, params: { content: 'São R$ 100', content_attributes: { in_reply_to: original.id } },
                headers: atendente.create_new_auth_token, as: :json
    end

    expect(response).to have_http_status(:ok)
    expect(Message.find(response.parsed_body['id']).source_id).to be_nil
    expect(pedidos.size).to eq(1)
    expect(pedidos.first[:content_attributes]).to include(in_reply_to: original.id)
    expect(pedidos.first[:content_attributes]).not_to have_key(:external_echo)
  end
end
