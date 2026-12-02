require 'rails_helper'

# #3306: criar, a partir de um post ou anúncio, o agente que só responde comentários, e ver antes como ele responderia.
RSpec.describe 'Criar o agente que só responde comentários', type: :request do
  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:admin) { account_and_user.last }
  let(:post_id) { '17900000000000001' }
  let(:ig_id) { '17841400000000001' }
  let(:ig) { 'https://graph.instagram.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let!(:canal) { create(:channel_instagram, account: account, instagram_id: ig_id, provider_name: 'lojaexemplo') }
  let(:perfil) { "instagram-#{canal.id}" }
  let(:rota) { "/api/v1/accounts/#{account.id}/seus_posts/posts/#{post_id}/cuidado/agente" }
  let(:dados) { { perfil: perfil, nome: ' Bia ', texto: 'Atendemos Campinas.', ligar: 'true', assunto_proibido: 'reembolso' } }

  before do
    Rails.cache.clear
    account.enable_features!('seus_posts', 'meta_ads_comentarios_ia', 'meta_ads_comentarios_instagram')
    lido = { status: 'ok', posts: [{ id: post_id, created_time: 1.day.ago.iso8601 }], normal: {} }
    allow(SeusPosts::Posts).to receive(:para).and_return(instance_double(SeusPosts::PostsInstagram, perform: lido))
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
  end

  def arquivo(nome = 'loja.txt', conteudo = 'Visita com hora marcada.', tipo = 'text/plain')
    Rack::Test::UploadedFile.new(StringIO.new(conteudo), tipo, original_filename: nome)
  end

  def enviar(params, pessoa: admin, para: rota)
    post para, params: params, headers: pessoa.create_new_auth_token
  end

  def pessoa_com(*chaves)
    create(:user, account: account, role: :agent).tap do |pessoa|
      create(:inbox_member, inbox: canal.inbox, user: pessoa)
      funcao = CustomRole.create!(account: account, name: chaves.join(' '), permissions: chaves)
      AccountUser.find_by(account: account, user: pessoa).update!(custom_role: funcao)
    end
  end

  def nada_criado
    expect([Autonomia::Agents::Agent.count, Autonomia::Agents::Source.count, Crm::MetaAdsCommentCare.count]).to eq([0, 0, 0])
  end

  describe 'no post' do
    it 'cria e já liga no post, só no comentário, sem caixa nenhuma', :aggregate_failures do
      enviar(dados)

      agente = Autonomia::Agents::Agent.sole
      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to eq('agente' => { 'id' => agente.id, 'name' => 'Bia' }, 'ligou' => true)
      expect(agente).to have_attributes(so_comentarios?: true, status: 'active', enabled: true, mode: 'manual', actuation: 'external',
                                        instruction: 'Atendemos Campinas.', created_by: admin, tem_onde_trabalhar?: true)
      expect(agente.agent_inboxes).to be_empty
      expect(agente.instruction_versions.count).to eq(1)
      expect(Crm::MetaAdsCommentCare.sole).to have_attributes(target_id: post_id, status: 'on', modes: ['comment'], agent: agente,
                                                              message: nil, assunto_proibido: 'reembolso')
    end

    it 'só cria, sem mexer no post, quando a pessoa ainda vai escolher o resto', :aggregate_failures do
      enviar(dados.except(:ligar))

      expect(response.parsed_body).to include('ligou' => false)
      expect(Autonomia::Agents::Agent.sole.so_comentarios?).to be(true)
      expect(Crm::MetaAdsCommentCare.count).to eq(0)
    end

    it 'sem contar nada, ele nasce e responde com o que o post diz' do
      enviar(dados.merge(texto: ' '))

      expect(response).to have_http_status(:created)
      expect(Autonomia::Agents::Agent.sole.instruction).to be_nil
    end

    it 'o arquivo vira material dele e é lido em segundo plano', :aggregate_failures do
      expect { enviar(dados.merge(arquivo: arquivo)) }.to have_enqueued_job(Autonomia::Agents::Knowledge::IngestJob)

      material = Autonomia::Agents::Agent.sole.sources.sole
      expect(material).to have_attributes(source_type: 'txt', reference: 'loja.txt', care_id: nil)
      expect(material.file.download).to eq('Visita com hora marcada.')
    end

    it 'o post que respondia no privado guarda a mensagem e as frases do dono', :aggregate_failures do
      antes = create(:crm_meta_ads_comment_care, account: account, target_id: post_id, inbox: canal.inbox, para_quem: 'Quem pedir')

      enviar(dados)

      expect(antes.reload).to have_attributes(modes: ['comment'], agent: Autonomia::Agents::Agent.sole, para_quem: 'Quem pedir',
                                              message: a_string_including('projeto de decoração'), phrases: include('Te chamei no privado 😊'))
    end

    it 'sem mandar o assunto, fica o que o dono já tinha escrito; em branco, sai', :aggregate_failures do
      cuidado = create(:crm_meta_ads_comment_care, account: account, target_id: post_id, inbox: canal.inbox, assunto_proibido: 'reembolso')

      enviar(dados.except(:assunto_proibido))
      expect(cuidado.reload.assunto_proibido).to eq('reembolso')

      enviar(dados.merge(assunto_proibido: ''))
      expect(cuidado.reload.assunto_proibido).to be_nil
    end

    it 'tudo ou nada: o post que não liga não deixa agente criado', :aggregate_failures do
      enviar(dados.merge(assunto_proibido: 'a' * (Crm::MetaAdsCommentCare::FRASE_DO_DONO_LIMIT + 1), arquivo: arquivo))

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('error' => 'invalid_assunto_proibido')
      nada_criado
    end

    it 'sem nome não cria' do
      enviar(dados.merge(nome: ' '))

      expect(response).to have_http_status(:unprocessable_content)
      nada_criado
    end

    it 'recusa o arquivo que ele não lê e o que veio como texto, que seria o id de um arquivo de outra pessoa', :aggregate_failures do
      [arquivo('foto.png', 'x', 'image/png'), arquivo('programa.exe', 'x', 'application/octet-stream'), 'id-de-um-arquivo'].each do |ruim|
        enviar(dados.merge(arquivo: ruim))

        expect(response.parsed_body).to eq('error' => 'invalid_file')
      end
      nada_criado
    end

    it 'recusa texto na forma errada' do
      enviar(dados.merge(texto: { a: 'b' }))

      expect(response.parsed_body).to eq('error' => 'invalid_texto')
      nada_criado
    end
  end

  describe 'quem pode' do
    it 'precisa das duas chaves, a de criar agente e a do post, e recusa antes de ler o post na Meta', :aggregate_failures do
      respostas = [pessoa_com('posts_manage'), pessoa_com('posts_view', 'autonomia_manage')].product([rota, "#{rota}/ensaio"])
                                                                                            .map do |pessoa, para|
        enviar(dados, pessoa: pessoa, para: para)
        response.status
      end

      expect(respostas).to eq([401, 401, 403, 403])
      expect(SeusPosts::Posts).not_to have_received(:para)
      nada_criado
    end

    it 'com as duas, cria sem ser administrador' do
      enviar(dados, pessoa: pessoa_com('posts_manage', 'autonomia_manage'))

      expect(response).to have_http_status(:created)
    end

    it 'com os agentes desligados na conta, ou sem a flag do cuidado, a rota não existe', :aggregate_failures do
      allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(false)
      enviar(dados)
      expect(response).to have_http_status(:not_found)

      allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
      account.disable_features!('meta_ads_comentarios_ia')
      enviar(dados)
      expect(response).to have_http_status(:not_found)
      nada_criado
    end
  end

  describe 'o ensaio' do
    let(:corpos) { [] }

    before do
      chave_da(:hook)
      allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new)
        .and_return(instance_double(Crm::MetaAds::ComentariosIa::Classificador, decidir!: 'public'))
      allow(Autonomia::Agents::Config).to receive(:active_embedding_model).and_return(Autonomia::Agents::Config::EMBEDDING_MODEL_SMALL)
      allow(Autonomia::Agents::EmbeddingService).to receive(:new)
        .and_return(instance_double(Autonomia::Agents::EmbeddingService, embed: Array.new(1536, 0.01)))
      stub_post([{ id: '101', text: 'Atendem em Campinas?', timestamp: 1.hour.ago.iso8601, from: { id: 'f1', username: 'pessoa.exemplo' } }])
      stub_request(:post, 'https://api.openai.com/v1/responses').to_return do |request|
        corpos << JSON.parse(request.body)
        resposta = { reply: 'Atendemos sim, Campinas inteira!', confidence: 0.95, should_handoff: false, handoff_reason: nil,
                     used_snippet_ids: [], answered_from_knowledge: true }
        { status: 200, body: { output_text: resposta.to_json }.to_json, headers: json }
      end
    end

    def chave_da(origem)
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste', source: origem }))
    end

    def stub_post(comentarios)
      stub_request(:get, %r{#{ig}/#{post_id}/comments}).to_return(status: 200, headers: json, body: { data: comentarios }.to_json)
      stub_request(:get, %r{#{ig}/#{post_id}\?.*fields=comments_count})
        .to_return(status: 200, headers: json, body: { comments_count: comentarios.size }.to_json)
      stub_request(:get, %r{#{ig}/#{post_id}\?.*fields=caption}).to_return(status: 200, headers: json, body: { caption: 'Sala pequena' }.to_json)
    end

    def pedir(extra = {}, pessoa: admin)
      dados = { perfil: perfil, texto: 'Atendemos Campinas.', perguntas: ['Vocês atendem onde?'] }.merge(extra)
      enviar(dados, pessoa: pessoa, para: "#{rota}/ensaio")
      response.parsed_body
    end

    # O pedido volta na hora; quem chama a IA é o job, e a tela lê o resultado.
    def ensaiar(extra = {}, pessoa: admin)
      pedido = pedir(extra, pessoa: pessoa)
      expect(response).to have_http_status(:accepted)
      expect(corpos).to be_empty
      Crm::Ai::InteractiveJob.perform_now(pedido['id'])
      get pedido['poll_url'], headers: pessoa.create_new_auth_token
      response.parsed_body['result']
    end

    it 'mostra como o agente de verdade responderia, com o texto e o arquivo, sem gravar nada', :aggregate_failures do
      resultado = ensaiar(arquivo: arquivo)

      expect(resultado).to eq(
        'status' => 'ready', 'do_post' => true, 'arquivo_lido' => true, 'assunto_proibido' => '',
        'exemplos' => [{ 'author' => 'pessoa.exemplo', 'text' => 'Atendem em Campinas?', 'network' => 'instagram',
                         'answer' => 'Atendemos sim, Campinas inteira!' }]
      )
      expect(corpos.sole.to_json).to include('Atendemos Campinas.', 'Visita com hora marcada.', 'dentro do próprio comentário')
      nada_criado
    end

    it 'o arquivo que não dá para ler na hora não impede o ensaio, e a tela fica sabendo' do
      resultado = ensaiar(arquivo: arquivo('catalogo.pdf', 'isto não é um PDF', 'application/pdf'))

      expect(resultado).to include('status' => 'ready', 'arquivo_lido' => false)
    end

    it 'vale o assunto que o dono já tinha escrito no post, e a tela fica sabendo qual é', :aggregate_failures do
      create(:crm_meta_ads_comment_care, account: account, target_id: post_id, inbox: canal.inbox, assunto_proibido: 'reembolso')

      expect(ensaiar['assunto_proibido']).to eq('reembolso')
      expect(corpos.sole.to_json).to include('reembolso')
    end

    it 'quem não é administrador também lê o resultado; quem perdeu a chave no meio, não', :aggregate_failures do
      pessoa = pessoa_com('posts_manage', 'autonomia_manage')
      expect(ensaiar(pessoa: pessoa)).to include('status' => 'ready')

      pedido = pedir(pessoa: pessoa)
      CustomRole.find_by(name: 'posts_manage autonomia_manage').update!(permissions: %w[posts_manage])
      get pedido['poll_url'], headers: pessoa.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end

    it 'post sem pergunta: responde às perguntas de exemplo da tela' do
      stub_post([])

      expect(ensaiar).to include('do_post' => false, 'exemplos' => [a_hash_including('text' => 'Vocês atendem onde?')])
    end

    it 'sem a chave de IA da própria conta, diz o motivo e não chama a IA', :aggregate_failures do
      chave_da(:system)

      expect(ensaiar).to include('status' => 'sem_chave')
      expect(corpos).to be_empty
    end
  end

  describe 'no anúncio' do
    around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

    let(:ad_id) { '120254710382770416' }
    let(:rota) { "/api/v1/accounts/#{account.id}/crm/meta_ads_connection/ads/#{ad_id}/cuidado/agente" }

    before do
      create_meta_ads_insights_connection(account)
      anuncio = { id: ad_id, account_id: '2196424464528988', creative: { effective_instagram_media_id: post_id, instagram_user_id: ig_id } }
      stub_request(:get, meta_graph_url(ad_id)).with(query: hash_including({})).to_return(status: 200, headers: json, body: anuncio.to_json)
    end

    it 'cria e já liga no anúncio', :aggregate_failures do
      enviar(dados.except(:perfil))

      expect(response).to have_http_status(:created)
      expect(Crm::MetaAdsCommentCare.sole).to have_attributes(target_kind: 'ad', target_id: ad_id, modes: ['comment'], status: 'on',
                                                              agent: Autonomia::Agents::Agent.sole)
    end

    it 'sem a chave de criar agente, recusa antes de ler o anúncio', :aggregate_failures do
      enviar(dados.except(:perfil), pessoa: pessoa_com('meta_ads_manage'))

      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:get, meta_graph_url(ad_id)).with(query: hash_including({}))).not_to have_been_made
      nada_criado
    end
  end

  it 'a lista de agentes diz quem só responde comentários e de que posts ele cuida, com uma consulta só', :aggregate_failures do
    bia, leo = %w[Bia Léo].map do |nome|
      Autonomia::Agents::Agent.create!(account: account, name: nome, agent_type: 'custom', status: :active, enabled: true,
                                       config: { 'papel' => 'comentarios' })
    end
    ana = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'custom', status: :active, enabled: true)
    cuidados = [bia, bia, leo, ana].map { |agente| create(:crm_meta_ads_comment_care, account: account, agent: agente) }

    consultas = 0
    contar = ->(*, payload) { consultas += 1 if payload[:sql].include?('FROM "crm_meta_ads_comment_cares"') && !payload[:cached] }
    ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') do
      get "/api/v1/accounts/#{account.id}/autonomia/agents", headers: admin.create_new_auth_token, as: :json
    end

    lista = response.parsed_body['payload'].to_h { |agente| [agente['name'], agente.slice('so_comentarios', 'cuida')] }
    expect(lista).to eq(
      'Bia' => { 'so_comentarios' => true, 'cuida' => cuidados.first(2).map { |care| { 'id' => care.id, 'kind' => 'post' } } },
      'Léo' => { 'so_comentarios' => true, 'cuida' => [{ 'id' => cuidados[2].id, 'kind' => 'post' }] },
      'Ana' => { 'so_comentarios' => false, 'cuida' => [] }
    )
    expect(consultas).to eq(1)
  end
end
