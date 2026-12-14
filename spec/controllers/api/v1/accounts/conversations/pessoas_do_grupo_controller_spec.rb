require 'rails_helper'

# #3329 — a lista de pessoas do grupo para marcar com @, e o reenvio que mantém quem foi marcado.
RSpec.describe 'Pessoas do grupo', type: :request do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_api, account: account, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => '5511900000000' })
  end
  let(:grupo) { create(:contact, account: account, identifier: '120363000000000001@g.us') }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, contact: grupo) }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:pessoas) { [{ id: '100000000000001@lid', name: 'Bruno Lima', phone_number: '+5511900000001' }] }
  let(:servico) { instance_double(Waha::PessoasDoGrupo, lista: pessoas, completa?: true) }

  before do
    account.enable_features!(Waha::RichNative::FLAG)
    create(:inbox_member, inbox: channel.inbox, user: ana)
    allow(Waha::PessoasDoGrupo).to receive(:new).and_return(servico)
  end

  def ler(conversa = conversation, quem: ana)
    get "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/pessoas_do_grupo",
        headers: quem&.create_new_auth_token, as: :json
  end

  it 'devolve as pessoas' do
    ler

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('payload' => pessoas.map(&:stringify_keys), 'complete' => true)
  end

  it 'sem login e fora da caixa, não lê' do
    [nil, create(:user, account: account, role: :agent)].each do |quem|
      ler(quem: quem)
      expect(response).to have_http_status(:unauthorized)
    end
    expect(Waha::PessoasDoGrupo).not_to have_received(:new)
  end

  it 'conversa comum, outra caixa e conta sem a flag: 404, sem falar com o motor' do
    comum = create(:conversation, account: account, inbox: channel.inbox)
    outra_caixa = create(:conversation, account: account, inbox: create(:channel_api, account: account).inbox, contact: grupo)
    create(:inbox_member, inbox: outra_caixa.inbox, user: ana)

    [comum, outra_caixa].each do |conversa|
      ler(conversa)
      expect(response).to have_http_status(:not_found)
    end
    account.disable_features!(Waha::RichNative::FLAG)
    ler
    expect(response).to have_http_status(:not_found)
    expect(Waha::PessoasDoGrupo).not_to have_received(:new)
  end

  it 'motor fora do ar: 503, e o log só tem a classe e o status' do
    allow(Rails.logger).to receive(:warn)
    allow(servico).to receive(:lista).and_raise(Waha::PessoasDoGrupo::SemResposta, 'Waha::Client::Timeout status=nil')

    ler

    expect(response).to have_http_status(:service_unavailable)
    expect(Rails.logger).to have_received(:warn)
      .with("[waha] pessoas do grupo conversation=#{conversation.id} Waha::Client::Timeout status=nil")
  end

  describe 'tentar de novo a mensagem que falhou' do
    let(:marcacoes) { [{ 'id' => '100000000000001@lid', 'text' => '@Bruno Lima' }] }

    def tentar_de_novo(conversa, **atributos)
      message = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, status: :failed,
                                 content: '@Bruno Lima oi',
                                 content_attributes: { external_error: 'erro', whatsapp_mentions: marcacoes, **atributos })
      post "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{message.id}/retry",
           headers: ana.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      message.reload
    end

    # A chave nula é o pedido de reenvio ao conector (Waha::Conexoes::Reenvio).
    it 'no grupo, mantém quem foi marcado, e o conector recebe um pedido só, com o código da pessoa' do
      pedidos = []
      allow(WebhookJob).to receive(:perform_later) { |_url, payload, tipo, **| pedidos << payload if tipo == :api_inbox_webhook }
      message = perform_enqueued_jobs(only: EventDispatcherJob) { tentar_de_novo(conversation) }
      reenvios = pedidos.select { |payload| payload[:event] == 'message_updated' && payload[:content_attributes].key?('external_error') }

      expect(message).to be_sent
      expect(message.content_attributes).to eq('external_error' => nil, 'whatsapp_mentions' => marcacoes)
      expect(reenvios.sole).to include(content: '@Bruno Lima oi')
      expect(reenvios.sole[:content_attributes]['waha_text']).to eq('@100000000000001@lid oi')
    end

    it 'a citação e a marcação ficam juntas (#3373)' do
      citada = create(:message, account: account, inbox: channel.inbox, conversation: conversation, source_id: 'WA1')

      expect(tentar_de_novo(conversation, in_reply_to: citada.id).content_attributes)
        .to eq('in_reply_to' => citada.id, 'in_reply_to_external_id' => 'WA1', 'external_error' => nil, 'whatsapp_mentions' => marcacoes)
    end

    it 'em conversa comum, a marcação não fica, como antes' do
      comum = create(:conversation, account: account, inbox: channel.inbox)

      expect(tentar_de_novo(comum).content_attributes).to eq('external_error' => nil)
    end
  end
end
