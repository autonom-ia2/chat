require 'rails_helper'

# #3474 (funções personalizadas): a Automação livre lê `card.anuncio` com a mesma regra do resto do CRM
# (Crm::AnuncioDeOrigem.ve?, chave `meta_ads_view`). Quem salva sem a chave não grava receita que leia o anúncio, a
# automação cujo dono não a tem lê vazio, e a lista de nomes não vai a quem não vê. Administrador e agente sem função
# seguem vendo. Fica em spec/enterprise: a metade de função personalizada é EE.
RSpec.describe 'Automação livre: anúncio com meta_ads_view (#3474)', :aggregate_failures, :automacao_motor do # rubocop:disable RSpec/DescribeClass
  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funil_e_etapa) { create_crm_pipeline(account: account, user: admin) }
  let(:toque) do
    { 'source' => 'meta_ctwa', 'source_id' => '1', 'touched_at' => '2026-12-05T10:00:00Z', 'ad_name' => 'Seguro auto sem complicação' }
  end
  let(:conversa) { create(:conversation, account: account, status: :open, additional_attributes: { 'campaign_touches' => [toque] }) }
  let(:card) do
    account.crm_cards.create!(pipeline: funil_e_etapa.first, stage: funil_e_etapa.last, title: 'Seguro auto', currency: 'BRL',
                              primary_conversation: conversa, contact: conversa.contact, inbox: conversa.inbox)
  end
  let(:receita) do
    { 'gatilho' => { 'tipo' => 'card.criado', 'funil_id' => funil_e_etapa.first.id,
                     'filtros' => [{ 'campo' => { '$valor' => 'card.anuncio' }, 'op' => 'igual', 'valor' => toque['ad_name'] }] },
      'passos' => [{ 'id' => 'p1', 'tipo' => 'parar' }] }
  end

  def base = %w[automation_manage crm_manage_pipelines crm_view]

  def pessoa_com(permissions)
    user = create(:user, account: account, role: :agent)
    role = CustomRole.create!(account: account, name: "Cargo #{SecureRandom.hex(4)}", permissions: permissions)
    AccountUser.find_by(account: account, user: user).update!(custom_role: role)
    create(:inbox_member, user: user, inbox: conversa.inbox)
    user
  end

  def na_conta(user) = AccountUser.find_by(account: account, user: user)

  def problemas(quem) = Autonomia::Automacao::Receita.new(receita, conta: account, account_user: na_conta(quem)).problemas

  def recusa?(lista) = lista.include?(I18n.t('autonomia.automacao.receita.anuncio_de_origem', passo: 'gatilho', caminho: 'card.anuncio'))

  it 'quem não vê os Anúncios da Meta não salva a receita que lê o anúncio' do
    expect(recusa?(problemas(pessoa_com(base)))).to be(true)
  end

  it 'com a chave, ou sendo administrador, a receita passa' do
    expect(recusa?(problemas(pessoa_com([*base, 'meta_ads_view'])))).to be(false)
    expect(recusa?(problemas(admin))).to be(false)
  end

  it 'a automação cujo dono não vê o anúncio lê vazio; com a chave, lê o nome' do
    sem = pessoa_com(base)
    com = pessoa_com([*base, 'meta_ads_view'])

    expect(Autonomia::Automacao::Valores.new(alvo: card, quem: sem).ler('card.anuncio')).to be_nil
    expect(Autonomia::Automacao::Valores.new(alvo: card, quem: com).ler('card.anuncio')).to eq(toque['ad_name'])
  end

  it 'com o nome vindo do cadastro de anúncios (toque só com o id), quem não vê continua lendo vazio' do
    toque.delete('ad_name')
    toque['source_id'] = '120200000000000001'
    Crm::MetaAdObject.create!(account: account, meta_object_id: toque['source_id'], object_type: 'ad', name: 'Seguro auto sem complicação')
    sem = pessoa_com(base)
    com = pessoa_com([*base, 'meta_ads_view'])

    expect(Autonomia::Automacao::Valores.new(alvo: card, quem: sem).ler('card.anuncio')).to be_nil
    expect(Autonomia::Automacao::Valores.new(alvo: card, quem: com).ler('card.anuncio')).to eq('Seguro auto sem complicação')
    expect(Autonomia::Automacao::NomesDeAnuncio.para(account, sem, na_conta(sem))).to eq([])
    expect(Autonomia::Automacao::NomesDeAnuncio.para(account, com, na_conta(com))).to eq(['Seguro auto sem complicação'])
  end

  it 'a lista de nomes só vai a quem vê o anúncio' do
    conversa
    sem = pessoa_com(base)
    com = pessoa_com([*base, 'meta_ads_view'])

    expect(Autonomia::Automacao::NomesDeAnuncio.para(account, sem, na_conta(sem))).to eq([])
    expect(Autonomia::Automacao::NomesDeAnuncio.para(account, com, na_conta(com))).to eq([toque['ad_name']])
  end

  it 'o catálogo manda a chave junto do valor, para a tela não o oferecer a quem não pode' do
    item = Autonomia::Automacao::CatalogoDeValores.todos.find { |valor| valor['caminho'] == 'card.anuncio' }

    expect(item['permissao']).to eq('meta_ads_view')
  end
end
