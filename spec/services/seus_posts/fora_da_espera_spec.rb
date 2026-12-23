require 'rails_helper'

# #4059: o número de "esperando você" no cartão de Seus posts é o de pessoas na fila de Cuidar dos comentários do mesmo post. As duas contas
# saem dos mesmos comentários: a lista os lê com os posts (SeusPosts::Esperando), e o painel, no post (Fonte).
RSpec.describe SeusPosts::ForaDaEspera do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:canal) { create(:channel_instagram, account: account, instagram_id: '900') }
  let(:inbox) { canal.inbox }
  let(:momentos) do
    { 'c1' => 1.day.ago, 'c2' => 2.days.ago, 'c3' => 9.days.ago, 'c4' => 3.hours.ago, 'c5' => 1.minute.ago, 'c6' => 1.day.ago, 'c7' => 1.day.ago,
      'c8' => 6.days.ago }
  end
  let(:linhas) { momentos.to_h { |id, momento| [id, { from_id: "p#{id}", momento: momento.iso8601, texto: id != 'c7', post_id: 'p1' }] } }
  let(:pendentes) { { 'p1' => { ids: momentos.keys, mais: false } } }
  let!(:care) do
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: 'p1', started_at: 5.days.ago)
  end

  before do
    Rails.cache.clear
    Current.account = account
    account.enable_features!('seus_posts_comentarios', 'meta_ads_comentarios_ia')
  end

  after { Current.reset }

  def acao(comment_id, action, conversation: nil, quando: 1.hour.ago)
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: comment_id, action: action, actor: 'ai',
                                      conversation: conversation)
                             .update_columns(at: quando) # rubocop:disable Rails/SkipsModelValidations
  end

  # O que a Meta devolve para a lista de Seus posts: o perfil, o post e quem espera nele.
  def ler_da_meta
    allow(SeusPosts::NumerosInstagram).to receive(:new)
      .and_return(instance_double(SeusPosts::NumerosInstagram, perform: { status: 'ok', username: 'studioacme' }))
    allow(SeusPosts::Posts).to receive(:para)
      .and_return(instance_double(SeusPosts::PostsInstagram,
                                  perform: { status: 'ok', posts: [{ id: 'p1', created_time: 10.days.ago.iso8601 }], normal: {} }))
    allow(SeusPosts::Esperando).to receive(:new)
      .and_return(instance_double(SeusPosts::Esperando, perform: { status: 'ok', pendentes: pendentes, linhas: linhas }))
  end

  def no_cartao
    ler_da_meta
    Current.user = admin
    viewer = { user: admin, account: account, account_user: AccountUser.find_by(account: account, user: admin) }
    SeusPosts::Leitura.new(account: account, perfil: nil, days: 30, viewer: viewer).perform[:perfil][:posts].first[:waiting]
  end

  # O painel lê os mesmos comentários, sem os que não têm texto (Fonte).
  def na_fila
    lidas = linhas.select { |_id, linha| linha[:texto] }.map do |id, linha|
      { id: id, network: 'instagram', author: id, text: id, momento: Time.zone.parse(linha[:momento]), from_id: linha[:from_id],
        inbox_id: inbox.id, post_id: 'p1' }
    end
    fonte = instance_double(Crm::MetaAds::ComentariosIa::Fonte, ler: { status: 'ready', linhas: lidas, escondidas: [] },
                                                                redes: { 'instagram' => { inbox_id: inbox.id, post_id: 'p1' } })
    Crm::MetaAds::ComentariosIa::Painel.new(account: account, alvo: { 'kind' => 'post', 'post_id' => 'p1', 'networks' => ['instagram'] },
                                            fonte: fonte, conversation_access: ->(_conversation) { true }, viewer: admin)
                                       .payload[:to_see].select { |item| item[:waiting] }.pluck(:id)
  end

  it 'o cartão conta as mesmas pessoas que a fila mostra, no privado, no comentário e com o agente lendo os de antes' do
    atendida = create(:conversation, account: account, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: atendida, message_type: :outgoing, sender: admin, content: 'Já resolvi')
    acao('c1', 'ai_seen')
    acao('c1', 'to_you')
    acao('c2', 'ai_seen')
    acao('c6', 'to_you', conversation: atendida)

    # c3: mais de 7 dias; c5: a IA ainda vai ler; c6: atendida no Direct; c7: só figurinha.
    expect(na_fila).to match_array(%w[c1 c2 c4 c8])
    expect(no_cartao).to eq(4)

    # Respondendo no comentário, o que a IA leu e não pedia resposta (c2) não espera.
    care.update!(modes: ['comment'])
    expect(na_fila).to match_array(%w[c1 c4 c8])
    expect(no_cartao).to eq(3)

    # Os de antes de ligar (c8), com o agente lendo agora.
    care.update!(read_old_at: 1.minute.ago)
    expect(na_fila).to match_array(%w[c1 c4])
    expect(no_cartao).to eq(2)
  end

  it 'sem cuidado no post, ou com ele desligado na conta, contam todos os que não têm resposta' do
    account.disable_features!('meta_ads_comentarios_ia')
    expect(no_cartao).to eq(8)

    account.enable_features!('meta_ads_comentarios_ia')
    care.destroy!
    expect(no_cartao).to eq(8)
  end

  describe 'post com mais comentários do que os lidos' do
    let(:do_anuncio) { { ids: [], mais: true, resto_antigo: true } }
    let(:pendentes) { { 'p1' => { ids: %w[c1], mais: true, resto_antigo: true, anuncios: { '903' => do_anuncio } } } }

    def restam
      described_class.new(account, canal, linhas).sem_o_resto_antigo(pendentes)
    end

    it 'com o cuidado, os de mais de 7 dias não viram "ou mais"; no anúncio sem cuidado, viram' do
      expect(restam['p1']).to include(ids: %w[c1], mais: false)
      expect(restam['p1'][:anuncios]['903'][:mais]).to be(true)

      create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '903', started_at: 5.days.ago)
      expect(restam['p1'][:anuncios]['903'][:mais]).to be(false)
    end

    it 'sem o cuidado, ou com algum recente além dos lidos, continua "ou mais"' do
      pendentes['p1'].delete(:resto_antigo)
      expect(restam['p1'][:mais]).to be(true)

      pendentes['p1'][:resto_antigo] = true
      care.destroy!
      expect(restam['p1'][:mais]).to be(true)
    end
  end

  it 'no anúncio do post, vale o cuidado do anúncio' do
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '903', started_at: 5.days.ago)
    do_anuncio = { 'a1' => { from_id: 'p9', momento: 9.days.ago.iso8601, texto: true, post_id: '7903' },
                   'a2' => { from_id: 'p8', momento: 1.day.ago.iso8601, texto: true, post_id: '7903' } }

    fora = described_class.new(account, canal, linhas.merge(do_anuncio))
                          .ids({ 'p1' => { ids: %w[c1], mais: false, anuncios: { '903' => { ids: %w[a1 a2], mais: false } } } }, [])

    expect(fora).to eq(%w[a1])
  end

  describe 'na Página' do
    let(:pagina) { create(:inbox, account: account, channel: build(:channel_facebook_page, account: account, page_id: '700')).channel }

    before do
      stub_request(:post, %r{graph\.facebook\.com/.*/subscribed_apps}).to_return(status: 200, body: '{}')
      care.update!(modes: %w[private], target_id: '700_1')
    end

    it 'conta sem perguntar à Meta se a Página pode mandar o privado' do
      do_post = { '1' => { from_id: 'p1', momento: 1.day.ago.iso8601, texto: true, post_id: '700_1' } }
      permissoes = stub_request(:get, %r{graph\.facebook\.com/.*/me/permissions})

      expect(described_class.new(account, pagina, do_post).ids({ '700_1' => { ids: %w[1], mais: false } }, [])).to be_empty
      expect(permissoes).not_to have_been_made
    end
  end

  describe 'consultas ao banco' do
    # Quantas consultas a mais cada post com cuidado e alguém sem resposta custa.
    let(:por_post) { 8 }

    def posts_com_cuidado(quantos)
      Array.new(quantos) { |n| "q#{quantos}-#{n}" }.each do |id|
        create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: id, started_at: 5.days.ago)
      end
    end

    def consultas(quantos)
      posts = posts_com_cuidado(quantos)
      esperam = posts.to_h { |id| ["c-#{id}", { from_id: 'p1', momento: 1.day.ago.iso8601, texto: true, post_id: id }] }
      fora = described_class.new(Account.find(account.id), Channel::Instagram.find(canal.id), esperam)
      contar_consultas { fora.ids(posts.index_with { |id| { ids: ["c-#{id}"], mais: false } }, []) }
    end

    def contar_consultas(&)
      total = 0
      contar = ->(*, payload) { total += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) }
      ActiveSupport::Notifications.subscribed(contar, 'sql.active_record', &)
      total
    end

    it 'com 1, 5 e 20 posts, crescem em linha: cada post custa o mesmo' do
      um, cinco, vinte = [1, 5, 20].map { |quantos| consultas(quantos) }

      expect((cinco - um) / 4.0).to be <= por_post
      expect((vinte - cinco) / 15.0).to be <= por_post
    end
  end
end
