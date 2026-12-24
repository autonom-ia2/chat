require 'rails_helper'

RSpec.describe Crm::MetaAdsCommentCare do
  let(:account) { create(:account) }

  it 'cuida de um post ou anúncio uma vez só por conta' do
    create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '179')
    repetido = build(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '179')

    expect(repetido).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, target_kind: 'post', target_id: '179')).to be_valid
  end

  it 'recusa valores fora das listas' do
    expect(build(:crm_meta_ads_comment_care, account: account, target_kind: 'story')).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, network: 'tiktok')).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, status: 'off')).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, handoff: 'robo')).not_to be_valid
  end

  it 'exige a mensagem do privado dentro do limite do Instagram' do
    expect(build(:crm_meta_ads_comment_care, account: account, message: '')).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, message: 'a' * 1001)).not_to be_valid
  end

  it 'conta o limite em bytes, como a Meta: acento e emoji pesam mais de um' do
    expect(build(:crm_meta_ads_comment_care, account: account, message: 'ã' * 500)).to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, message: 'ã' * 501)).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, message: '😀' * 251)).not_to be_valid
  end

  it 'manda no privado só a mensagem do dono, sem nada no fim (decisão do Rodrigo, 30/10)' do
    account.update!(locale: 'pt_BR')
    care = build(:crm_meta_ads_comment_care, account: account, message: ' Oi! O catálogo: loja.com ')

    expect(care.texto_do_privado).to eq('Oi! O catálogo: loja.com')
  end

  it 'exige de uma a três frases públicas curtas' do
    expect(build(:crm_meta_ads_comment_care, account: account, phrases: [])).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, phrases: %w[a b c d])).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, phrases: ['a' * 301])).not_to be_valid
  end

  describe 'o que a dona vende (#4010)' do
    let(:texto) { 'Mentoria de decoração por R$ 497, em https://loja.com/mentoria' }

    def cuidado(**atributos)
      build(:crm_meta_ads_comment_care, account: account, **atributos)
    end

    it 'o cuidado que já existe não vende', :aggregate_failures do
      care = create(:crm_meta_ads_comment_care, account: account).reload

      expect(care).to have_attributes(sells_text: nil, sells_excerpts: [], selling_since: nil)
      expect(care).to be_valid
    end

    it 'só vende com o texto dela, dentro do limite', :aggregate_failures do
      expect(cuidado(selling_since: Time.current)).not_to be_valid
      expect(cuidado(selling_since: Time.current, sells_text: texto)).to be_valid
      expect(cuidado(sells_text: 'a' * 2_001)).not_to be_valid
    end

    it 'só guarda preço e link que estão no texto, iguais', :aggregate_failures do
      trechos = [{ 'kind' => 'price', 'text' => 'R$ 497' }, { 'kind' => 'link', 'text' => 'https://loja.com/mentoria' }]

      expect(cuidado(sells_text: texto, sells_excerpts: trechos)).to be_valid
      expect(cuidado(sells_text: texto, sells_excerpts: [{ 'kind' => 'price', 'text' => 'R$ 397' }])).not_to be_valid
      expect(cuidado(sells_text: nil, sells_excerpts: trechos)).not_to be_valid
    end

    it 'recusa trecho em outro formato', :aggregate_failures do
      [nil, 'R$ 497', ['R$ 497'], [{ 'kind' => 'phone', 'text' => 'R$ 497' }], [{ 'kind' => 'price', 'text' => '' }],
       [{ 'kind' => 'price', 'text' => 497 }]].each do |trechos|
        expect(cuidado(sells_text: texto, sells_excerpts: trechos)).not_to be_valid
      end
    end
  end

  describe 'como o privado chega (#3306)' do
    def cuidado(**atributos)
      build(:crm_meta_ads_comment_care, account: account, **atributos)
    end

    it 'o cuidado que não escolheu entrega direto, sem falar em seguir' do
      expect(described_class.new.delivery).to eq('direct')
    end

    it 'o botão abre um endereço da internet, com um nome que o Instagram não corta', :aggregate_failures do
      botao = ->(url, titulo = 'Ver') { cuidado(button: { 'title' => titulo, 'url' => url }) }

      expect(botao.call('https://loja.com/catalogo?x=1')).to be_valid
      expect(botao.call('https://wa.me/5511999990000')).to be_valid
      ['javascript:alert(1)', 'loja.com', 'https://loja', 'https://loja.com/com espaço', ''].each do |url|
        expect(botao.call(url)).not_to be_valid
      end
      expect(botao.call('https://loja.com', 'a' * 21)).not_to be_valid
      expect(botao.call('https://loja.com', ' ')).not_to be_valid
    end

    it 'o convite precisa do texto; só para quem segue, de todos os textos do caminho', :aggregate_failures do
      expect(cuidado(delivery: 'invite')).not_to be_valid
      expect(cuidado(delivery: 'invite', invite_text: 'Segue a gente!')).to be_valid
      expect(cuidado(delivery: 'followers')).not_to be_valid
      expect(build(:crm_meta_ads_comment_care, :so_quem_segue, account: account)).to be_valid
      sem_um = build(:crm_meta_ads_comment_care, :so_quem_segue, account: account)
      sem_um.path_texts = sem_um.path_texts.merge('ask_button' => 'a' * 21)
      expect(sem_um).not_to be_valid
      expect(cuidado(delivery: 'todos')).not_to be_valid
    end

    it 'com botão, a mensagem inteira cabe no que a Meta aceita junto dele', :aggregate_failures do
      expect(cuidado(message: 'a' * 700)).to be_valid
      expect(cuidado(message: 'a' * 700, button: { 'title' => 'Ver', 'url' => 'https://loja.com' })).not_to be_valid
      expect(cuidado(message: 'a' * 630, delivery: 'invite', invite_text: 'Segue a gente!')).not_to be_valid
    end

    it 'o arquivo é de qualquer tipo, até 40 MB', :aggregate_failures do
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('PK'), filename: 'tabela.xlsx', content_type: 'application/zip')

      expect(cuidado(file: blob)).to be_valid
      blob.update!(byte_size: 41.megabytes)
      expect(cuidado(file: blob)).not_to be_valid
    end

    it 'trocar o arquivo não apaga o de antes: o botão de quem já recebeu continua abrindo' do
      antes, depois = %w[a b].map { |nome| ActiveStorage::Blob.create_and_upload!(io: StringIO.new('PK'), filename: "#{nome}.zip") }
      care = cuidado(file: antes).tap(&:save!)

      expect { care.update!(file: depois) }.not_to have_enqueued_job(ActiveStorage::PurgeJob)
      expect(ActiveStorage::Blob.exists?(antes.id)).to be(true)
    end
  end

  describe '#resposta_publica' do
    let(:care) { build(:crm_meta_ads_comment_care, account: account) }

    it 'reveza as frases, sem repetir em seguida' do
      expect((0..3).map { |vez| care.resposta_publica('private', vez) })
        .to eq(['Te chamei no privado 😊', 'Te mandei os detalhes no privado!', 'Olha o seu privado 💬', 'Te chamei no privado 😊'])
    end

    it 'responde o preço só com a chave do preço ligada' do
      expect(care.resposta_publica('price', 0)).to eq('A partir de R$ 490 😊 Te mandei os detalhes no privado.')

      care.price_reply = nil
      expect(care.resposta_publica('price', 0)).to eq('Te chamei no privado 😊')
    end
  end

  it 'lê a ficha sem oferta como post que não vende' do
    care = build(:crm_meta_ads_comment_care, account: account, offer: nil)

    expect(care.offer?).to be(false)
    expect(build(:crm_meta_ads_comment_care, account: account).offer?).to be(true)
  end

  it 'manda privado só com a ficha da oferta ou com o "para quem" do dono' do
    expect(build(:crm_meta_ads_comment_care, account: account).privado?).to be(true)
    expect(build(:crm_meta_ads_comment_care, account: account, offer: nil).privado?).to be(false)
    expect(build(:crm_meta_ads_comment_care, account: account, offer: nil, para_quem: 'Quem pedir o link').privado?).to be(true)
  end

  it 'limita o "para quem" do dono' do
    expect(build(:crm_meta_ads_comment_care, account: account, para_quem: 'a' * 501)).not_to be_valid
  end

  it 'aceita os temas só pelas chaves dos chips, sem repetir, e o assunto proibido e o tom numa frase (#2458)', :aggregate_failures do
    expect(build(:crm_meta_ads_comment_care, account: account, temas: %w[link price])).to be_valid
    [['pedir o link'], [''], [1], 'link', %w[price price]].each do |temas|
      expect(build(:crm_meta_ads_comment_care, account: account, temas: temas)).not_to be_valid
    end
    expect(build(:crm_meta_ads_comment_care, account: account, assunto_proibido: 'a' * 301)).not_to be_valid
    expect(build(:crm_meta_ads_comment_care, account: account, tom: 'a' * 301)).not_to be_valid
  end

  it 'aceita o tema de pedir o que o post oferece (#3306)' do
    expect(build(:crm_meta_ads_comment_care, account: account, temas: %w[offer])).to be_valid
  end

  # #3306: onde a IA responde e quem responde.
  describe 'onde responde (modes)' do
    it 'sem dizer nada, só no privado, como sempre foi' do
      care = create(:crm_meta_ads_comment_care, account: account).reload

      expect(care).to have_attributes(modes: %w[private], no_privado?: true, no_comentario?: false, public_answers_count: 0)
    end

    it 'aceita um ou os dois, sem repetir, e nada fora da lista', :aggregate_failures do
      [%w[comment], %w[private], %w[comment private]].each do |modes|
        expect(build(:crm_meta_ads_comment_care, account: account, modes: modes)).to be_valid
      end
      [[], %w[comment comment], %w[story], [nil], 'comment', nil].each do |modes|
        expect(build(:crm_meta_ads_comment_care, account: account, modes: modes)).not_to be_valid
      end
    end

    it 'só no comentário, não pede a mensagem nem as frases do privado, e grava sem elas' do
      care = create(:crm_meta_ads_comment_care, account: account, modes: %w[comment], message: nil, phrases: [])

      expect(care.reload).to have_attributes(message: nil, phrases: [])
      care.modes = %w[comment private]
      expect(care).not_to be_valid
      expect(care.errors.attribute_names).to include(:message, :phrases)
    end

    it 'só no comentário, nunca manda o privado, nem com a ficha e o "para quem"' do
      care = build(:crm_meta_ads_comment_care, account: account, modes: %w[comment], para_quem: 'Quem pedir o link')

      expect(care.privado?).to be(false)
    end
  end

  describe 'quem responde (agent)' do
    def agente(conta: account, **atributos)
      Autonomia::Agents::Agent.create!({ account: conta, name: 'Bia', agent_type: 'custom', status: :active, enabled: true }.merge(atributos))
    end

    it 'aceita o agente da conta que fala com cliente, mesmo parado', :aggregate_failures do
      [agente, agente(status: :paused, enabled: false), agente(config: { 'papel' => 'comentarios' })].each do |escolhido|
        expect(build(:crm_meta_ads_comment_care, account: account, agent: escolhido)).to be_valid
      end
    end

    it 'recusa o de outra conta, o que não existe, o copiloto, o rascunho, o de sistema, o apagado e a Lia', :aggregate_failures do
      apagado = agente.tap { |quem| quem.update_columns(deleted_at: Time.current) } # rubocop:disable Rails/SkipsModelValidations
      [agente(conta: create(:account)), agente(actuation: :internal), agente(status: :draft, enabled: false),
       agente(config: { 'system_key' => 'platform_guide' }), apagado, agente(agent_type: 'insurance_quote')].each do |escolhido|
        care = build(:crm_meta_ads_comment_care, account: account, agent: escolhido)
        expect(care).not_to be_valid
        expect(care.errors.attribute_names).to eq([:agent])
      end
      expect(build(:crm_meta_ads_comment_care, account: account, agent_id: 0)).not_to be_valid
    end

    it 'o escolhido excluído depois não trava editar nem pausar o cuidado' do
      escolhido = agente
      care = create(:crm_meta_ads_comment_care, account: account, agent: escolhido)
      Autonomia::Agents::SoftDelete.new(agent: escolhido, actor: nil).perform

      expect(described_class.find(care.id).update(status: 'paused')).to be(true)
    end
  end

  it 'separa os cuidados ativos dos pausados' do
    ativo = create(:crm_meta_ads_comment_care, account: account)
    create(:crm_meta_ads_comment_care, account: account, status: 'paused')

    expect(described_class.on).to contain_exactly(ativo)
  end

  describe '.cuidando' do
    let!(:post) { create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '179') }
    let!(:anuncio) { create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '120') }

    it 'acha o cuidado do post do comentário' do
      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: nil)).to eq(post)
    end

    it 'prefere o cuidado do anúncio quando o comentário veio dele' do
      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: '120')).to eq(anuncio)
    end

    it 'acha o anúncio pelo post do criativo quando o comentário chega sem o id do anúncio' do
      anuncio.update!(post_ids: %w[555_888 17900])

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '555_888', ad_id: nil)).to eq(anuncio)
      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '555_999', ad_id: nil)).to be_nil
    end

    it 'o anúncio vence o post também quando chega só pelo post do criativo' do
      anuncio.update!(post_ids: %w[179])

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: nil)).to eq(anuncio)
    end

    it 'vários anúncios com o mesmo post: vale o mais antigo, sempre' do
      anuncio.update!(post_ids: %w[17900])
      create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '121', post_ids: %w[17900])
      # O UPDATE leva a linha do mais antigo para o fim da tabela: sem ordem, a leitura acharia o mais novo primeiro.
      anuncio.update!(message: 'Oi! Mudei a mensagem.')

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '17900', ad_id: nil)).to eq(anuncio)
    end

    it 'anúncio pausado, com o id dele no comentário: a IA não cuida, e o cuidado do post ligado não entra no lugar dele' do
      anuncio.update!(status: 'paused', post_ids: %w[179])

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: '120')).to be_nil
    end

    # #2520: no Facebook o comentário nunca traz o anúncio, e o post impulsionado é o mesmo do orgânico.
    it 'anúncio pausado, comentário sem o id do anúncio: vale o cuidado do post ligado' do
      anuncio.update!(status: 'paused', post_ids: %w[179], network: 'both')
      post.update!(network: 'facebook')

      expect(described_class.cuidando(network: 'facebook', account_id: account.id, post_id: '179', ad_id: nil)).to eq(post)
      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: nil)).to be_nil
    end

    it 'dois anúncios com o mesmo post, o mais antigo pausado: vale o ligado' do
      anuncio.update!(status: 'paused', post_ids: %w[17900])
      ligado = create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '121', post_ids: %w[17900])

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '17900', ad_id: nil)).to eq(ligado)
    end

    it 'só vale na rede do cuidado; o anúncio das duas redes vale nas duas' do
      expect(described_class.cuidando(network: 'facebook', account_id: account.id, post_id: '179', ad_id: nil)).to be_nil

      anuncio.update!(network: 'both')
      expect(described_class.cuidando(network: 'facebook', account_id: account.id, post_id: nil, ad_id: '120')).to eq(anuncio)
    end

    it 'ignora cuidado pausado e de outra conta' do
      post.update!(status: 'paused')

      expect(described_class.cuidando(network: 'instagram', account_id: account.id, post_id: '179', ad_id: nil)).to be_nil
      expect(described_class.cuidando(network: 'instagram', account_id: create(:account).id, post_id: '179', ad_id: nil)).to be_nil
    end
  end
end
