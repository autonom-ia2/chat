require 'rails_helper'

# #4010: quem espera uma pessoa da equipe, no post e na faixa de Seus posts.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Esperando do
  include_context 'with a venda na conversa'

  let(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso', selling_since: 1.day.ago) }

  def pessoa(nome, do_care: care)
    do_post(do_care).tap { |conversa| conversa.contact.update!(name: nome) }
  end

  def fala(conversa, texto = 'Quero!', **outros)
    create(:message, { account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: texto }.merge(outros))
  end

  def quer(conversa, do_care: care, **outros)
    outros[:wants_message] = fala(conversa) unless outros.key?(:wants_message)
    Crm::MetaAdsCommentSale.create!({ account: account, care: do_care, conversation: conversa, wants_at: Time.current }.merge(outros))
  end

  def esperam(quem: dona, **) = described_class.new(account_user: quem, **).call
  def nomes(**) = esperam(**).pluck(:name)

  it 'diz quem é, o que disse, o número e o caminho', :aggregate_failures do
    mari = pessoa('Mari')
    sale = quer(mari, phone: '+5511988881234', best_time: 'à noite')

    expect(esperam.sole).to include(id: mari.display_id, sale_id: sale.id, kind: 'wants', name: 'Mari', said: 'Quero!', phone: '+5511988881234',
                                    best_time: 'à noite', direct_open: true,
                                    comment: { 'network' => 'instagram', 'perfil' => "instagram-#{inbox.channel_id}" },
                                    conversation_path: "/app/accounts/#{account.id}/conversations/#{mari.display_id}")
  end

  it 'a ordem: quer comprar, perguntou o preço, sem resposta; em cada uma, quem espera há mais tempo', :aggregate_failures do
    described_class.anotar!(fala(pessoa('Lu')))
    quer(pessoa('João'), wants_at: nil, wants_message: nil, price_asked_at: 1.hour.ago, price_message: nil)
    quer(pessoa('Nova'))
    quer(pessoa('Mari'), wants_at: 2.hours.ago)

    expect(nomes).to eq(%w[Mari Nova João Lu])
    expect(esperam.pluck(:kind)).to eq(%w[wants wants price no_answer])
  end

  it 'cada pessoa aparece uma vez, pelo motivo mais importante' do
    mari = pessoa('Mari')
    described_class.anotar!(fala(mari))
    quer(mari, price_asked_at: 1.hour.ago)

    expect(esperam.pluck(:kind)).to eq(['wants'])
  end

  it 'com link, quem quis comprar já o recebeu; se deixou o número, espera', :aggregate_failures do
    care.update!(sells_text: 'Curso: exemplo.com', sells_excerpts: [{ 'kind' => 'link', 'text' => 'exemplo.com' }])
    sale = quer(pessoa('Mari'))
    expect(nomes).to be_empty

    sale.update!(phone: '+5511988881234')
    expect(nomes).to eq(['Mari'])
  end

  it 'sai quem foi chamado, disse não, está resolvido ou bloqueado, e volta quando a chamada é desfeita', :aggregate_failures do
    chamada = quer(pessoa('Mari'))
    chamada.update!(contacted_at: Time.current)
    quer(pessoa('João'), declined_at: Time.current)
    resolvida = pessoa('Lu')
    quer(resolvida)
    resolvida.update!(status: :resolved)
    bloqueada = pessoa('Rui')
    quer(bloqueada)
    bloqueada.contact.update!(blocked: true)
    expect(nomes).to be_empty

    chamada.update!(contacted_at: nil)
    expect(nomes).to eq(['Mari'])
  end

  it 'passados 7 dias, fica só quem deixou o número' do
    quer(pessoa('João'), wants_at: 8.days.ago)
    quer(pessoa('Mari'), wants_at: 8.days.ago, phone: '+5511988881234')

    expect(nomes).to eq(['Mari'])
  end

  it 'a equipe respondeu depois, pelo painel ou pelo aplicativo: sai; robô, nota e envio que falhou não tiram ninguém', :aggregate_failures do
    conversas = %w[Mari João Lu Rui Bia].map { |nome| pessoa(nome).tap { |conversa| quer(conversa, wants_at: 1.hour.ago) } }
    pelo_painel, pelo_celular, por_robo, com_nota, falhou = conversas
    fala(pelo_painel, 'Oi', message_type: :outgoing, sender: user)
    fala(pelo_celular, 'Oi', message_type: :outgoing, sender: nil, content_attributes: { external_echo: true })
    fala(por_robo, 'Oi', message_type: :outgoing, sender: create(:agent_bot, account: account))
    fala(com_nota, 'Ligar', message_type: :outgoing, sender: user, private: true)
    fala(falhou, 'Oi', message_type: :outgoing, sender: user, status: :failed)

    expect(nomes).to contain_exactly('Lu', 'Rui', 'Bia')
  end

  describe 'depois da resposta da equipe' do
    let(:mari) { pessoa('Mari') }

    def quer_e_e_respondida
      quer(mari, wants_at: 2.hours.ago, wants_message: fala(mari, created_at: 2.hours.ago)).tap do
        fala(mari, 'Oi', message_type: :outgoing, sender: user, created_at: 1.hour.ago)
      end
    end

    it 'disse de novo que quer comprar: espera outra vez, desde a primeira', :aggregate_failures do
      sale = quer_e_e_respondida
      expect(nomes).to be_empty

      sale.update!(wants_message: fala(mari, 'Quero fechar!'))
      expect(esperam.sole).to include(kind: 'wants', said: 'Quero fechar!', at: sale.wants_at.iso8601)
    end

    it 'perguntou um preço que ninguém respondeu: espera pelo preço' do
      quer_e_e_respondida.update!(price_asked_at: Time.current, price_message: fala(mari, 'E o avançado?'))

      expect(esperam.sole).to include(kind: 'price', said: 'E o avançado?')
    end

    it 'chamada no WhatsApp, volta a escrever que quer: espera de novo', :aggregate_failures do
      sale = quer(mari, wants_message: fala(mari, created_at: 1.hour.ago), contacted_at: 30.minutes.ago)
      expect(nomes).to be_empty

      sale.update!(wants_message: fala(mari, 'Quero fechar!'))
      expect(nomes).to eq(['Mari'])
    end

    it 'respondida no comentário de onde veio: sai, sem depender do que a tela marcou', :aggregate_failures do
      origem!(mari, 'comment_id' => '777')
      described_class.anotar!(fala(mari, 'e aí?', created_at: 2.hours.ago))
      responder = lambda do |at, actor|
        Crm::MetaAdsCommentAction.create!(account: account, network: 'instagram', comment_id: '777', action: 'reply', actor: actor, at: at)
      end
      responder.call(3.hours.ago, 'user')
      responder.call(1.hour.ago, 'ai')
      expect(nomes).to eq(['Mari'])

      responder.call(1.hour.ago, 'user')
      expect(nomes).to be_empty
    end
  end

  it 'a conta de consultas não cresce com as pessoas sem resposta' do
    described_class.anotar!(fala(pessoa('Lu')))
    esperam
    uma = consultas { described_class.new(account_user: dona).send(:sem_resposta) }
    3.times { |vez| described_class.anotar!(fala(pessoa("Lu #{vez}"))) }

    expect(consultas { described_class.new(account_user: dona).send(:sem_resposta) }).to eq(uma)
  end

  it 'quem ficou sem resposta sai quando a atendente responde', :aggregate_failures do
    lu = pessoa('Lu')
    described_class.anotar!(fala(lu, 'e aí?'))
    expect(esperam.sole).to include(kind: 'no_answer', said: 'e aí?', sale_id: nil)

    fala(lu, 'Oi', message_type: :outgoing, sender: create(:agent_bot, account: account))
    expect(nomes).to be_empty
  end

  it 'anotar não apaga o que já estava na conversa, nem mexe em mais nada', :aggregate_failures do
    lu = pessoa('Lu')
    antes = lu.reload.updated_at
    described_class.anotar!(fala(lu))

    expect(lu.reload.additional_attributes['meta_ads_comment']).to include('care_id' => care.id)
    expect(lu.updated_at).to be >= antes
    expect(lu.additional_attributes[described_class::SEM_RESPOSTA].keys).to match_array(%w[message_id at])
  end

  it 'no post, só as pessoas dele, e quantas quiseram comprar', :aggregate_failures do
    outro = create(:crm_meta_ads_comment_care, account: account, inbox: inbox, target_id: '99', sells_text: 'Livro', selling_since: 1.day.ago)
    quer(pessoa('Mari')).update!(contacted_at: Time.current)
    quer(pessoa('Nova'))
    described_class.anotar!(fala(pessoa('Lu')))
    quer(pessoa('João', do_care: outro), do_care: outro)
    described_class.anotar!(fala(pessoa('Rui', do_care: outro)))

    expect(nomes(care: care)).to eq(%w[Nova Lu])
    expect(described_class.new(account_user: dona, care: care).quiseram_comprar).to eq(2)
  end

  it 'parar de vender não tira ninguém' do
    quer(pessoa('Mari'))
    care.update!(selling_since: nil)

    expect(nomes).to eq(['Mari'])
  end

  it 'quem não vê a conversa não vê a pessoa, nem a conta de fora', :aggregate_failures do
    quer(pessoa('Mari'))
    agente_da_equipe = create(:user, account: account, role: :agent)
    dele = agente_da_equipe.account_users.find_by(account: account)
    expect(nomes(quem: dele)).to be_empty
    expect(described_class.new(account_user: dele, care: care).quiseram_comprar).to eq(0)

    create(:inbox_member, inbox: inbox, user: agente_da_equipe)
    expect(nomes(quem: dele)).to eq(['Mari'])
    expect(nomes(quem: create(:user, account: create(:account), role: :administrator).account_users.first)).to be_empty
  end

  it 'com o prazo do Direct vencido, a tela sabe que ali não dá para escrever' do
    mari = pessoa('Mari')
    quer(mari, wants_at: 2.days.ago, wants_message: fala(mari, created_at: 2.days.ago))

    expect(esperam.sole[:direct_open]).to be(false)
  end
end
