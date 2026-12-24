require 'rails_helper'

# Reautorização da caixa do Instagram a partir dos comentários do anúncio (#2196): o escopo a mais sai do servidor pelo
# `purpose` (REAUTH_PURPOSES, nunca do front), só com a flag dele ligada, e o state guarda o anúncio de volta (`ad_id`,
# só dígitos). Pela tela da caixa, o login continua pedindo só REQUIRED_SCOPES.
RSpec.describe 'Instagram reauthorization from Meta ads (#2196)', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/instagram/authorization" }
  let(:inbox) { create(:channel_instagram, account: account).inbox }

  around do |example|
    with_modified_env('FRONTEND_URL' => 'https://autonomia.example') { example.run }
  end

  before do
    account.enable_features!(:channel_instagram, :meta_ads_comentarios_instagram, :meta_ads_organico)
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('DISABLE_META_INBOX_CREATION').and_return(false)
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('INSTAGRAM_APP_SECRET', nil).and_return('synthetic_secret')
  end

  def authorize(params)
    post path, params: params, headers: administrator.create_new_auth_token, as: :json
  end

  def url_parts
    query = Rack::Utils.parse_query(URI.parse(response.parsed_body.fetch('url')).query)
    [query['scope'].split(','), JWT.decode(query.fetch('state'), 'synthetic_secret', true, algorithm: 'HS256').first]
  end

  it 'pede a permissão de comentários e guarda a volta ao anúncio' do
    authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'meta_ads_comentarios_instagram', ad_id: '120254710382770416')

    expect(response).to have_http_status(:ok)
    scopes, state = url_parts
    # Os números vão junto: a autorização nova troca a da caixa, e Seus posts perderia os dela (#4093).
    expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES +
                         %w[instagram_business_manage_insights instagram_business_manage_comments])
    expect(state).to include('inbox_id' => inbox.id, 'return_to' => 'meta_ads', 'purpose' => 'meta_ads_comentarios_instagram',
                             'ad_id' => '120254710382770416')
  end

  it 'Seus posts pede a permissão de números só com a flag dela ligada (#2304)' do
    seus_posts = { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'seus_posts' }
    authorize(seus_posts)
    expect(response).to have_http_status(:unprocessable_entity)

    account.enable_features!(:seus_posts)
    authorize(seus_posts)

    scopes, state = url_parts
    expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES + %w[instagram_business_manage_insights])
    expect(state).to include('inbox_id' => inbox.id, 'return_to' => 'meta_ads', 'purpose' => 'seus_posts')
  end

  it 'Seus posts com comentários pede números e comentários juntos, só com a flag dela (#2305)' do
    comentarios = { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'seus_posts_comentarios' }
    account.enable_features!(:seus_posts)
    authorize(comentarios)
    expect(response).to have_http_status(:unprocessable_entity)

    account.enable_features!(:seus_posts_comentarios)
    authorize(comentarios)

    scopes, state = url_parts
    expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES +
                         %w[instagram_business_manage_insights instagram_business_manage_comments])
    expect(state).to include('purpose' => 'seus_posts_comentarios')
  end

  it 'Seus posts não aceita anúncio de volta (#2304)' do
    account.enable_features!(:seus_posts)
    authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'seus_posts', ad_id: '120254710382770416')

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'reautorização pela caixa continua só com os escopos de sempre' do
    authorize(inbox_id: inbox.id, return_to: 'inbox')

    scopes, state = url_parts
    expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES)
    expect(state).not_to have_key('ad_id')
  end

  it 'recusa tela desconhecida, flag desligada, ad_id que não é número e ad_id fora da volta ao anúncio' do
    comments = { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'meta_ads_comentarios_instagram' }
    [{ inbox_id: inbox.id, return_to: 'outra_tela' },
     comments.merge(ad_id: '12?x=1'),
     { inbox_id: inbox.id, return_to: 'inbox', ad_id: '120254710382770416' },
     { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'meta_ads_organico', ad_id: '120254710382770416' }].each do |params|
      authorize(params)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    account.disable_features!(:meta_ads_comentarios_instagram)
    authorize(comments)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  describe 'de volta ao post e à conversa (#4093)' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }
    let(:da_conversa) { { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'conversa_comentario' } }

    before { account.enable_features!(:meta_ads_comentarios_ia, :seus_posts, :seus_posts_comentarios) }

    it 'no post, guarda o post de volta' do
      authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'post_comentarios', post_id: '17912345678901234')

      expect(response).to have_http_status(:ok)
      scopes, state = url_parts
      expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES +
                           %w[instagram_business_manage_insights instagram_business_manage_comments])
      expect(state).to include('purpose' => 'post_comentarios', 'post_id' => '17912345678901234')
    end

    it 'na conversa, guarda a conversa de volta' do
      authorize(da_conversa.merge(conversation_id: conversation.display_id.to_s))

      expect(response).to have_http_status(:ok)
      scopes, state = url_parts
      expect(scopes).to include('instagram_business_manage_comments')
      expect(state).to include('purpose' => 'conversa_comentario', 'conversation_id' => conversation.display_id.to_s)
      expect(state).not_to have_key('post_id')
    end

    it 'recusa conversa que não existe nesta conta, de outra caixa ou de outra conta' do
      de_outra_caixa = create(:conversation, account: account)
      outra_conta = create(:account)
      # O número recomeça em cada conta: o terceiro da outra não existe nesta.
      de_outra_conta = create_list(:conversation, 3, account: outra_conta).last
      [de_outra_caixa, de_outra_conta].each do |conversa|
        authorize(da_conversa.merge(conversation_id: conversa.reload.display_id.to_s))
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    it 'recusa endereço livre, id que não é número, sem o id e id num purpose que não volta àquela tela' do
      [da_conversa,
       da_conversa.merge(conversation_id: '//exemplo.com'),
       da_conversa.merge(conversation_id: '1?x=1'),
       da_conversa.merge(conversation_id: '../../super_admin'),
       da_conversa.merge(conversation_id: conversation.display_id.to_s, post_id: '17912345678901234'),
       { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'post_comentarios' },
       { inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'seus_posts', conversation_id: conversation.display_id.to_s },
       { inbox_id: inbox.id, return_to: 'inbox', conversation_id: conversation.display_id.to_s },
       { inbox_id: inbox.id, return_to: 'https://exemplo.com', purpose: 'conversa_comentario' }].each do |params|
        authorize(params)
        expect(response).to have_http_status(:unprocessable_entity), params.inspect
      end
    end

    it 'recusa com a flag da tela desligada' do
      account.disable_features!(:meta_ads_comentarios_ia, :seus_posts_comentarios)

      authorize(da_conversa.merge(conversation_id: conversation.display_id.to_s))
      expect(response).to have_http_status(:unprocessable_entity)
      authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'post_comentarios', post_id: '17912345678901234')
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'Cuidar dos comentários (#3492)' do
    # seus_posts ligada: o post num purpose sem `post: true` é recusado pelo post, não pelo purpose desligado.
    before { account.enable_features!(:meta_ads_comentarios_ia, :seus_posts) }

    it 'aceita a caixa do login único dos Anúncios: o login do Facebook não tem a permissão de comentários (#2406)' do
      pela_pagina = create(:channel_instagram, account: account, login: 'facebook', page_id: '1029384756').inbox
      authorize(inbox_id: pela_pagina.id, return_to: 'meta_ads', purpose: 'cuidado_anuncio', ad_id: '120254710382770416')

      expect(response).to have_http_status(:ok)
    end

    it 'no anúncio, pede números e comentários juntos e guarda o anúncio de volta' do
      authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'cuidado_anuncio', ad_id: '120254710382770416')

      expect(response).to have_http_status(:ok)
      scopes, state = url_parts
      expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES +
                           %w[instagram_business_manage_insights instagram_business_manage_comments])
      expect(state).to include('inbox_id' => inbox.id, 'purpose' => 'cuidado_anuncio', 'ad_id' => '120254710382770416')
      expect(state).not_to have_key('post_id')
    end

    it 'no post, pede números e comentários juntos e guarda o post de volta' do
      authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'cuidado_post', post_id: '17912345678901234')

      expect(response).to have_http_status(:ok)
      scopes, state = url_parts
      expect(scopes).to eq(Instagram::IntegrationHelper::REQUIRED_SCOPES +
                           %w[instagram_business_manage_insights instagram_business_manage_comments])
      expect(state).to include('inbox_id' => inbox.id, 'purpose' => 'cuidado_post', 'post_id' => '17912345678901234')
    end

    it 'recusa sem o id da volta, id que não é número, id trocado de purpose e a flag desligada' do
      [{ purpose: 'cuidado_anuncio' },
       { purpose: 'cuidado_post' },
       { purpose: 'cuidado_post', post_id: '17?x=1' },
       { purpose: 'cuidado_anuncio', post_id: '17912345678901234', ad_id: '120254710382770416' },
       { purpose: 'cuidado_post', ad_id: '120254710382770416', post_id: '17912345678901234' },
       { purpose: 'seus_posts', post_id: '17912345678901234' },
       { purpose: 'meta_ads_comentarios_instagram', ad_id: '120254710382770416', post_id: '17912345678901234' }].each do |extra|
        authorize({ inbox_id: inbox.id, return_to: 'meta_ads' }.merge(extra))
        expect(response).to have_http_status(:unprocessable_entity), extra.inspect
      end

      authorize(inbox_id: inbox.id, return_to: 'inbox', post_id: '17912345678901234')
      expect(response).to have_http_status(:unprocessable_entity)

      account.disable_features!(:meta_ads_comentarios_ia)
      authorize(inbox_id: inbox.id, return_to: 'meta_ads', purpose: 'cuidado_anuncio', ad_id: '120254710382770416')
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
