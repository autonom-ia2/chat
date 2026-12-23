require 'rails_helper'

# #4059: o cartão de Seus posts (SeusPosts::Esperando) e a fila de Cuidar dos comentários (Crm::MetaAds::ComentariosIa::Fonte) leem os mesmos
# comentários da Meta: quem o cartão conta está na fila. Aqui só o HTTP é simulado: a Meta de mentira obedece à ordem e ao limite pedidos.
RSpec.describe 'Seus posts: o cartão e a fila leem os mesmos comentários' do # rubocop:disable RSpec/DescribeClass
  include MetaAdsHelpers

  let(:account) { create(:account) }
  let(:agora) { Time.zone.parse('2026-12-23 12:00:00') }
  let(:periodo) { Crm::MetaAds::Organico::Periodo.new(30, zona: Time.zone) }
  let(:json) { { 'Content-Type' => 'application/json' } }
  # Do mais novo (1) para o mais velho, um por hora. Só os de `esperam` não têm a resposta da conta.
  let(:numeros) { (1..60).to_a }
  let(:esperam) { [30] }

  around { |example| travel_to(agora) { example.run } }

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  # Os comentários como a Meta os entrega: na ordem e até o limite pedidos.
  # O cursor é quantos já foram entregues.
  def pagina(todos, limite, desde: 0, do_mais_novo: true)
    na_ordem = do_mais_novo ? todos : todos.reverse
    ate = desde + limite
    { data: na_ordem[desde...ate].to_a, paging: { cursors: { after: ate.to_s }, next: todos.size > ate ? 'https://meta/next' : nil }.compact }
  end

  # O primeiro limite dos campos: o dos comentários.
  def limite_dos(campos)
    campos.split('.limit(', 2).last.to_i
  end

  def resposta_da_meta(corpo)
    { status: 200, headers: json, body: corpo.to_json }
  end

  def campos_de(request)
    request.uri.query_values['fields']
  end

  def no_cartao(canal)
    SeusPosts::Esperando.new(channel: canal, periodo: periodo).perform[:pendentes]
  end

  def ler_tudo(fonte)
    fonte.ler(Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new)
  end

  def na_fila(fonte)
    lido = ler_tudo(fonte)
    expect(lido).to include(status: 'ready', incompleta: nil)
    lido[:linhas].pluck(:id)
  end

  describe 'Instagram' do
    let(:canal) { create(:channel_instagram, account: account, instagram_id: '900', provider_name: 'loja') }
    let(:ig) { 'https://graph.instagram.com' }
    let(:comentarios) do
      numeros.map do |n|
        respostas = esperam.include?(n) ? {} : { replies: { data: [{ id: "r#{n}", text: 'Oi', from: { id: '900', username: 'loja' } }] } }
        { id: "c#{n}", text: 'Quanto custa?', timestamp: (agora - n.hours).iso8601, hidden: false, from: { id: "p#{n}", username: "p#{n}" } }
          .merge(respostas)
      end
    end

    def stub_meta(midia)
      stub_request(:get, %r{#{ig}/v[\d.]+/#{midia}/comments\?}).to_return do |request|
        pedido = request.uri.query_values
        resposta_da_meta(pagina(comentarios, pedido['limit'].to_i, desde: pedido['after'].to_i))
      end
      stub_request(:get, %r{#{ig}/v[\d.]+/#{midia}\?}).to_return do |request|
        campos = campos_de(request)
        next resposta_da_meta(id: midia, comments_count: 60) unless campos.include?('comments.limit(')

        resposta_da_meta(id: midia, comments: pagina(comentarios, limite_dos(campos)))
      end
    end

    it 'no post, quem espera na posição 30 está no cartão e na fila' do
      stub_meta('p1')
      stub_request(:get, %r{#{ig}/v[\d.]+/me/media\?}).to_return do |request|
        resposta_da_meta(data: [{ id: 'p1', comments: pagina(comentarios, limite_dos(campos_de(request))) }])
      end

      expect(no_cartao(canal)['p1'][:ids]).to eq(%w[c30])
      expect(na_fila(Crm::MetaAds::ComentariosIa::Fonte.post(canal, 'p1'))).to eq(%w[c30])
    end

    describe 'com mais de 50 comentários dos últimos 7 dias' do
      let(:numeros) { (1..300).to_a }
      let(:esperam) { [30, 110, 230] }
      let(:fonte) { Crm::MetaAds::ComentariosIa::Fonte.post(canal, 'p1') }

      def paginas_pedidas
        a_request(:get, %r{#{ig}/v[\d.]+/p1/comments\?})
      end

      it 'a fila tem todos, e a leitura para na primeira página toda antiga' do
        stub_meta('p1')

        # 7 dias são 168 horas: a quarta página (151 a 200) ainda tem recente; a quinta, não.
        expect(na_fila(fonte)).to eq(%w[c30 c110 c230])
        expect(paginas_pedidas).to have_been_made.times(5)
      end

      it 'um antigo fora da ordem não para a leitura' do
        comentarios[10][:timestamp] = (agora - 20.days).iso8601
        comentarios[49][:timestamp] = (agora - 20.days).iso8601
        stub_meta('p1')

        expect(na_fila(fonte)).to include('c110')
      end

      it 'a cópia da resposta da conta que traz o autor noutra página: o comentário está respondido' do
        comentarios[29][:replies] = { data: [{ id: 'solta', text: 'Oi' }] }
        comentarios[120] = { id: 'solta', text: 'Oi', timestamp: (agora - 121.hours).iso8601, hidden: false, from: { id: '900', username: 'loja' } }
        stub_meta('p1')

        expect(na_fila(fonte)).to eq(%w[c110 c230])
      end

      it 'a segunda página falha: fica o que foi lido, sem erro, e a leitura diz que faltou' do
        stub_meta('p1')
        stub_request(:get, %r{#{ig}/v[\d.]+/p1/comments\?.*after=50}).to_return(status: 500, body: '')

        lido = ler_tudo(fonte)
        expect(lido).to include(status: 'ready', incompleta: 'failed')
        expect(lido[:linhas].pluck(:id)).to eq(%w[c30])
      end

      it 'o tempo acabou: nem pede a segunda página' do
        stub_meta('p1')

        expect(fonte.ler(Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new(segundos: 0))).to include(status: 'ready', incompleta: 'failed')
        expect(paginas_pedidas).to have_been_made.once
      end

      it 'mais comentários recentes do que o teto: a leitura diz que há mais' do
        stub_meta('p1')

        lido = fonte.ler(Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new(paginas: 2))
        expect(lido).to include(status: 'ready', incompleta: 'limit', lida_ate: agora - 100.hours)
        expect(lido[:linhas].pluck(:id)).to eq(%w[c30])
      end

      it 'nas duas redes, a primeira não gasta o tempo da segunda' do
        relogio = 100.0
        allow(Process).to receive(:clock_gettime).and_call_original
        allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { relogio }
        leitura = Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new

        leitura.na_rede(2)
        expect(leitura.prazo).to eq(104.5)
        relogio = 104.5
        leitura.na_rede(1)
        expect(leitura.prazo).to eq(109.0)
      end

      it 'o tempo já gasto lendo o anúncio sai do teto, e a leitura tem sempre 3 segundos' do
        relogio = 100.0
        allow(Process).to receive(:clock_gettime).and_call_original
        allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { relogio }
        prazo = lambda do |gastos|
          comeco = relogio
          relogio += gastos
          leitura = Crm::MetaAds::ComentariosIa::LeituraEmPaginas.new
          leitura.desde(comeco)
          leitura.prazo - relogio
        end

        expect(prazo.call(2)).to eq(7.0)
        expect(prazo.call(8)).to eq(3.0)
      end

      it 'a prévia, o ensaio e o resumo leem uma página só' do
        stub_meta('p1')

        expect(fonte.ler[:linhas].pluck(:id)).to eq(%w[c30])
        expect(paginas_pedidas).to have_been_made.once
      end
    end

    it 'no anúncio do post também' do
      account.enable_features!('meta_ads_hub', 'meta_ads_comentarios_instagram')
      connection = create_meta_ads_insights_connection(account)
      stub_meta('7903')
      stub_request(:get, %r{#{ig}/v[\d.]+/me/media\?}).to_return(resposta_da_meta(data: [{ id: 'p1', comments: { data: [] } }]))
      criado = Crm::MetaAdsCreatedObject.create!(account: account, idempotency_key: SecureRandom.uuid, status: 'created', ad_id: '903',
                                                 ad_account_id: connection.ad_account_id, source_post_id: 'p1',
                                                 source_post_network: 'instagram', activated_at: 1.day.ago)
      Crm::MetaAds::Creation::AdMedia.remember(criado, { 'creative' => { 'effective_instagram_media_id' => '7903' } })
      management = instance_double(Crm::MetaAds::AdManagement,
                                   ad: { 'creative' => { 'effective_instagram_media_id' => '7903', 'instagram_user_id' => canal.instagram_id } })
      anuncio = instance_double(Crm::MetaAds::ComentariosIa::Anuncio, connection: connection, ad_id: '903', management: management,
                                                                      redes: { 'instagram' => { post_id: '7903', inbox: canal.inbox } })

      expect(no_cartao(canal)['p1'][:anuncios]['903'][:ids]).to eq(%w[c30])
      expect(na_fila(Crm::MetaAds::ComentariosIa::Fonte.anuncio(anuncio, %w[instagram]))).to eq(%w[c30])
    end
  end

  describe 'Página' do
    let(:canal) { create(:inbox, account: account, channel: build(:channel_facebook_page, account: account, page_id: '700')).channel }
    # O 40 tem 30 respostas, e a da Página é a última: não vem nas 25 do cartão.
    let(:comentarios) do
      numeros.map do |n|
        { id: "700_#{n}", message: 'Quanto custa?', created_time: (agora - n.hours).iso8601, is_hidden: false, from: { id: "p#{n}", name: "P#{n}" },
          comments: { data: respostas_do(n) } }
      end
    end
    let(:graph) { 'https://graph.facebook.com' }

    before { stub_request(:post, %r{graph\.facebook\.com/.*/subscribed_apps}).to_return(resposta_da_meta(success: true)) }

    def respostas_do(numero)
      da_pagina = { id: "r#{numero}", from: { id: '700', name: 'Loja' } }
      return [] if esperam.include?(numero)
      return [da_pagina] unless numero == 40

      (1..29).map { |n| { id: "o#{n}", from: { id: "x#{n}", name: 'Outra' } } } + [da_pagina]
    end

    def com_as_respostas_pedidas(campos)
      das_respostas = campos.split('comments.limit(').last.to_i
      comentarios.map do |comentario|
        respostas = comentario[:comments][:data]
        comentario.merge(comments: { data: respostas.first(das_respostas),
                                     paging: { next: respostas.size > das_respostas ? 'https://meta/next' : nil }.compact })
      end
    end

    def linhas_para(campos)
      pagina(com_as_respostas_pedidas(campos), limite_dos(campos), do_mais_novo: campos.include?('order(reverse_chronological)'))
    end

    def stub_post
      stub_request(:get, %r{#{graph}/v[\d.]+/700_1\?}).to_return do |request|
        resposta_da_meta(id: '700_1', permalink_url: 'https://www.facebook.com/p/1', comments: linhas_para(campos_de(request)))
      end
      stub_request(:get, %r{#{graph}/v[\d.]+/700_1/comments\?}).to_return do |request|
        pedido = request.uri.query_values
        linhas = pagina(com_as_respostas_pedidas(pedido['fields']), pedido['limit'].to_i, desde: pedido['after'].to_i,
                                                                                          do_mais_novo: pedido['order'] == 'reverse_chronological')
        resposta_da_meta(linhas)
      end
    end

    it 'no post, com a mesma ordem, o mesmo alcance e a mesma regra de "já respondido"' do
      stub_post
      stub_request(:get, %r{#{graph}/v[\d.]+/700/published_posts\?}).to_return do |request|
        resposta_da_meta(data: [{ id: '700_1', comments: linhas_para(campos_de(request)) }])
      end
      stub_request(:get, %r{#{graph}/v[\d.]+/700_40/comments\?}).to_return(resposta_da_meta(data: respostas_do(40)))

      expect(no_cartao(canal)['700_1'][:ids]).to eq(%w[700_30])
      expect(na_fila(Crm::MetaAds::ComentariosIa::Fonte.post(canal, '700_1'))).to eq(%w[700_30])
    end

    it 'com mais de 50 comentários dos últimos 7 dias, a fila tem todos' do
      esperam.push(110)
      numeros.concat((61..240).to_a)
      stub_post

      expect(na_fila(Crm::MetaAds::ComentariosIa::Fonte.post(canal, '700_1'))).to eq(%w[700_30 700_110])
    end

    it 'no anúncio, a fila tem o mesmo alcance' do
      connection = create_meta_ads_insights_connection(account)
      stub_post
      stub_request(:get, meta_graph_url('me/permissions'))
        .to_return(resposta_da_meta(data: [{ permission: 'pages_read_user_content', status: 'granted' }]))
      stub_request(:get, meta_graph_url('700')).with(query: { fields: 'access_token,name' })
                                               .to_return(resposta_da_meta(access_token: 'x', name: 'Loja'))
      management = instance_double(Crm::MetaAds::AdManagement, ad: { 'creative' => { 'effective_object_story_id' => '700_1' } })
      anuncio = instance_double(Crm::MetaAds::ComentariosIa::Anuncio, connection: connection, ad_id: '903', management: management,
                                                                      redes: { 'facebook' => { post_id: '700_1', inbox: canal.inbox } })

      expect(na_fila(Crm::MetaAds::ComentariosIa::Fonte.anuncio(anuncio, %w[facebook]))).to eq(%w[700_30])
    end
  end
end
