require 'rails_helper'

# IA cuida dos comentários do anúncio (#2212, B2): as guardas das abas de comentários do anúncio, mais a flag
# meta_ads_comentarios_ia; o alvo vem do criativo (redes, posts e caixas); ligar, prévia, "Ler e mandar" e o selo.
RSpec.describe 'CRM meta_ads_connection: IA cuida dos comentários do anúncio', type: :request do
  around do |example|
    with_modified_env CRM_KANBAN_ENABLED: 'true' do
      example.run
    end
  end

  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:admin) { account_and_user.last }
  let(:ad_id) { '120254710382770416' }
  let(:base) { "/api/v1/accounts/#{account.id}/crm/meta_ads_connection/ads/#{ad_id}" }
  let(:media_id) { '17900000000000001' }
  let(:story_id) { '555000111_777000222' }
  let(:ig_id) { '17841400000000001' }
  let(:ig) { 'https://graph.instagram.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let!(:canal) { create(:channel_instagram, account: account, instagram_id: ig_id, provider_name: 'lojaexemplo') }
  let(:corpo) do
    { message: 'Oi! O e-book sai por R$ 29. Te mando o link?', para_quem: 'Quem pedir o e-book', phrases: ['Te chamei no privado'],
      status: 'on' }
  end

  def comentario(id, text, horas: 1)
    { id: id, text: text, timestamp: horas.hours.ago.iso8601, from: { id: "f#{id}", username: "pessoa#{id}" } }
  end

  def stub_anuncio(creative, account_id: '2196424464528988')
    body = { id: ad_id, account_id: account_id, creative: creative }.to_json
    stub_request(:get, meta_graph_url(ad_id)).with(query: hash_including({})).to_return(status: 200, headers: json, body: body)
  end

  # A criação da caixa pela factory inscreve o app (subscribed_apps): não é chamada do cuidado.
  def meta_call
    a_request(:any, /graph\.(facebook|instagram)\.com/).with { |request| !request.uri.path.end_with?('subscribed_apps') }
  end

  before do
    Rails.cache.clear
    # #2520: a gestão de Anúncios (meta_ads_gestao) não entra na régua; desligada aqui, o cuidado abre.
    account.enable_features!('meta_ads_comentarios_instagram', 'meta_ads_comentarios_ia')
    create_meta_ads_insights_connection(account)
    stub_anuncio({ effective_instagram_media_id: media_id, instagram_user_id: ig_id, effective_object_story_id: story_id })
    data = [comentario('101', 'Quero o e-book'), comentario('102', 'Lindo!'), comentario('103', 'Valor?', horas: 24 * 9)]
    stub_request(:get, %r{#{ig}/#{media_id}/comments}).to_return(status: 200, headers: json, body: { data: data }.to_json)
    stub_request(:get, %r{#{ig}/#{media_id}\?}).to_return(status: 200, headers: json, body: { comments_count: data.size }.to_json)
  end

  it 'o painel leva o nome e a imagem do anúncio guardados no banco (#3306); sem eles, nulo', :aggregate_failures do
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['ad']).to be_nil

    Crm::MetaAdObject.create!(account: account, meta_object_id: ad_id, object_type: 'ad', name: 'Guia da sala', fetched_at: Time.current,
                              thumbnail_url: 'https://exemplo.com/guia.jpg')
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['ad']).to eq('name' => 'Guia da sala', 'image_url' => 'https://exemplo.com/guia.jpg')
  end

  it 'sem a flag meta_ads_comentarios_ia ou sem a flag de nenhuma rede: 404 sem chamar a Meta' do
    [%w[meta_ads_comentarios_ia], %w[meta_ads_comentarios_instagram]].each do |flags|
      account.disable_features!(*flags)

      get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      account.enable_features!(*flags)
    end
    expect(meta_call).not_to have_been_made
  end

  it 'antes de ligar: só a rede com flag, caixa e post (o Facebook está desligado), com o privado liberado no Instagram' do
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'ready', 'network' => 'instagram', 'private_available' => true,
                                            'care' => 'off', 'unanswered' => 2, 'older' => 1, 'inbox_id' => canal.inbox.id)
    expect(response.parsed_body['to_see'].map { |item| [item['id'], item['kind']] }).to eq([%w[101 waiting], %w[102 waiting], %w[103 older]])
  end

  it 'com a IA escrevendo (#2458): grava o passo 2 do anúncio, e pausar não o apaga' do
    put "#{base}/cuidado", params: corpo.merge(temas: ['link'], assunto_proibido: 'reembolso', tom: 'formal'),
                           headers: admin.create_new_auth_token, as: :json
    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('writes' => true, 'temas' => ['link'], 'assunto_proibido' => 'reembolso', 'tom' => 'formal')
  end

  it 'liga e grava o cuidado do anúncio com os posts do criativo, e a Auditoria sem texto' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('care' => 'on', 'para_quem' => 'Quem pedir o e-book')
    expect(Crm::MetaAdsCommentCare.sole).to have_attributes(target_kind: 'ad', target_id: ad_id, network: 'instagram',
                                                            post_ids: [media_id], status: 'on', created_by_id: admin.id)
    audit = Audited.audit_class.where(auditable: account, action: 'meta_ads_comment_care').sole
    expect(audit.audited_changes).to eq('networks' => ['instagram'], 'ad_id' => ad_id, 'action' => 'save', 'status' => 'on')
  end

  it 'o motor acha o cuidado do anúncio pelo id do anúncio e pelo post do criativo' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    care = Crm::MetaAdsCommentCare.sole

    expect(Crm::MetaAdsCommentCare.cuidando(account_id: account.id, network: 'instagram', post_id: nil, ad_id: ad_id)).to eq(care)
    expect(Crm::MetaAdsCommentCare.cuidando(account_id: account.id, network: 'instagram', post_id: media_id, ad_id: nil)).to eq(care)
  end

  it 'nas duas redes, com a caixa da Página: o alvo leva as duas redes, os dois posts do criativo e a caixa de cada uma' do
    account.enable_features!('meta_ads_comentarios_facebook')
    pagina = create(:inbox, account: account, channel: build(:channel_facebook_page, account: account, page_id: '555000111'))
    anuncio = Crm::MetaAds::ComentariosIa::Anuncio.ler(Crm::MetaAdsConnection.sole, ad_id)

    expect(anuncio.alvo).to eq('kind' => 'ad', 'ad_id' => ad_id, 'networks' => %w[instagram facebook], 'post_ids' => [media_id, story_id])
    expect(anuncio.redes.transform_values { |rede| rede[:inbox].id }).to eq('instagram' => canal.inbox.id, 'facebook' => pagina.id)
  end

  it 'só o Facebook ligado e a Página sem caixa na conta: 422 no_inbox; sem post em rede ligada: 422 no_post' do
    account.disable_features!('meta_ads_comentarios_instagram')
    account.enable_features!('meta_ads_comentarios_facebook')

    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('no_inbox')

    stub_anuncio({ effective_instagram_media_id: media_id, instagram_user_id: ig_id })
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('no_post')
  end

  it 'anúncio de outra conta de anúncios: 404, sem ler os comentários' do
    stub_anuncio({ effective_instagram_media_id: media_id, instagram_user_id: ig_id }, account_id: '999')

    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    # Só a leitura do anúncio: nenhum comentário lido, em nenhuma rede.
    expect(meta_call).to have_been_made.once
  end

  describe 'o que eu vi na foto (#2454)' do
    let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

    before do
      stub_request(:get, %r{#{ig}/#{media_id}\?.*fields=media_type})
        .to_return(status: 200, headers: json, body: { media_type: 'IMAGE', media_url: 'https://cdn.exemplo/ebook.jpg' }.to_json)
      allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: :hook }))
      allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
      allow(cliente).to receive(:create).and_return({ text: { description: 'A capa de um e-book de bolos.' }.to_json })
    end

    it 'sem a flag meta_ads_comentarios_ia: 404' do
      account.disable_features!('meta_ads_comentarios_ia')

      post "#{base}/cuidado/foto", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(cliente).not_to have_received(:create)
    end

    it 'lê a foto do post do criativo e o dono corrige' do
      post "#{base}/cuidado/foto", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('status' => 'ready', 'text' => 'A capa de um e-book de bolos.', 'corrected' => false)

      put "#{base}/cuidado/foto", params: { correction: 'E-book de bolos caseiros' }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('status' => 'ready', 'text' => 'E-book de bolos caseiros', 'corrected' => true)
      expect(Crm::MetaAdsPostReading.sole).to have_attributes(network: 'instagram', post_id: media_id, corrected_by_id: admin.id)
    end

    it 'PUT sem a chave correction: 422, sem apagar a correção; só correction "" explícito volta para a leitura da IA' do
      post "#{base}/cuidado/foto", headers: admin.create_new_auth_token, as: :json
      put "#{base}/cuidado/foto", params: { correction: 'E-book de bolos caseiros' }, headers: admin.create_new_auth_token, as: :json

      put "#{base}/cuidado/foto", params: {}, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('error' => 'missing_correction')
      expect(Crm::MetaAdsPostReading.sole.correction).to eq('E-book de bolos caseiros')

      put "#{base}/cuidado/foto", params: { correction: '' }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('status' => 'ready', 'text' => 'A capa de um e-book de bolos.', 'corrected' => false)
    end
  end

  it 'lê o criativo do anúncio uma vez só por tela, mesmo passando pela leitura dos comentários' do
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(a_request(:get, meta_graph_url(ad_id)).with(query: hash_including({}))).to have_been_made.once
  end

  it 'anúncio só no Facebook: o Painel é da rede facebook, sem o privado liberado sem a pages_messaging, com a caixa da Página' do
    page_id = story_id.split('_').first
    account.disable_features!('meta_ads_comentarios_instagram')
    account.enable_features!('meta_ads_comentarios_facebook')
    simulate_meta_ads_comment_pieces(account: account, page_id: page_id)
    pagina = create(:inbox, account: account, channel: build(:channel_facebook_page, account: account, page_id: page_id))
    stub_anuncio({ effective_object_story_id: story_id })
    stub_request(:get, meta_graph_url('me/permissions'))
      .to_return(status: 200, headers: json, body: { data: %w[pages_read_user_content pages_manage_engagement]
        .map { |name| { permission: name, status: 'granted' } } }.to_json)
    stub_request(:get, meta_graph_url(page_id)).with(query: { fields: 'access_token,name' })
                                               .to_return(status: 200, body: { access_token: 'PAGETOKEN123' }.to_json, headers: json)
    stub_request(:get, meta_graph_url(story_id)).with(query: hash_including({}))
                                                .to_return(status: 200, headers: json, body: {
                                                  comments: { data: [{ id: '555_1', from: { id: '5', name: 'Mariana' }, message: 'Valor?',
                                                                       created_time: 1.hour.ago.iso8601 }],
                                                              summary: { total_count: 1 } }
                                                }.to_json)

    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'ready', 'network' => 'facebook', 'private_available' => false,
                                            'inbox_id' => pagina.id)
    expect(response.parsed_body['to_see'].map { |item| [item['id'], item['kind']] }).to eq([%w[555_1 waiting]])

    # #2307: com a pages_messaging concedida ao login da Página, a tela deixa ligar o privado (a flag antiga não conta).
    account.enable_features!('meta_ads_comentarios_privado_facebook')
    stub_request(:get, meta_graph_url('me/permissions'))
      .to_return(status: 200, headers: json, body: { data: %w[pages_read_user_content pages_manage_engagement pages_messaging]
        .map { |name| { permission: name, status: 'granted' } } }.to_json)
    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('network' => 'facebook', 'private_available' => true)
  end

  it 'pausa: o cuidado fica pausado, com o que o dono escreveu' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('care' => 'paused', 'para_quem' => 'Quem pedir o e-book')
    expect(Crm::MetaAdsCommentCare.sole.status).to eq('paused')
  end

  it 'status que não é on nem paused: 422 invalid_status, sem gravar' do
    put "#{base}/cuidado", params: corpo.merge(status: 'off'), headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('invalid_status')
    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it '"para quem" acima do limite do cuidado: 422, sem gravar' do
    put "#{base}/cuidado", params: corpo.merge(para_quem: 'a' * (Crm::MetaAdsCommentCare::NOTE_LIMIT + 1)),
                           headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it 'a Meta fora do ar ao ler o anúncio: 422 meta_unavailable' do
    stub_request(:get, meta_graph_url(ad_id)).with(query: hash_including({})).to_return(status: 500, headers: json, body: '{}')

    get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('meta_unavailable')
  end

  it '"Ler e mandar": põe os comentários de até 7 dias na fila do motor com a caixa, o post e o anúncio' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    perform_enqueued_jobs(only: Crm::MetaAds::ComentariosIa::LerAntigosJob) do
      post "#{base}/cuidado/ler_antigos", headers: admin.create_new_auth_token, as: :json
    end

    expect(response).to have_http_status(:ok)
    cuidar = enqueued_jobs.select { |job| job['job_class'] == 'Crm::MetaAds::ComentariosIa::CuidarJob' }
    expect(cuidar.map { |job| job['arguments'].first['comment_id'] }).to eq(%w[101 102])
    expect(cuidar.first['arguments'].first).to include('network' => 'instagram', 'inbox_id' => canal.inbox.id, 'post_id' => media_id,
                                                       'ad_id' => ad_id)
    expect(cuidar.first['arguments'].first.keys).not_to include('text', 'from_name')

    post "#{base}/cuidado/ler_antigos", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('already_read')
  end

  # #3489: o botão "Mandar o privado do agente" no comentário que ficou com o dono.
  describe 'o privado do agente num comentário (#3489)' do
    before { put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json }

    it 'o painel diz onde o botão cabe: o que ficou com o dono e tem até 7 dias, não o de mais de 7 dias' do
      get "#{base}/cuidado", headers: admin.create_new_auth_token, as: :json

      itens = response.parsed_body['to_see'].to_h { |item| [item['id'], item['can_send_private']] }
      expect(itens).to eq('101' => true, '102' => true, '103' => false)
    end

    it 'enfileira o envio com os ids do anúncio, responde 202 e audita sem o texto do comentário' do
      expect do
        post "#{base}/cuidado/comentarios/101/privado", headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(Crm::MetaAds::ComentariosIa::MandarPrivadoJob)
        .with(hash_including('comment_id' => '101', 'ad_id' => ad_id, 'post_id' => media_id, 'inbox_id' => canal.inbox.id),
              Crm::MetaAdsCommentCare.sole.id)

      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body).to eq('queued' => true)
      audit = Audited.audit_class.where(auditable: account, action: 'meta_ads_comment_care').order(:id).last
      expect(audit.audited_changes).to include('action' => 'send_private', 'comment_id' => '101', 'ad_id' => ad_id)
      expect(audit.audited_changes.to_s).not_to include('Quero o e-book')
    end

    it 'mais de 7 dias: 422 too_old, nada na fila' do
      expect do
        post "#{base}/cuidado/comentarios/103/privado", headers: admin.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::MandarPrivadoJob)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('too_old')
    end

    it 'comentário que não está mais na lista: 422 comment_not_found' do
      post "#{base}/cuidado/comentarios/999/privado", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('comment_not_found')
    end

    it 'cuidado pausado: 422 not_on' do
      put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json

      post "#{base}/cuidado/comentarios/101/privado", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq('not_on')
    end

    # No Instagram a linha `private_reply` marca o comentário e a Fonte o tira da lista (Fonte#espera?, `private_reply` não nulo):
    # o segundo toque chega depois de ele sumir. `in_progress` (trava) e `already_sent` (privado em andamento no Facebook, a Fonte o mantém na
    # lista) é do Painel, no painel_spec.
    it 'Instagram: privado que já saiu ou está saindo tira o comentário da lista: 422 comment_not_found, nada na fila' do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '101', action: 'private_reply', actor: 'ai')

      expect do
        post "#{base}/cuidado/comentarios/101/privado", headers: admin.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::MandarPrivadoJob)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('comment_not_found')
    end
  end

  it 'prévia: decide com o "para quem" do dono e a legenda do post do anúncio (#2424)' do
    stub_request(:get, %r{#{ig}/#{media_id}\?.*fields=caption})
      .to_return(status: 200, headers: json, body: { caption: 'E-book de bolos por R$ 29' }.to_json)
    classificador = instance_double(Crm::MetaAds::ComentariosIa::Classificador)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(classificador).to receive(:decidir!) { |texto| { 'Quero o e-book' => 'private', 'Lindo!' => 'no_reply' }[texto] }

    post "#{base}/cuidado/previa", params: { para_quem: 'Quem pedir o e-book' }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('recebe' => include('text' => 'Quero o e-book'), 'nao' => include('text' => 'Lindo!'))
    expect(Crm::MetaAds::ComentariosIa::Classificador).to have_received(:new).with(hash_including(legenda: 'E-book de bolos por R$ 29'))
  end

  it 'prévia com a IA fora do ar: 422 ai_unavailable, como no post (o passo "como fica" não fica em branco)' do
    classificador = instance_double(Crm::MetaAds::ComentariosIa::Classificador)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(classificador).to receive(:decidir!).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel.new('timeout'))

    post "#{base}/cuidado/previa", params: { para_quem: 'Quem pedir o e-book' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'ai_unavailable')
  end

  it 'prévia: "para quem" acima do limite do cuidado é recusado antes de perguntar à IA' do
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new)

    post "#{base}/cuidado/previa", params: { para_quem: 'a' * (Crm::MetaAdsCommentCare::NOTE_LIMIT + 1) },
                                   headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'invalid_para_quem')
    expect(Crm::MetaAds::ComentariosIa::Classificador).not_to have_received(:new)
  end

  it 'texto em forma errada é recusado, não vira vazio' do
    put "#{base}/cuidado", params: corpo.merge(para_quem: ['Quem pedir']), headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('error' => 'invalid_para_quem')
    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it 'resumo: antes do clique, só o que o código conta, sem nenhuma IA (#2454)' do
    allow(Crm::Ai::ResponsesClient).to receive(:new)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new)

    get "#{base}/resumo", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('status' => 'ready', 'waiting' => 3, 'private_window' => 2, 'network_status' => { 'instagram' => 'ready' })
    expect(Crm::MetaAds::ComentariosIa::Classificador).not_to have_received(:new)
    expect(Crm::Ai::ResponsesClient).not_to have_received(:new)
    expect(Crm::AiUsageEvent.count).to eq(0)
  end

  it 'o selo: o estado do cuidado de cada anúncio, só do banco' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json

    get "/api/v1/accounts/#{account.id}/crm/meta_ads_connection/cuidados", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['cuidados']).to eq([{ 'ad_id' => ad_id, 'care' => 'on' }])
  end

  context 'without meta_ads_manage (só meta_ads_view)' do
    let(:agente) { create(:user, account: account, role: :agent) }

    before do
      allow(Pundit).to receive(:policy!).and_call_original
      allow(Pundit).to receive(:policy!).with(anything, Crm::MetaAdsConnection)
                                        .and_return(instance_double(Crm::MetaAdsConnectionPolicy, show?: true, update?: false))
    end

    it 'quem vê a caixa vê o painel, mas não liga, não pede prévia nem "Ler e mandar"' do
      create(:inbox_member, user: agente, inbox: canal.inbox)

      get "#{base}/cuidado", headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)

      put "#{base}/cuidado", params: corpo, headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      post "#{base}/cuidado/previa", params: { para_quem: 'x' }, headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      post "#{base}/cuidado/ler_antigos", headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      post "#{base}/cuidado/comentarios/101/privado", headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      %w[mandar_de_novo mandar_a_quem_pediu promessa].each do |acao|
        post "#{base}/cuidado/#{acao}", headers: agente.create_new_auth_token, as: :json
        expect(response).to have_http_status(:forbidden)
      end
      expect(Crm::MetaAdsCommentCare.count).to eq(0)
    end

    it 'quem não vê a caixa do Instagram do anúncio: 403 not_inbox_member, sem ler os comentários' do
      get "#{base}/cuidado", headers: agente.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['error']).to eq('not_inbox_member')
      # Só a leitura do criativo (de onde vêm as caixas): nenhum comentário lido.
      expect(meta_call).to have_been_made.once
    end

    it 'anúncio nas duas redes: vê a caixa do Instagram, não a da Página, 403 not_inbox_member' do
      account.enable_features!('meta_ads_comentarios_facebook')
      create(:inbox, account: account, channel: build(:channel_facebook_page, account: account, page_id: '555000111'))
      create(:inbox_member, user: agente, inbox: canal.inbox)

      get "#{base}/cuidado", headers: agente.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['error']).to eq('not_inbox_member')
    end
  end

  it 'agente comum, sem meta_ads_view: 403' do
    agente = create_crm_agent(account: account).first

    get "#{base}/cuidado", headers: agente.create_new_auth_token, as: :json

    expect(response).to have_http_status(:forbidden)
  end

  # #4010: a mesma venda do post (VendeNaConversa).
  describe 'vender na conversa' do
    let(:venda) { Crm::MetaAds::ComentariosIa::Venda }

    before do
      account.enable_features!(venda::FLAG)
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
      allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
      allow(Crm::MetaAds::ComentariosIa::ChaveDaConta).to receive(:de).and_return('chave-de-teste')
      lido = venda::LerOTexto::Lido.new(excerpts: [], broken_link: false)
      allow(venda::LerOTexto).to receive(:new).and_return(instance_double(venda::LerOTexto, call: lido))
    end

    it 'liga o cuidado e começa a vender num pedido só, e para', :aggregate_failures do
      put "#{base}/cuidado/venda", params: corpo.merge(sells_text: 'Curso', entry: { action: 'cria', name: 'Ana' }),
                                   headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('care' => 'on', 'sale' => include('sells_text' => 'Curso', 'selling_since' => be_present))

      delete "#{base}/cuidado/venda", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['sale']).to include('selling_since' => nil)
    end

    it 'para de vender com a conta de anúncios desconectada', :aggregate_failures do
      put "#{base}/cuidado/venda", params: corpo.merge(sells_text: 'Curso', entry: { action: 'cria', name: 'Ana' }),
                                   headers: admin.create_new_auth_token, as: :json
      Crm::MetaAdsConnection.where(account: account).delete_all
      delete "#{base}/cuidado/venda", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(Crm::MetaAdsCommentCare.sole.selling_since).to be_nil
    end

    it 'sem o cuidado ligado: 422 e nada é criado', :aggregate_failures do
      put "#{base}/cuidado/venda", params: { sells_text: 'Curso', entry: { action: 'cria', name: 'Ana' } },
                                   headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq('not_on')
      expect(Autonomia::Agents::Agent.where(account: account)).to be_empty
    end
  end
end
