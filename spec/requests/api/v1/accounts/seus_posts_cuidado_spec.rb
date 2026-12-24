require 'rails_helper'

# IA cuida dos comentários do post (#2212, B1): o painel, ligar e pausar, a prévia, o "Ler e mandar", o resumo e o selo
# da lista. As mesmas guardas do post do F2, mais a flag meta_ads_comentarios_ia.
RSpec.describe 'Seus posts: IA cuida dos comentários do post', type: :request do
  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:admin) { account_and_user.last }
  let(:ig_id) { '17841400000000001' }
  let(:post_id) { '17900000000000001' }
  let(:ig) { 'https://graph.instagram.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let!(:canal) { create(:channel_instagram, account: account, instagram_id: ig_id, provider_name: 'lojaexemplo') }
  let(:base) { "/api/v1/accounts/#{account.id}/seus_posts/posts/#{post_id}" }
  let(:perfil) { "instagram-#{canal.id}" }
  let(:corpo) do
    { perfil: perfil, message: 'Oi! O e-book sai por R$ 29. Te mando o link?', para_quem: 'Quem pedir o e-book',
      phrases: ['Te chamei no privado'], status: 'on' }
  end

  def comentario(id, text, horas: 1, **extra)
    { id: id, text: text, timestamp: horas.hours.ago.iso8601, from: { id: "f#{id}", username: "pessoa#{id}" } }.merge(extra)
  end

  def stub_comentarios(*data)
    stub_request(:get, %r{#{ig}/#{post_id}/comments}).to_return(status: 200, headers: json, body: { data: data }.to_json)
    stub_request(:get, %r{#{ig}/#{post_id}\?.*fields=comments_count})
      .to_return(status: 200, headers: json, body: { comments_count: data.size }.to_json)
    stub_request(:get, %r{#{ig}/#{post_id}\?.*fields=caption})
      .to_return(status: 200, headers: json, body: { caption: 'E-book de bolos por R$ 29' }.to_json)
  end

  before do
    Rails.cache.clear
    # #2520: a régua do cuidado é a do motor (seus_posts, a IA e a flag dos comentários da rede); sem seus_posts_comentarios.
    account.enable_features!('seus_posts', 'meta_ads_comentarios_ia', 'meta_ads_comentarios_instagram')
    allow(SeusPosts::Posts).to receive(:para).and_return(
      instance_double(SeusPosts::PostsInstagram, perform: { status: 'ok', posts: [{ id: post_id, created_time: 1.day.ago.iso8601 }], normal: {} })
    )
    stub_comentarios(comentario('101', 'Quero o e-book'), comentario('102', 'Lindo!'), comentario('103', 'Valor?', horas: 24 * 9),
                     comentario('104', 'Compre seguidores', hidden: true))
  end

  it 'sem a flag meta_ads_comentarios_ia: 404' do
    account.disable_features!('meta_ads_comentarios_ia')

    get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  # #2520: o webhook só entrega o comentário do Instagram com a flag dos comentários do Instagram; sem ela, o cuidado
  # não abre (antes abria e nunca recebia nada). A do Facebook não serve para o perfil do Instagram.
  it 'sem a flag dos comentários da rede do perfil: 404, mesmo com a da outra rede' do
    account.disable_features!('meta_ads_comentarios_instagram')
    account.enable_features!('meta_ads_comentarios_facebook')

    get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    get "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  # #2520: a flag da rede saiu com o cuidado ligado: pausar (um ou todos) ainda passa, porque não escreve na Meta;
  # ligar, não.
  it 'sem a flag da rede: pausa um e todos, mas não liga' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    account.disable_features!('meta_ads_comentarios_instagram')

    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAdsCommentCare.sole.status).to eq('paused')

    Crm::MetaAdsCommentCare.sole.update!(status: 'on')
    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'on' },
                                                              headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'paused' },
                                                              headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAdsCommentCare.sole.status).to eq('paused')
  end

  # #2520: a tela de cuidar lê o post pelo cuidado, sem seus_posts_comentarios (desligada aqui).
  it 'o post da tela de cuidar: perfil, can_manage e o post, sem os comentários' do
    get "#{base}/cuidado/post", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'ok', 'can_manage' => true,
                                            'perfil' => { 'id' => perfil, 'network' => 'instagram', 'inbox_id' => canal.inbox.id })
    expect(response.parsed_body['post']).to include('id' => post_id)
    expect(response.parsed_body).not_to have_key('comments')
  end

  it 'sem a flag da rede, 404 antes das guardas da caixa: quem vê posts e não é da caixa também recebe 404' do
    account.disable_features!('meta_ads_comentarios_instagram')
    de_fora = create(:user, account: account, role: :agent)
    so_ve = CustomRole.create!(account: account, name: 'Só vê posts', permissions: %w[posts_view])
    AccountUser.find_by(account: account, user: de_fora).update!(custom_role: so_ve)

    get "#{base}/cuidado/post", params: { perfil: perfil }, headers: de_fora.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'antes de ligar: cuidado desligado, o que espera o dono e o privado liberado no Instagram' do
    get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body).to include('status' => 'ready', 'network' => 'instagram', 'private_available' => true, 'care' => 'off',
                            'unanswered' => 2, 'older' => 1, 'read_old' => false, 'hidden' => [])
    expect(body['to_see'].map { |item| [item['id'], item['kind']] }).to eq([%w[101 waiting], %w[102 waiting], %w[103 older]])
  end

  it 'a lista de agentes para escolher vai só a quem pode mudar o cuidado (#3306)', :aggregate_failures do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
    allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true)
    quem_ve = create(:user, account: account, role: :agent)
    create(:inbox_member, inbox: canal.inbox, user: quem_ve)
    so_ve = CustomRole.create!(account: account, name: 'Só vê posts', permissions: %w[posts_view])
    AccountUser.find_by(account: account, user: quem_ve).update!(custom_role: so_ve)

    nomes = [admin, quem_ve].map do |pessoa|
      get "#{base}/cuidado", params: { perfil: perfil }, headers: pessoa.create_new_auth_token, as: :json
      response.parsed_body['agents'].pluck('name')
    end

    expect(nomes).to eq([['Bia'], []])
  end

  it 'liga com as palavras do dono, grava o cuidado do post e devolve o painel' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('care' => 'on', 'para_quem' => 'Quem pedir o e-book', 'phrases' => ['Te chamei no privado'])
    expect(Crm::MetaAdsCommentCare.sole).to have_attributes(target_kind: 'post', target_id: post_id, network: 'instagram',
                                                            status: 'on', created_by_id: admin.id, offer: nil,
                                                            inbox_id: canal.inbox.id)
  end

  it 'pausa e volta' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['care']).to eq('paused')
    expect(Crm::MetaAdsCommentCare.sole.status).to eq('paused')
  end

  it 'recusa sem "para quem", "para quem" longo demais, status desconhecido, mensagem longa demais ou texto que não é texto' do
    [corpo.merge(para_quem: ' '), corpo.merge(para_quem: 'a' * (Crm::MetaAdsCommentCare::NOTE_LIMIT + 1)), corpo.merge(status: 'off'),
     corpo.merge(message: 'a' * 1001), corpo.merge(message: ['x']), corpo.merge(phrases: [])].each do |errado|
      put "#{base}/cuidado", params: errado, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it '"Ler e mandar": uma vez, só com o cuidado ligado, e põe os comentários de até 7 dias na fila do motor' do
    post "#{base}/cuidado/ler_antigos", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('not_on')

    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    perform_enqueued_jobs(only: Crm::MetaAds::ComentariosIa::LerAntigosJob) do
      post "#{base}/cuidado/ler_antigos", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    end

    expect(response).to have_http_status(:ok)
    cuidar = enqueued_jobs.select { |job| job['job_class'] == 'Crm::MetaAds::ComentariosIa::CuidarJob' }
    expect(cuidar.map { |job| job['arguments'].first['comment_id'] }).to eq(%w[101 102])
    expect(cuidar.first['arguments'].first).to include('network' => 'instagram', 'inbox_id' => canal.inbox.id, 'post_id' => post_id)
    expect(cuidar.first['arguments'].first.keys).not_to include('text', 'from_name')

    post "#{base}/cuidado/ler_antigos", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('already_read')
  end

  # #3489: o botão "Mandar o privado do agente" no comentário que ficou com o dono.
  describe 'o privado do agente num comentário (#3489)' do
    before { put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json }

    it 'o painel diz onde o botão cabe, e o envio vai para a fila com os ids do post, com auditoria sem o texto' do
      get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      itens = response.parsed_body['to_see'].to_h { |item| [item['id'], item['can_send_private']] }
      expect(itens).to eq('101' => true, '102' => true, '103' => false)

      expect do
        post "#{base}/cuidado/comentarios/101/privado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(Crm::MetaAds::ComentariosIa::MandarPrivadoJob)
        .with(hash_including('comment_id' => '101', 'post_id' => post_id, 'inbox_id' => canal.inbox.id, 'ad_id' => nil),
              Crm::MetaAdsCommentCare.sole.id)

      expect(response).to have_http_status(:accepted)
      audit = Audited.audit_class.where(action: 'seus_posts_comment_care').order(:id).last
      expect(audit.audited_changes).to include('action' => 'send_private', 'comment_id' => '101', 'post_id' => post_id, 'network' => 'instagram')
      expect(audit.audited_changes.to_s).not_to include('Quero o e-book')
    end

    # #4010: todos os recusados de uma vez.
    it '"Tentar de novo": os recusados entram na fila da caixa, com auditoria sem texto', :aggregate_failures do
      %w[ai_seen private_reply_failed].each do |acao|
        Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '101', action: acao, actor: 'ai')
      end
      Redis::Alfred.set(Crm::MetaAds::ComentariosIa::EsperaDoLimite::PRONTA, 1)

      expect do
        post "#{base}/cuidado/mandar_de_novo", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).with(canal.inbox.id, '101')

      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body).to eq('queued' => 1)
      audit = Audited.audit_class.where(action: 'seus_posts_comment_care').order(:id).last
      expect(audit.audited_changes).to include('action' => 'retry_private', 'count' => 1, 'post_id' => post_id)
    ensure
      Crm::MetaAds::ComentariosIa::EsperaDoLimite.sair!(canal.inbox.id, '101')
    end

    # #4039: quem pediu o material antes de o privado ser ligado.
    it '"Mandar para as pessoas": quem pediu o material entra na fila, com auditoria sem texto', :aggregate_failures do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '101', action: 'ai_seen', actor: 'ai',
                                        ai_decision: 'material_request')
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: '101', action: 'kept_for_owner', actor: 'ai')
      Redis::Alfred.set(Crm::MetaAds::ComentariosIa::EsperaDoLimite::PRONTA, 1)

      expect do
        post "#{base}/cuidado/mandar_a_quem_pediu", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      end.to have_enqueued_job(Crm::MetaAds::ComentariosIa::EsperaDoLimiteJob).with(canal.inbox.id, '101')

      expect(response.parsed_body).to eq('queued' => 1)
      audit = Audited.audit_class.where(action: 'seus_posts_comment_care').order(:id).last
      expect(audit.audited_changes).to include('action' => 'send_private_to_all', 'count' => 1, 'post_id' => post_id)
    ensure
      Crm::MetaAds::ComentariosIa::EsperaDoLimite.sair!(canal.inbox.id, '101')
    end

    it 'mais de 7 dias: 422 too_old, nada na fila' do
      expect do
        post "#{base}/cuidado/comentarios/103/privado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      end.not_to have_enqueued_job(Crm::MetaAds::ComentariosIa::MandarPrivadoJob)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('too_old')
    end
  end

  describe 'o passo 2 com a IA escrevendo as respostas (#2458)' do
    let(:passo_2) { corpo.merge(temas: %w[link price], assunto_proibido: 'reembolso', tom: 'mais formal') }

    it 'grava os temas, o assunto proibido e o tom, e o painel os devolve' do
      put "#{base}/cuidado", params: passo_2, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('writes' => true, 'temas' => %w[link price],
                                              'assunto_proibido' => 'reembolso', 'tom' => 'mais formal')
      expect(Crm::MetaAdsCommentCare.sole).to have_attributes(temas: %w[link price], assunto_proibido: 'reembolso',
                                                              tom: 'mais formal')
    end

    it 'pausar sem os campos do passo 2 não os apaga; mandar vazio apaga' do
      put "#{base}/cuidado", params: passo_2, headers: admin.create_new_auth_token, as: :json

      put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json
      expect(Crm::MetaAdsCommentCare.sole).to have_attributes(status: 'paused', assunto_proibido: 'reembolso', tom: 'mais formal')

      put "#{base}/cuidado", params: corpo.merge(assunto_proibido: '', tom: ''), headers: admin.create_new_auth_token, as: :json
      expect(Crm::MetaAdsCommentCare.sole).to have_attributes(assunto_proibido: nil, tom: nil, temas: %w[link price])
    end

    it 'recusa temas que não são chips, assunto ou tom longo demais' do
      longo = 'a' * (Crm::MetaAdsCommentCare::FRASE_DO_DONO_LIMIT + 1)
      [passo_2.merge(temas: 'preço'), passo_2.merge(temas: [{ a: 1 }]), passo_2.merge(temas: ['pedir o link']),
       passo_2.merge(assunto_proibido: longo),
       passo_2.merge(tom: longo), passo_2.merge(tom: ['x'])].each do |errado|
        put "#{base}/cuidado", params: errado, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_content)
      end
      expect(Crm::MetaAdsCommentCare.count).to eq(0)
    end

    it 'prévia: o assunto proibido e o tom vão à Prévia, com o cuidado gravado' do
      allow(Crm::MetaAds::ComentariosIa::Previa).to receive(:new)
        .and_return(instance_double(Crm::MetaAds::ComentariosIa::Previa, call: { status: 'ready', recebe: { sample: true }, nao: nil }))

      post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'Quem pedir o link', assunto_proibido: 'reembolso', tom: 'formal' },
                                     headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(Crm::MetaAds::ComentariosIa::Previa).to have_received(:new)
        .with(hash_including(para_quem: 'Quem pedir o link', base: nil, escrita: { assunto_proibido: 'reembolso', tom: 'formal' }))
    end

    it 'prévia: a mensagem que o dono está escrevendo também vai (#3306), e a longa demais é recusada', :aggregate_failures do
      allow(Crm::MetaAds::ComentariosIa::Previa).to receive(:new)
        .and_return(instance_double(Crm::MetaAds::ComentariosIa::Previa, call: { status: 'ready', recebe: { sample: true }, nao: nil }))
      longa = 'a' * (Crm::MetaAdsCommentCare::MESSAGE_LIMIT + 1)

      [['Aqui está: acme.com.br', :ok], [longa, :unprocessable_content]].each do |message, status|
        post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'Quem pedir o link', message: message },
                                       headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(status)
      end
      expect(Crm::MetaAds::ComentariosIa::Previa).to have_received(:new).once
                                                                        .with(hash_including(escrita: { message: 'Aqui está: acme.com.br' }))
    end
  end

  it 'prévia: decide com o "para quem" do dono e a legenda do post (#2424)' do
    classificador = instance_double(Crm::MetaAds::ComentariosIa::Classificador)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(classificador).to receive(:decidir!) { |texto| { 'Quero o e-book' => 'private', 'Lindo!' => 'no_reply' }[texto] }

    post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'Quem pedir o e-book' }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('recebe' => include('text' => 'Quero o e-book'), 'nao' => include('text' => 'Lindo!'))
    expect(Crm::MetaAds::ComentariosIa::Classificador).to have_received(:new).with(hash_including(legenda: 'E-book de bolos por R$ 29'))
  end

  it 'prévia: IA fora do ar é falha (422 ai_unavailable), nunca uma prévia vazia' do
    classificador = instance_double(Crm::MetaAds::ComentariosIa::Classificador)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(classificador).to receive(:decidir!).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel.new('ai_unavailable'))

    post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'Quem pedir o e-book' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'ai_unavailable')
  end

  it 'prévia: "para quem" acima do limite do cuidado é recusado antes de perguntar à IA' do
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new)
    longo = 'a' * (Crm::MetaAdsCommentCare::NOTE_LIMIT + 1)

    post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: longo }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'invalid_para_quem')
    expect(Crm::MetaAds::ComentariosIa::Classificador).not_to have_received(:new)
  end

  # #3306: só no comentário não há mensagem, frase nem "para quem".
  it 'só no comentário: liga e mostra a prévia sem mensagem nem "para quem"', :aggregate_failures do
    allow(Crm::MetaAds::ComentariosIa::Previa).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Previa, call: { status: 'ready', recebe: nil, nao: nil, publico: nil }))

    post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: '', modes: ['comment'], agent_id: nil },
                                   headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAds::ComentariosIa::Previa).to have_received(:new).with(hash_including(quem: { modes: ['comment'], agent_id: nil }))

    put "#{base}/cuidado", params: { perfil: perfil, message: '', para_quem: '', phrases: [], status: 'on', modes: ['comment'] },
                           headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('care' => 'on', 'modes' => ['comment'])
    expect(response.parsed_body['responders'].sole).to include('network' => 'instagram', 'escolhido' => false)
  end

  describe 'como o privado chega (#3306)' do
    let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new('PK'), filename: 'tabela.xlsx', content_type: 'application/zip') }
    let(:textos) { attributes_for(:crm_meta_ads_comment_care, :so_quem_segue)[:path_texts] }
    let(:care) { Crm::MetaAdsCommentCare.sole }

    def salvar(**mudancas)
      put "#{base}/cuidado", params: corpo.merge(mudancas), headers: admin.create_new_auth_token, as: :json
      response.parsed_body
    end

    it 'sem escolher, entrega direto; com o convite, guarda o texto, o link e o arquivo, e o painel os devolve', :aggregate_failures do
      expect(salvar).to include('delivery' => 'direct', 'follow_available' => true, 'button' => nil, 'file' => nil)

      lido = salvar(delivery: 'invite', invite_text: 'Segue a gente!', button: { title: 'Ver', url: 'https://loja.com' }, file: blob.signed_id)

      expect(lido).to include('delivery' => 'invite', 'invite_text' => 'Segue a gente!',
                              'button' => { 'title' => 'Ver', 'url' => 'https://loja.com' })
      expect(lido['file']).to include('name' => 'tabela.xlsx', 'size' => 2)
    end

    it 'pausar sem os campos não mexe em nada; nulo tira o link e o arquivo', :aggregate_failures do
      salvar(delivery: 'followers', path_texts: textos, button: { title: 'Ver', url: 'https://loja.com' }, file: blob.signed_id)
      expect(salvar(status: 'paused')).to include('delivery' => 'followers', 'path_texts' => textos, 'button' => be_present, 'file' => be_present)
      expect(salvar(button: nil, file: nil)).to include('delivery' => 'followers', 'button' => nil, 'file' => nil)
    end

    it 'só para quem segue: o painel conta em que ponto do caminho as pessoas estão' do
      salvar(delivery: 'followers', path_texts: textos)
      Crm::MetaAdsCommentPath.create!(account: account, care: care, inbox: canal.inbox, comment_id: '1', asked_at: 1.hour.ago, tapped_at: 1.hour.ago)
      Crm::MetaAdsCommentPath.create!(account: account, care: care, inbox: canal.inbox, comment_id: '2', asked_at: 1.hour.ago)

      get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['results']['path']).to eq('asked' => 2, 'tapped' => 1, 'received' => 0, 'new_followers' => 0)
    end

    it 'antes de escolher o privado, a tela não recebe nenhuma entrega marcada' do
      get "#{base}/cuidado", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('delivery' => nil, 'follow_available' => true)
    end

    it 'o que veio na forma errada é recusado, sem gravar', :aggregate_failures do
      { delivery: 'todos', invite_text: { a: 1 }, button: 'https://loja.com', file: 'blob-inventado', path_texts: 'oi' }.each do |campo, valor|
        expect(salvar(campo => valor)).to eq('error' => "invalid_#{campo}")
      end
      expect(salvar(delivery: 'invite')).to eq('error' => 'invalid_invite_text')
      expect(salvar(delivery: 'followers')).to eq('error' => 'invalid_path_texts')
      expect(Crm::MetaAdsCommentCare.count).to eq(0)
    end

    it 'a prévia recebe a entrega escolhida, com o convite e o link da tela' do
      allow(Crm::MetaAds::ComentariosIa::Previa).to receive(:new)
        .and_return(instance_double(Crm::MetaAds::ComentariosIa::Previa, call: { status: 'ready', recebe: nil, nao: nil }))

      entrega = { delivery: 'invite', invite_text: 'Segue!', button: { title: 'Ver', url: 'https://loja.com/' }, file: nil }
      post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'Quem pedir', **entrega },
                                     headers: admin.create_new_auth_token, as: :json

      expect(Crm::MetaAds::ComentariosIa::Previa).to have_received(:new)
        .with(hash_including(quem: hash_including(delivery: 'invite', invite_text: 'Segue!', file: nil,
                                                  button: { 'title' => 'Ver', 'url' => 'https://loja.com/' })))
    end
  end

  it 'modo ou agente na forma errada: 422, sem gravar', :aggregate_failures do
    [{ modes: 'comment' }, { modes: [] }, { modes: ['outro'] }].each do |errado|
      put "#{base}/cuidado", params: corpo.merge(errado), headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'invalid_modes')
    end
    [{ agent_id: { id: 1 } }, { agent_id: 0 }].each do |errado|
      put "#{base}/cuidado", params: corpo.merge(errado), headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'invalid_agent')
    end
    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it 'rascunho: o começo da mensagem sai da legenda do post lida na Meta, não do que a tela mandar' do
    allow(SeusPosts::Posts).to receive(:para).and_return(
      instance_double(SeusPosts::PostsInstagram, perform: { status: 'ok', normal: {},
                                                            posts: [{ id: post_id, created_time: 1.day.ago.iso8601, text: 'E-book por R$ 29' }] })
    )
    rascunho = instance_double(Crm::MetaAds::ComentariosIa::Rascunho, call: { status: 'ready', message: 'Oi! Sai por R$ 29.' })
    allow(Crm::MetaAds::ComentariosIa::Rascunho).to receive(:new).and_return(rascunho)

    post "#{base}/cuidado/rascunho", params: { perfil: perfil, legenda: 'plantada' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('status' => 'ready', 'message' => 'Oi! Sai por R$ 29.')
    expect(Crm::MetaAds::ComentariosIa::Rascunho).to have_received(:new)
      .with(account: account, target_kind: 'post', target_id: post_id, legenda: 'E-book por R$ 29')
  end

  it 'rascunho: a IA fora do ar é 422 ai_unavailable (a tela abre o campo vazio)' do
    allow(Crm::MetaAds::ComentariosIa::Rascunho).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Rascunho, call: { status: 'ai_unavailable' }))

    post "#{base}/cuidado/rascunho", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'ai_unavailable')
  end

  it 'o painel também confere que o post é do perfil: post de outro perfil é 404, sem ler os comentários dele' do
    outro_post = "/api/v1/accounts/#{account.id}/seus_posts/posts/17900000000000002/cuidado"
    get outro_post, params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body).to eq('error' => 'post_not_found')
  end

  it 'agente sem posts_manage recebe 403 antes de qualquer leitura na Meta' do
    agente = create(:user, account: account, role: :agent)
    create(:inbox_member, user: agente, inbox: canal.inbox)
    allow(Pundit).to receive(:policy!).and_call_original
    allow(Pundit).to receive(:policy!).with(anything, :seus_posts).and_return(instance_double(SeusPostsPolicy, index?: true, manage?: false))

    put "#{base}/cuidado", params: corpo, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    post "#{base}/cuidado/previa", params: { perfil: perfil, para_quem: 'x' }, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    post "#{base}/cuidado/rascunho", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    post "#{base}/cuidado/ler_antigos", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    post "#{base}/cuidado/comentarios/101/privado", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    %w[mandar_de_novo mandar_a_quem_pediu promessa].each do |acao|
      post "#{base}/cuidado/#{acao}", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
    end

    expect(SeusPosts::Posts).not_to have_received(:para)
  end

  it '"Pausar todos" muda tudo de uma vez, mesmo cuidado antigo que não passaria na validação de hoje, e audita depois' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    antigo = create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '17900000000000008',
                                                network: 'instagram', inbox: canal.inbox, status: 'on')
    antigo.update_column(:message, 'ã' * 600) # rubocop:disable Rails/SkipsModelValidations

    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'paused' },
                                                              headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(Crm::MetaAdsCommentCare.pluck(:status)).to all(eq('paused'))
    auditoria = Audited.audit_class.where(action: 'seus_posts_comment_care').order(:id).last
    expect(auditoria.audited_changes).to include('action' => 'all', 'status' => 'paused',
                                                 'post_ids' => contain_exactly(post_id, '17900000000000008'))
  end

  it '"Voltar a cuidar de todos" só liga o cuidado que passa na validação de hoje; o outro fica pausado na lista' do
    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json
    antigo = create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '17900000000000008',
                                                network: 'instagram', inbox: canal.inbox, status: 'paused')
    antigo.update_column(:message, 'ã' * 600) # rubocop:disable Rails/SkipsModelValidations

    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'on' },
                                                              headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['cuidados'].to_h { |item| [item['post_id'], item['care']] })
      .to eq(post_id => 'on', '17900000000000008' => 'paused')
    auditoria = Audited.audit_class.where(action: 'seus_posts_comment_care').order(:id).last
    expect(auditoria.audited_changes).to include('status' => 'on', 'post_ids' => [post_id])
    expect(Crm::MetaAdsCommentCare.find_by(target_id: post_id).started_at).to be_within(5.seconds).of(Time.current)
  end

  # #2520: "Voltar a cuidar de todos" no Facebook assina o `feed` da Página, como ligar um cuidado (AssinarFeedJob).
  it '"Voltar a cuidar de todos" passa cada cuidado religado pela assinatura do feed; pausar, não' do
    put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json
    allow(Crm::MetaAds::ComentariosIa::AssinarFeedJob).to receive(:para!)

    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'on' },
                                                              headers: admin.create_new_auth_token, as: :json
    expect(Crm::MetaAds::ComentariosIa::AssinarFeedJob).to have_received(:para!)
      .with(having_attributes(target_id: post_id, status: 'on')).once

    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'paused' },
                                                              headers: admin.create_new_auth_token, as: :json
    expect(Crm::MetaAds::ComentariosIa::AssinarFeedJob).to have_received(:para!).once
  end

  it 'texto em forma errada (objeto no lugar de texto, frases que não são lista) é recusado, não vira vazio' do
    put "#{base}/cuidado", params: corpo.merge(message: { 'texto' => 'oi' }), headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('error' => 'invalid_message')

    put "#{base}/cuidado", params: corpo.merge(phrases: 'Te chamei'), headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('error' => 'invalid_phrases')

    expect(Crm::MetaAdsCommentCare.count).to eq(0)
  end

  it 'a lista conta só as conversas que quem abre vê' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    care = Crm::MetaAdsCommentCare.sole
    outra_caixa = create(:inbox, account: account)
    create(:conversation, account: account, inbox: outra_caixa,
                          additional_attributes: { 'meta_ads_comment' => { 'care_id' => care.id, 'private_reply' => true } })
    agente = create(:user, account: account, role: :agent)
    create(:inbox_member, user: agente, inbox: canal.inbox)
    allow(Pundit).to receive(:policy!).and_call_original
    allow(Pundit).to receive(:policy!).with(anything, :seus_posts).and_return(instance_double(SeusPostsPolicy, index?: true, manage?: false))

    get "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
    expect(response.parsed_body['cuidados'].sole['results']).to eq('sent' => 0, 'replied' => 0, 'public' => 0)

    get "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['cuidados'].sole['results']).to eq('sent' => 1, 'replied' => 0, 'public' => 0)
  end

  it 'resumo: antes do clique, só o que o código conta, sem nenhuma IA (#2454)' do
    allow(Crm::Ai::ResponsesClient).to receive(:new)
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new)

    get "#{base}/resumo", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('status' => 'ready', 'waiting' => 3, 'private_window' => 2, 'network_status' => { 'instagram' => 'ready' })
    expect(Crm::MetaAds::ComentariosIa::Classificador).not_to have_received(:new)
    expect(Crm::Ai::ResponsesClient).not_to have_received(:new)
    expect(Crm::AiUsageEvent.count).to eq(0)
  end

  it 'a lista: o estado do cuidado de cada post, para o selo "Cuidando"' do
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json

    get "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['cuidados']).to eq([{ 'post_id' => post_id, 'care' => 'on', 'network' => 'instagram', 'modes' => ['private'],
                                                      'results' => { 'sent' => 0, 'replied' => 0, 'public' => 0 } }])
  end

  it 'a lista é só do perfil: o cuidado de outro perfil da conta não aparece nem é pausado' do
    outro = create(:channel_instagram, account: account, instagram_id: '17841400000000002', provider_name: 'outraloja')
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '17900000000000009', network: 'instagram',
                                       inbox: outro.inbox, message: 'Oi', status: 'on')
    put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json

    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'paused' },
                                                              headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['cuidados'].map { |item| [item['post_id'], item['care']] }).to eq([[post_id, 'paused']])
    expect(Crm::MetaAdsCommentCare.find_by(target_id: '17900000000000009').status).to eq('on')
  end

  it '"Pausar todos": recusa status desconhecido e agente sem posts_manage' do
    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'off' },
                                                              headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    agente = create(:user, account: account, role: :agent)
    create(:inbox_member, user: agente, inbox: canal.inbox)
    put "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil, status: 'paused' },
                                                              headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it 'agente que vê a caixa, sem posts_manage: vê o painel, mas não liga' do
    agente = create(:user, account: account, role: :agent)
    create(:inbox_member, user: agente, inbox: canal.inbox)
    allow(Pundit).to receive(:policy!).and_call_original
    allow(Pundit).to receive(:policy!).with(anything, :seus_posts).and_return(instance_double(SeusPostsPolicy, index?: true, manage?: false))

    get "#{base}/cuidado", params: { perfil: perfil }, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)

    put "#{base}/cuidado", params: corpo, headers: agente.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
  end

  describe 'vender na conversa (#4010)' do
    let(:venda) { Crm::MetaAds::ComentariosIa::Venda }
    let(:lido) { venda::LerOTexto::Lido.new(excerpts: [{ 'kind' => 'price', 'text' => 'R$ 97' }], broken_link: false) }
    let(:da_venda) { { perfil: perfil, sells_text: 'Curso por R$ 97', entry: { action: 'cria', name: 'Ana' } } }

    before do
      account.enable_features!(venda::FLAG)
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
      allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
      allow(Crm::MetaAds::ComentariosIa::ChaveDaConta).to receive(:de).and_return('chave-de-teste')
      allow(venda::LerOTexto).to receive(:new).and_return(instance_double(venda::LerOTexto, call: lido))
      put "#{base}/cuidado", params: corpo, headers: admin.create_new_auth_token, as: :json
    end

    def pedir(verbo, quem: admin, **corpo)
      public_send(verbo, "#{base}/cuidado#{'/venda' unless verbo == :get}", params: { perfil: perfil }.merge(corpo),
                                                                            headers: quem.create_new_auth_token, as: :json)
    end

    it 'lê, começa, muda e para', :aggregate_failures do
      pedir(:get)
      expect(response.parsed_body['sale']).to include('available' => true, 'selling_since' => nil, 'entry' => { 'action' => 'cria', 'name' => 'Ana' })

      pedir(:put, **da_venda)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['sale']).to include('sells_text' => 'Curso por R$ 97',
                                                      'attendant' => include('name' => 'Ana', 'only_welcomes' => false))
      comecou = response.parsed_body.dig('sale', 'selling_since')

      pedir(:put, sells_text: 'Curso por R$ 97, com 3 aulas')
      expect(response.parsed_body['sale']).to include('sells_text' => 'Curso por R$ 97, com 3 aulas', 'selling_since' => comecou)

      pedir(:delete)
      expect(response.parsed_body['sale']).to include('sells_text' => 'Curso por R$ 97, com 3 aulas', 'selling_since' => nil,
                                                      'attendant' => include('only_welcomes' => true))
    end

    it 'para de vender o post apagado ou antigo, que a Meta não mostra mais', :aggregate_failures do
      pedir(:put, **da_venda)
      allow(SeusPosts::Posts).to receive(:para).and_return(
        instance_double(SeusPosts::PostsInstagram, perform: { status: 'ok', posts: [], normal: {} })
      )
      Rails.cache.clear
      pedir(:delete)

      expect(response).to have_http_status(:ok)
      expect(Crm::MetaAdsCommentCare.sole.selling_since).to be_nil
    end

    it 'mudou quem ia responder: 422 e nada é criado', :aggregate_failures do
      pedir(:put, **da_venda, entry: { action: 'cria', name: 'Clara' })

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('attendant_changed')
      expect(Autonomia::Agents::Agent.where(account: account)).to be_empty
    end

    it 'quem só vê recebe 403 ao escrever; quem não mexe em agentes não põe ninguém no Direct', :aggregate_failures do
      quem = create(:user, account: account, role: :agent)
      create(:inbox_member, user: quem, inbox: canal.inbox)
      funcao = CustomRole.create!(account: account, name: 'Posts', permissions: %w[posts_view])
      AccountUser.find_by(account: account, user: quem).update!(custom_role: funcao)
      %i[put delete].each do |verbo|
        pedir(verbo, quem: quem, **da_venda)
        expect(response).to have_http_status(:forbidden)
      end

      funcao.update!(permissions: %w[posts_manage])
      pedir(:put, quem: quem, **da_venda)
      expect(response).to have_http_status(:forbidden)
      expect(Autonomia::Agents::Agent.where(account: account)).to be_empty
    end

    it 'o painel traz quem espera, quantas quiseram comprar e o texto do último post', :aggregate_failures do
      pedir(:put, **da_venda)
      expect(response.parsed_body['sale']).to include('waiting' => [], 'wanted' => 0, 'direct_stopped' => false, 'last_text' => 'Curso por R$ 97')
      get "/api/v1/accounts/#{account.id}/seus_posts/cuidados", params: { perfil: perfil }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['cuidados'].sole).to include('selling' => true)

      Autonomia::Agents::Agent.where(account: account).sole.update!(status: :paused)
      pedir(:get)
      expect(response.parsed_body['sale']).to include('direct_stopped' => true, 'entry' => { 'action' => 'poe', 'name' => 'Ana' }, 'attendant' => nil)
    end

    it 'pede o exemplo à IA fora da requisição, e só quem pode vender aqui lê o resultado', :aggregate_failures do
      exemplo = { status: 'ready', person: 'quero', reply: 'R$ 97', broken_link: false }
      ida = instance_double(venda::Exemplo, call: exemplo)
      allow(venda::Exemplo).to receive(:new).with(account: account, texto: 'Curso por R$ 97').and_return(ida)
      post "#{base}/cuidado/venda/exemplo", params: da_venda, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:accepted)
      perform_enqueued_jobs(only: Crm::Ai::InteractiveJob)

      endereco = response.parsed_body['poll_url']
      get endereco, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'done', 'result' => include('reply' => 'R$ 97'))

      outra_pessoa = create(:user, account: account, role: :agent)
      get endereco, headers: outra_pessoa.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end

    describe 'quando não deu na hora' do
      before { Crm::MetaAdsCommentCare.delete_all }

      def depois = da_venda.merge(corpo).merge(later: true)
      def tentar = perform_enqueued_jobs(only: venda::ComecarJob)

      def so_ve
        @so_ve ||= create(:user, account: account, role: :agent).tap do |user|
          create(:inbox_member, inbox: canal.inbox, user: user)
          so_posts = CustomRole.create!(account: account, name: 'Só vê posts', permissions: %w[posts_view])
          AccountUser.find_by(account: account, user: user).update!(custom_role: so_posts)
        end
      end

      def pedido_na_tela(quem: admin)
        pedir(:get, quem: quem)
        response.parsed_body['sale']['request']
      end

      def faixa
        get "/api/v1/accounts/#{account.id}/vendas_no_direct", headers: admin.create_new_auth_token, as: :json
        response.parsed_body['not_started']
      end

      def meta_fora
        allow(SeusPosts::Leitura).to receive(:new).and_return(instance_double(SeusPosts::Leitura, post: { status: 'unavailable' }))
      end

      it 'o servidor tenta sozinho: liga o cuidado e começa a vender, sem ler a Meta no pedido', :aggregate_failures do
        allow(SeusPosts::Leitura).to receive(:new).and_call_original
        expect { pedir(:put, **depois) }.to have_enqueued_job(venda::ComecarJob)
        expect(response).to have_http_status(:accepted)
        expect(response.parsed_body).to eq('trying' => true)
        expect(SeusPosts::Leitura).not_to have_received(:new)

        perform_enqueued_jobs(only: venda::ComecarJob)
        expect(Crm::MetaAdsCommentCare.sole).to have_attributes(status: 'on', sells_text: 'Curso por R$ 97', selling_since: be_present,
                                                                created_by: admin)
      end

      it 'a Meta fora: tenta de novo mais tarde; quem parou no meio não é atropelado', :aggregate_failures do
        pedir(:put, **depois)
        fora = instance_double(SeusPosts::Leitura, post: { status: 'unavailable' })
        allow(SeusPosts::Leitura).to receive(:new).and_return(fora)
        expect { perform_enqueued_jobs(only: venda::ComecarJob) }.to have_enqueued_job(venda::ComecarJob).at_least(:once)
        allow(SeusPosts::Leitura).to receive(:new).and_call_original

        travel_to(1.minute.from_now) { put "#{base}/cuidado", params: corpo.merge(status: 'paused'), headers: admin.create_new_auth_token, as: :json }
        perform_enqueued_jobs(only: venda::ComecarJob)
        expect(Crm::MetaAdsCommentCare.sole).to have_attributes(status: 'paused', selling_since: nil)
      end

      describe 'num post que já existe' do
        let(:lido) { venda::LerOTexto::Lido.new(excerpts: [], broken_link: false) }

        before { pedir(:put, **da_venda, **corpo) }

        def care = Crm::MetaAdsCommentCare.sole
        def mais_tarde(texto) = pedir(:put, **depois, sells_text: texto)

        it 'o texto novo é guardado mesmo com o post já vendendo, e a data de começo fica', :aggregate_failures do
          desde = care.selling_since
          mais_tarde('Curso por R$ 80')
          tentar

          expect(care).to have_attributes(sells_text: 'Curso por R$ 80', selling_since: desde)
          expect(Audited.audit_class.last.audited_changes).to include('action' => 'sale_change')
        end

        it 'ler os comentários antigos não cancela a tentativa' do
          mais_tarde('Curso por R$ 80')
          care.update_columns(read_old_at: 1.minute.from_now, updated_at: 1.minute.from_now) # rubocop:disable Rails/SkipsModelValidations
          tentar

          expect(care.sells_text).to eq('Curso por R$ 80')
        end

        it 'ela mudou o preço enquanto a IA lia o texto antigo: vale o último' do
          mais_tarde('Curso por R$ 80')
          leitura = instance_double(venda::LerOTexto)
          allow(leitura).to receive(:call) do
            care.update!(sells_text: 'Curso por R$ 150')
            lido
          end
          allow(venda::LerOTexto).to receive(:new).and_return(leitura)
          tentar

          expect(care.sells_text).to eq('Curso por R$ 150')
          expect(pedido_na_tela).to eq('status' => 'failed', 'error' => 'care_changed', 'sells_text' => 'Curso por R$ 80')
        end

        it 'o mesmo texto com a mensagem do cuidado mudada: a mensagem nova vale' do
          pedir(:put, **depois, message: 'Oi! Quer saber do curso?')
          tentar

          expect(care).to have_attributes(message: 'Oi! Quer saber do curso?', sells_text: 'Curso por R$ 97')
          expect(pedido_na_tela).to be_nil
        end

        it 'parar de vender ou tocar de novo no meio encerra a tentativa', :aggregate_failures do
          mais_tarde('Curso por R$ 80')
          pedir(:delete)
          tentar
          expect(care).to have_attributes(sells_text: 'Curso por R$ 97', selling_since: nil)
          expect(pedido_na_tela).to eq('status' => 'later', 'sells_text' => 'Curso por R$ 80')

          mais_tarde('Curso por R$ 80')
          pedir(:put, **da_venda, sells_text: 'Curso por R$ 60')
          tentar
          expect(care.sells_text).to eq('Curso por R$ 60')
          expect(pedido_na_tela).to be_nil
        end
      end

      it 'dois toques: vale o último texto, com uma atendente e um cuidado só', :aggregate_failures do
        pedir(:put, **depois)
        pedir(:put, **depois, sells_text: 'Curso e livro por R$ 97')
        expect(pedido_na_tela).to eq('status' => 'trying', 'sells_text' => 'Curso e livro por R$ 97')
        tentar

        expect(Crm::MetaAdsCommentCare.sole.sells_text).to eq('Curso e livro por R$ 97')
        expect(Autonomia::Agents::Agent.where(account: account).count).to eq(1)
        expect(pedido_na_tela).to be_nil
        expect(faixa).to eq([])
      end

      it 'tem fim: esgotou, a tela e a faixa dizem que não começou, com o texto dela guardado', :aggregate_failures do
        pedir(:put, **depois)
        meta_fora
        7.times { tentar }
        expect(venda::Pedido.que_nao_deram(account)).to eq([])
        tentar
        expect(venda::ComecarJob).not_to have_been_enqueued

        allow(SeusPosts::Leitura).to receive(:new).and_call_original
        expect(faixa).to eq([{ 'kind' => 'post', 'target_id' => post_id, 'perfil' => perfil, 'error' => 'try_again',
                               'sells_text' => 'Curso por R$ 97', 'selling' => false }])
        expect(pedido_na_tela(quem: so_ve)).to be_nil

        # Abrir o post não é ver o motivo: quem diz isso é a tela (vendas_no_direct/visto).
        expect(pedido_na_tela).to eq('status' => 'failed', 'error' => 'try_again', 'sells_text' => 'Curso por R$ 97')
        expect(faixa.size).to eq(1)
      end

      it 'tocou de novo e também não deu: o texto novo fica guardado, e some quando a venda começa com ele', :aggregate_failures do
        pedir(:put, **depois)
        pedir(:put, **da_venda, sells_text: 'Curso e livro por R$ 97')
        expect(response).to have_http_status(:unprocessable_content)
        expect(pedido_na_tela).to eq('status' => 'later', 'sells_text' => 'Curso e livro por R$ 97')

        pedir(:put, **da_venda, **corpo, sells_text: 'Curso e livro por R$ 97')
        expect(response).to have_http_status(:ok)
        expect(pedido_na_tela).to be_nil
      end

      it 'desistir num post que ainda não tem cuidado para a tentativa, e o que ela escreveu fica guardado', :aggregate_failures do
        pedir(:put, **depois)
        pedir(:delete)
        expect(response).to have_http_status(:ok)
        tentar

        expect(Crm::MetaAdsCommentCare.count).to eq(0)
        expect(pedido_na_tela).to eq('status' => 'later', 'sells_text' => 'Curso por R$ 97')
        expect(faixa).to eq([])
      end

      it 'quem só vê o post não lê o pedido' do
        pedir(:put, **depois)

        expect(pedido_na_tela(quem: so_ve)).to be_nil
      end

      it 'quem perdeu a chave depois do pedido não muda nada' do
        pedir(:put, **depois)
        AccountUser.find_by(account: account, user: admin).update!(role: :agent)
        perform_enqueued_jobs(only: venda::ComecarJob)

        expect(Crm::MetaAdsCommentCare.count).to eq(0)
      end
    end

    it 'com a chave desligada: sem o campo no painel, e 404 ao começar', :aggregate_failures do
      account.disable_features!(venda::FLAG)
      pedir(:get)
      expect(response.parsed_body).not_to have_key('sale')

      pedir(:put, **da_venda)
      expect(response).to have_http_status(:not_found)
    end
  end
end
