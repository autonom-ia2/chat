require 'rails_helper'

# #3329 — a lista de pessoas do grupo para marcar com @, e o reenvio que mantém quem foi marcado.
RSpec.describe 'Pessoas do grupo', type: :request do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => '5511900000000' }) }
  let(:grupo) { create(:contact, account: account, identifier: '120363000000000001@g.us') }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, contact: grupo) }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:pessoas) { [{ id: '100000000000001@lid', name: 'Bruno Lima', phone_number: '+5511900000001' }] }
  let(:servico) { instance_double(Waha::PessoasDoGrupo, lista: pessoas) }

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
    expect(response.parsed_body).to eq('payload' => pessoas.map(&:stringify_keys))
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

    def tentar_de_novo(conversa)
      message = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, status: :failed,
                                 content: '@Bruno Lima oi', content_attributes: { external_error: 'erro', whatsapp_mentions: marcacoes })
      post "/api/v1/accounts/#{account.id}/conversations/#{conversa.display_id}/messages/#{message.id}/retry",
           headers: ana.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      message.reload
    end

    it 'no grupo, mantém quem foi marcado e tira o erro' do
      message = tentar_de_novo(conversation)

      expect(message).to be_sent
      expect(message.content_attributes).to eq('whatsapp_mentions' => marcacoes)
    end

    it 'em conversa comum, limpa tudo, como antes' do
      expect(tentar_de_novo(create(:conversation, account: account, inbox: channel.inbox)).content_attributes).to eq({})
    end
  end
end
