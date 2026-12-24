require 'rails_helper'

# Seus posts F2 (#2305): o post e os comentários dele. Atrás das flags `seus_posts` e `seus_posts_comentarios` (404 sem
# qualquer uma, sem chamar a Meta); ids fora do formato da Graph, 404. O administrador manda o privado e recebe o
# caminho da conversa. O acesso por função está em spec/enterprise/requests/seus_posts_comentarios_access_spec.rb.
RSpec.describe 'Seus posts: comentários de cada post', type: :request do
  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:admin) { account_and_user.last }
  let(:ig_id) { '17841400000000001' }
  let(:post_id) { '17900000000000001' }
  let(:comment_id) { '18000000000000001' }
  let(:ig) { 'https://graph.instagram.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let!(:canal) { create(:channel_instagram, account: account, instagram_id: ig_id, provider_name: 'lojaexemplo') }
  let(:base) { "/api/v1/accounts/#{account.id}/seus_posts/posts/#{post_id}" }
  let(:perfil) { "instagram-#{canal.id}" }

  before do
    Rails.cache.clear
    account.enable_features!('seus_posts', 'seus_posts_comentarios')
    allow(SeusPosts::Posts).to receive(:para).and_return(
      instance_double(SeusPosts::PostsInstagram, perform: { status: 'ok', posts: [{ id: post_id, created_time: 1.day.ago.iso8601 }],
                                                            normal: {} })
    )
    # Quem espera no post: a mesma contagem do cartão da lista (SeusPosts::Esperando).
    allow(SeusPosts::Esperando).to receive(:new).and_return(
      instance_double(SeusPosts::Esperando, perform: { status: 'ok', pendentes: { post_id => { ids: %w[18000000000000001], mais: true } } })
    )
  end

  it 'sem a flag seus_posts_comentarios: 404, sem ler os posts' do
    account.disable_features!('seus_posts_comentarios')

    get base, params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(SeusPosts::Posts).not_to have_received(:para)
  end

  it 'id fora do formato da Graph: 404, sem ler os posts' do
    %w[17900000000000001x 1_2_3 _1].each do |id|
      get "/api/v1/accounts/#{account.id}/seus_posts/posts/#{id}", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
    expect(SeusPosts::Posts).not_to have_received(:para)
  end

  it 'sem a permissão de ler comentários: o post vem, e os comentários dizem needs_permission' do
    stub_request(:get, %r{#{ig}/#{post_id}/comments})
      .to_return(status: 403, headers: json, body: { error: { code: 10, message: 'x' } }.to_json)

    get base, params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['comments']).to include('status' => 'needs_permission', 'reason' => 'permission')
    expect(response.parsed_body['can_manage']).to be(true)
  end

  it 'com o login vencido: needs_permission com o motivo login (#4093)' do
    stub_request(:get, %r{#{ig}/#{post_id}/comments})
      .to_return(status: 401, headers: json, body: { error: { code: 190, message: 'x' } }.to_json)

    get base, params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['comments']).to include('status' => 'needs_permission', 'reason' => 'login')
  end

  it 'com o login vencido já na lista de posts: sem o post, com o motivo login (#4093)' do
    allow(SeusPosts::Posts).to receive(:para).and_return(
      instance_double(SeusPosts::PostsInstagram, perform: { status: 'needs_permission', reason: 'login' })
    )

    get base, params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'needs_permission', 'reason' => 'login')
    expect(response.parsed_body).not_to have_key('post')
  end

  def stub_comentario
    stub_request(:get, %r{#{ig}/#{comment_id}\?}).to_return(
      status: 200, headers: json,
      body: { id: comment_id, timestamp: 1.hour.ago.iso8601, from: { id: '501', username: 'carla.dias' }, media: { id: post_id } }.to_json
    )
  end

  def headers
    admin.create_new_auth_token
  end

  it 'Meta fora só nos comentários: o post vem, e os comentários dizem meta_unavailable' do
    stub_request(:get, %r{#{ig}/#{post_id}/comments}).to_return(status: 503, headers: json, body: { error: { code: 2 } }.to_json)

    get base, params: { perfil: perfil }, headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('post', 'id')).to eq(post_id)
    expect(response.parsed_body['comments']).to include('status' => 'meta_unavailable', 'total' => nil)
  end

  it 'o post traz quem espera pela mesma contagem do cartão da lista, com o "ou mais"' do
    stub_request(:get, %r{#{ig}/#{post_id}/comments}).to_return(status: 503, headers: json, body: { error: { code: 2 } }.to_json)

    get base, params: { perfil: perfil }, headers: headers, as: :json

    expect(response.parsed_body['post']).to include('waiting' => 1, 'waiting_more' => true)
  end

  # #2522: os comentários do anúncio que impulsionou o post por aqui ficam noutra mídia; o post leva ao anúncio.
  describe 'anúncio criado aqui a partir do post' do
    let(:connection) { create_meta_ads_insights_connection(account) }

    before do
      stub_request(:get, %r{#{ig}/#{post_id}/comments}).to_return(status: 503, headers: json, body: { error: { code: 2 } }.to_json)
      Crm::MetaAdsCreatedObject.create!(account: account, idempotency_key: SecureRandom.uuid, status: 'created', ad_id: '903',
                                        name: 'Promoção', source_post_id: post_id, source_post_network: 'instagram',
                                        activated_at: 1.day.ago, ad_account_id: connection.ad_account_id)
    end

    # #2804: o detalhe do anúncio não abre o de outra conta de anúncios; os comentários dele que esperam vêm no atalho.
    it 'só os da conta de anúncios conectada agora, cada um com quantos comentários dele esperam' do
      account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')
      Crm::MetaAdsCreatedObject.create!(account: account, idempotency_key: SecureRandom.uuid, status: 'created', ad_id: '905',
                                        name: 'Antiga', source_post_id: post_id, source_post_network: 'instagram',
                                        activated_at: 1.hour.ago, ad_account_id: 'act_anterior')
      allow(SeusPosts::Esperando).to receive(:new).and_return(
        instance_double(SeusPosts::Esperando, perform: { status: 'ok', pendentes: { post_id => {
                          ids: [], mais: false, anuncios: { '903' => { ids: %w[18000000000000009], mais: false } }
                        } } })
      )

      get base, params: { perfil: perfil }, headers: headers, as: :json

      expect(response.parsed_body['ads'].map { |ad| ad.slice('id', 'waiting') }).to eq([{ 'id' => '903', 'waiting' => 1 }])
      expect(response.parsed_body['post']).to include('waiting' => 1)
    end

    it 'sem conexão com Anúncios da Meta, nenhum atalho' do
      account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')
      connection.update!(status: 'invalid')

      get base, params: { perfil: perfil }, headers: headers, as: :json

      expect(response.parsed_body['ads']).to eq([])
    end

    it 'com Anúncios da Meta e os comentários do Instagram no anúncio ligados, traz o anúncio do post' do
      account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')

      get base, params: { perfil: perfil }, headers: headers, as: :json

      expect(response.parsed_body['ads'].map { |ad| ad.slice('id', 'name') }).to eq([{ 'id' => '903', 'name' => 'Promoção' }])
    end

    # #2739: impulsionado mais de uma vez; cada anúncio tem os próprios comentários.
    it 'post impulsionado mais de uma vez: todos os anúncios, o mais novo primeiro' do
      account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')
      Crm::MetaAdsCreatedObject.create!(account: account, idempotency_key: SecureRandom.uuid, status: 'created', ad_id: '904',
                                        name: 'Promoção (2)', source_post_id: post_id, source_post_network: 'instagram',
                                        activated_at: 1.hour.ago, ad_account_id: connection.ad_account_id)

      get base, params: { perfil: perfil }, headers: headers, as: :json

      expect(response.parsed_body['ads'].pluck('id')).to eq(%w[904 903])
    end

    it 'com Anúncios da Meta ou os comentários do Instagram no anúncio desligados, nulo' do
      [%w[meta_ads_hub], %w[meta_ads_comentarios_instagram]].each do |desligada|
        account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')
        account.disable_features!(*desligada)

        get base, params: { perfil: perfil }, headers: headers, as: :json

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['ads']).to eq([])
      end
    end
  end

  it 'Meta fora ao conferir o comentário: 422 meta_unavailable, não 404' do
    stub_request(:get, %r{#{ig}/#{comment_id}\?}).to_return(status: 503, headers: json, body: { error: { code: 2 } }.to_json)

    delete "#{base}/comments/#{comment_id}", params: { perfil: perfil }, headers: headers, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('meta_unavailable')
  end

  # #2519: o comentário respondido fica marcado com a ação da pessoa (além do `page_reply` da resposta), para sair do
  # "esperando" e a IA não agir por cima.
  it 'responde em público e grava a ação da pessoa no comentário respondido' do
    stub_comentario
    stub_request(:post, %r{#{ig}/#{comment_id}/replies}).to_return(status: 200, headers: json, body: { id: '18000000000000009' }.to_json)

    post "#{base}/comments/#{comment_id}/reply", params: { perfil: perfil, content: 'Temos sim' }, headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAdsCommentAction.where(actor: 'user').order(:id).pluck(:action, :comment_id))
      .to eq([%w[page_reply 18000000000000009], ['reply', comment_id]])
  end

  it 'esconde e apaga, grava as ações sem anúncio e esquece "esperando você" do perfil' do
    stub_comentario
    stub_request(:post, %r{#{ig}/#{comment_id}\?}).to_return(status: 200, headers: json, body: { success: true }.to_json)
    stub_request(:delete, %r{#{ig}/#{comment_id}\?}).to_return(status: 200, headers: json, body: { success: true }.to_json)
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    chave = SeusPosts::Leitura.chave(account.id, "esperando:#{perfil}")
    Rails.cache.write(chave, { status: 'ok' })
    Rails.cache.write("#{chave}:ultima", { status: 'ok' })

    post "#{base}/comments/#{comment_id}/hide", params: { perfil: perfil, hidden: true }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    delete "#{base}/comments/#{comment_id}", params: { perfil: perfil }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)

    expect(Crm::MetaAdsCommentAction.where(comment_id: comment_id, ad_id: nil).pluck(:action)).to contain_exactly('hide', 'delete')
    expect(Rails.cache.read(chave)).to be_nil
    expect(Rails.cache.read("#{chave}:ultima")).to be_nil
  end

  it '"Não foi enviado": libera só o privado sem confirmação do post, e recusa o que não está pendente' do
    stub_comentario
    action = Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: comment_id, action: 'private_reply',
                                               actor: 'user', user: admin, attempted_at: 5.minutes.ago, failed_at: 4.minutes.ago)

    post "#{base}/comments/#{comment_id}/private_reply/release", params: { perfil: perfil }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAdsCommentAction.exists?(action.id)).to be(false)

    post "#{base}/comments/#{comment_id}/private_reply/release", params: { perfil: perfil }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('private_reply_not_pending')
  end

  it 'o administrador manda o privado e recebe o caminho da conversa' do
    stub_comentario
    stub_request(:post, %r{#{ig}/#{ig_id}/messages})
      .to_return(status: 200, headers: json, body: { recipient_id: '7001', message_id: 'mid.1' }.to_json)

    post "#{base}/comments/#{comment_id}/private_reply", params: { perfil: perfil, content: 'Oi, Carla!' },
                                                         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['conversation_path']).to start_with("/app/accounts/#{account.id}/conversations/")
    expect(Crm::MetaAdsCommentAction.find_by(comment_id: comment_id, action: 'private_reply', ad_id: nil)).to be_present
    # A IA não manda outro privado à mesma pessoa neste post (#2212).
    expect(Crm::MetaAdsCommentPerson.sole).to have_attributes(account_id: account.id, network: 'instagram', post_id: post_id, from_id: '501',
                                                              comment_id: comment_id)
  end

  it 'privado com acento acima de 1000 bytes (menos de 1000 letras): 422 text_too_long, sem chamar a Meta (#2543)' do
    envio = stub_request(:post, %r{#{ig}/#{ig_id}/messages})

    post "#{base}/comments/#{comment_id}/private_reply", params: { perfil: perfil, content: 'ã' * 600 },
                                                         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'text_too_long')
    expect(envio).not_to have_been_made
    expect(a_request(:get, /graph\.instagram\.com/)).not_to have_been_made
    expect(Crm::MetaAdsCommentAction.where(comment_id: comment_id)).to be_empty
  end

  describe 'a marca da pessoa no post (#2212): nasce antes da Meta' do
    def mandar
      post "#{base}/comments/#{comment_id}/private_reply", params: { perfil: perfil, content: 'Oi, Carla!' }, headers: headers, as: :json
    end

    before { stub_comentario }

    it 'já existe durante a chamada à Meta, para a IA não mandar outro ao mesmo tempo' do
      marcada = nil
      stub_request(:post, %r{#{ig}/#{ig_id}/messages}).to_return do
        marcada = Crm::MetaAdsCommentPerson.exists?(post_id: post_id, from_id: '501', comment_id: comment_id)
        { status: 200, headers: json, body: { recipient_id: '7001', message_id: 'mid.1' }.to_json }
      end

      mandar

      expect(marcada).to be(true)
    end

    it 'a Meta recusou (4xx): a marca deste envio sai' do
      stub_request(:post, %r{#{ig}/#{ig_id}/messages}).to_return(status: 400, headers: json, body: { error: { code: 100 } }.to_json)

      mandar

      expect(response).to have_http_status(:unprocessable_content)
      expect(Crm::MetaAdsCommentPerson.count).to eq(0)
    end

    it 'a Meta não respondeu (pode ter saído): a marca fica' do
      stub_request(:post, %r{#{ig}/#{ig_id}/messages}).to_timeout

      mandar

      expect(Crm::MetaAdsCommentPerson.sole.comment_id).to eq(comment_id)
    end

    it 'a IA marcou antes: o envio da equipe segue e, recusado, não apaga a marca da IA' do
      Crm::MetaAdsCommentPerson.create!(account: account, network: 'instagram', post_id: post_id, from_id: '501', comment_id: 'c-ia')
      stub_request(:post, %r{#{ig}/#{ig_id}/messages}).to_return(status: 400, headers: json, body: { error: { code: 100 } }.to_json)

      mandar

      expect(a_request(:post, %r{#{ig}/#{ig_id}/messages})).to have_been_made.once
      expect(Crm::MetaAdsCommentPerson.sole.comment_id).to eq('c-ia')
    end

    it 'erro ao gravar a marca: nada sai para a Meta e o comentário fica livre para tentar de novo' do
      allow(Crm::MetaAdsCommentPerson).to receive(:insert_all).and_raise(ActiveRecord::ConnectionFailed)
      stub_request(:post, %r{#{ig}/#{ig_id}/messages})

      mandar

      expect(response).not_to have_http_status(:ok)
      expect(a_request(:post, %r{#{ig}/#{ig_id}/messages})).not_to have_been_made
      expect(Crm::MetaAdsCommentAction.where(comment_id: comment_id)).to be_empty
    end
  end
end
