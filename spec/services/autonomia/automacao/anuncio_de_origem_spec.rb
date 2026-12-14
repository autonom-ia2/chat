require 'rails_helper'

# #3474: o filtro "o último anúncio que o cliente clicou" da automação. O nome é o do anúncio mais recente, entre o formulário
# de anúncio e os cliques (o que abre o WhatsApp); o "contém" de texto acha pedaço; o salvar avisa o valor que a conta
# não tem. A metade de função personalizada (quem não vê o anúncio) fica em spec/enterprise.
RSpec.describe 'Automação livre: anúncio de origem (#3474)', :aggregate_failures, :automacao_motor do # rubocop:disable RSpec/DescribeClass
  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:funil_e_etapa) { create_crm_pipeline(account: account, user: admin) }
  let(:nome_do_carro) { 'Seguro auto sem complicação' }

  def toque(nome, fonte: 'meta_ctwa', quando: '2026-12-05T10:00:00Z', **resto)
    { 'source' => fonte, 'source_id' => SecureRandom.random_number(10**9).to_s, 'touched_at' => quando, 'ad_name' => nome }.merge(resto)
  end

  def conversa_com(*toques)
    create(:conversation, account: account, status: :open, additional_attributes: { 'campaign_touches' => toques })
  end

  def card_da(conversa, **atributos)
    account.crm_cards.create!(pipeline: funil_e_etapa.first, stage: funil_e_etapa.last, title: 'Seguro auto', currency: 'BRL',
                              primary_conversation: conversa, contact: conversa.contact, inbox: conversa.inbox, **atributos)
  end

  def ler(alvo, caminho = 'card.anuncio', quem: admin, mensagem: nil)
    Autonomia::Automacao::Valores.new(alvo: alvo, quem: quem, mensagem: mensagem).ler(caminho)
  end

  describe 'card.anuncio' do
    it 'lê o nome do clique que abriu o WhatsApp, quando não há formulário' do
      expect(ler(card_da(conversa_com(toque(nome_do_carro))))).to eq(nome_do_carro)
    end

    it 'vale o anúncio mais recente: quem entrou por um e depois clicou em outro fica com o segundo' do
      conversa = conversa_com(toque(nome_do_carro, quando: '2026-12-01T10:00:00Z'), toque('Fale com a gente', quando: '2026-12-04T10:00:00Z'))

      expect(ler(card_da(conversa))).to eq('Fale com a gente')
    end

    it 'o formulário antigo perde para o clique novo, e o formulário novo vence o clique antigo' do
      formulario = ->(quando) { { 'meta_lead_form' => { 'ad_name' => 'Apartamento Jardim', 'captured_at' => quando } } }
      clique = -> { conversa_com(toque(nome_do_carro, quando: '2026-12-05T10:00:00Z')) }

      expect(ler(card_da(clique.call, metadata: formulario.call('2026-12-01T10:00:00Z')))).to eq(nome_do_carro)
      expect(ler(card_da(clique.call, metadata: formulario.call('2026-12-06T10:00:00Z')))).to eq('Apartamento Jardim')
    end

    it 'o formulário sem data conta como o mais antigo; sem clique, ele vale' do
      sem_data = { 'meta_lead_form' => { 'ad_name' => 'Apartamento Jardim' } }

      expect(ler(card_da(conversa_com(toque(nome_do_carro)), metadata: sem_data))).to eq(nome_do_carro)
      expect(ler(card_da(conversa_com, metadata: sem_data))).to eq('Apartamento Jardim')
    end

    it 'vale o último toque de anúncio, e o toque que não é anúncio fica de fora' do
      conversa = conversa_com(toque('Seguro de caminhão sem complicação', quando: '2026-12-01T10:00:00Z'),
                              toque(nome_do_carro, quando: '2026-12-03T10:00:00Z'),
                              toque('Post do Instagram', fonte: 'meta_organic', quando: '2026-12-06T10:00:00Z'))

      expect(ler(card_da(conversa))).to eq(nome_do_carro)
    end

    it 'junta os toques das conversas ligadas ao card' do
      principal = conversa_com(toque('Fale com a gente', quando: '2026-12-01T10:00:00Z'))
      outra = conversa_com(toque(nome_do_carro, quando: '2026-12-04T10:00:00Z'))
      card = card_da(principal)
      Crm::CardConversation.create!(account: account, card: card, conversation: outra)

      expect(ler(card)).to eq(nome_do_carro)
    end

    it 'lê vazio sem toque de anúncio com nome' do
      expect(ler(card_da(conversa_com))).to be_nil
      expect(ler(card_da(conversa_com(toque(nil))))).to be_nil
    end

    it 'lê pelo card da conversa no gatilho de mensagem' do
      conversa = conversa_com(toque(nome_do_carro))
      card_da(conversa)
      mensagem = build(:message, conversation: conversa, account: account, message_type: :incoming)

      expect(ler(conversa, mensagem: mensagem)).to eq(nome_do_carro)
    end
  end

  # O toque do clique para o WhatsApp guarda o id do anúncio (`source_id`) e o título (`headline`), sem `ad_name`. O nome sai
  # de onde a tela de Anúncios da Meta o lê: o cadastro de anúncios (com conexão) ou o título do clique (sem conexão).
  describe 'card.anuncio com o toque que não tem o nome gravado' do
    def so_id(id, quando: '2026-12-05T10:00:00Z', **resto)
      { 'source' => 'meta_ctwa', 'source_type' => 'ad', 'source_id' => id, 'touched_at' => quando }.merge(resto)
    end

    def cadastro(id, nome, conta: account)
      Crm::MetaAdObject.create!(account: conta, meta_object_id: id, object_type: 'ad', name: nome, fetched_at: Time.current)
    end

    it 'lê o nome do cadastro pelo id do anúncio do clique' do
      cadastro('120200000000000001', nome_do_carro)

      expect(ler(card_da(conversa_com(so_id('120200000000000001'))))).to eq(nome_do_carro)
    end

    it 'o cadastro vence o nome gravado no toque (o anúncio renomeado), e o gravado vale sem cadastro' do
      cadastro('120200000000000001', nome_do_carro)

      expect(ler(card_da(conversa_com(so_id('120200000000000001', 'ad_name' => 'Nome antigo'))))).to eq(nome_do_carro)
      expect(ler(card_da(conversa_com(so_id('120200000000000002', 'ad_name' => 'Fale com a gente'))))).to eq('Fale com a gente')
    end

    # O caso de produção: conta sem conexão de anúncios (Anúncios sem login). O cadastro só tem a linha da foto do clique, sem
    # nome (Crm::MetaAds::ReferralImageJob), e a tela mostra o título do clique.
    it 'na conta sem conexão de anúncios, vale o título do clique, como na tela de Anúncios' do
      Crm::MetaAdObject.create!(account: account, meta_object_id: '120200000000000003', object_type: 'ad')
      carro = so_id('120200000000000003', 'headline' => nome_do_carro)

      expect(ler(card_da(conversa_com(carro)))).to eq(nome_do_carro)
      expect(ler(card_da(conversa_com(so_id('120200000000000004'))))).to be_nil
      expect(Autonomia::Automacao::NomesDeAnuncio.da_conta(account)).to eq([nome_do_carro])
    end

    it 'sem cadastro, cada clique fica com o próprio nome, e a lista oferece os dois: cada um acha o seu card' do
      so_titulo = conversa_com(so_id('120200000000000006', 'headline' => 'Seguro auto: cote agora'))
      gravado = conversa_com(so_id('120200000000000006', quando: '2026-12-01T10:00:00Z').merge('ad_name' => nome_do_carro))

      expect(ler(card_da(so_titulo))).to eq('Seguro auto: cote agora')
      expect(ler(card_da(gravado))).to eq(nome_do_carro)
      expect(Autonomia::Automacao::NomesDeAnuncio.da_conta(account)).to eq([nome_do_carro, 'Seguro auto: cote agora'])
    end

    it 'não lê o cadastro de outra conta' do
      cadastro('120200000000000001', nome_do_carro, conta: create(:account))

      expect(ler(card_da(conversa_com(so_id('120200000000000001'))))).to be_nil
    end

    it 'vale o clique mais recente, cada um com o nome do seu anúncio' do
      cadastro('120200000000000001', 'Seguro de caminhão sem complicação')
      cadastro('120200000000000002', nome_do_carro)
      conversa = conversa_com(so_id('120200000000000001', quando: '2026-12-01T10:00:00Z'),
                              so_id('120200000000000002', quando: '2026-12-04T10:00:00Z'))

      expect(ler(card_da(conversa))).to eq(nome_do_carro)
    end

    it 'o clique que não é anúncio não ganha nome do cadastro' do
      cadastro('120200000000000001', nome_do_carro)
      organico = { 'source' => 'meta_organic', 'source_id' => '120200000000000001', 'touched_at' => '2026-12-05T10:00:00Z' }

      expect(ler(card_da(conversa_com(organico)))).to be_nil
    end

    it '"contém auto" casa com o clique do anúncio de automóvel e não com o de caminhão, pelo cadastro ou pelo título' do
      cadastro('120200000000000001', nome_do_carro)
      filtro = { 'campo' => { '$valor' => 'card.anuncio' }, 'op' => 'contem', 'valor' => 'auto' }
      condicao = ->(conversa) { Autonomia::Automacao::Condicao.new(filtro, Autonomia::Automacao::Valores.new(alvo: conversa, quem: admin)) }
      carro = conversa_com(so_id('120200000000000001'))
      carro_pelo_titulo = conversa_com(so_id('120200000000000005', 'headline' => 'Seguro auto: cote agora'))
      caminhao = conversa_com(so_id('120200000000000002', 'headline' => 'Seguro de caminhão sem complicação'))
      [carro, carro_pelo_titulo, caminhao].each { |conversa| card_da(conversa) }

      expect(condicao.call(carro)).to be_verdadeira
      expect(condicao.call(carro_pelo_titulo)).to be_verdadeira
      expect(condicao.call(caminhao)).not_to be_verdadeira
    end

    it 'a lista do editor traz o nome do cadastro, sem repetir, e deixa de fora o que não é anúncio' do
      cadastro('120200000000000001', nome_do_carro)
      cadastro('120200000000000009', 'Publicação que não é anúncio')
      conversa_com(so_id('120200000000000001'), so_id('120200000000000001', quando: '2026-12-06T10:00:00Z'))
      conversa_com(so_id('120200000000000001', 'ad_name' => 'Nome antigo'))
      conversa_com({ 'source' => 'meta_organic', 'source_id' => '120200000000000009', 'touched_at' => '2026-12-05T10:00:00Z' })

      expect(Autonomia::Automacao::NomesDeAnuncio.da_conta(account)).to eq([nome_do_carro])
    end
  end

  describe 'a automação "fora do horário, só para quem veio do anúncio de auto"' do
    let(:filtros) do
      [{ 'campo' => { '$valor' => 'conversa.no_horario' }, 'op' => 'igual', 'valor' => false },
       { 'campo' => { '$valor' => 'card.anuncio' }, 'op' => 'contem', 'valor' => 'auto' }]
    end
    let(:receita) { { 'gatilho' => { 'tipo' => 'mensagem.criada', 'filtros' => filtros }, 'passos' => [{ 'id' => 'p1', 'tipo' => 'parar' }] } }

    it 'salva sem problema: o card é legível no gatilho de mensagem' do
      problemas = Autonomia::Automacao::Receita.new(receita, conta: account, account_user: account.account_users.find_by(user: admin)).problemas

      expect(problemas).to be_empty
    end

    it 'recusa o filtro de anúncio sem anúncio escolhido: "é (nada)" casaria com quem não veio de anúncio' do
      vazio = filtros.map { |filtro| filtro['campo']['$valor'] == 'card.anuncio' ? filtro.merge('op' => 'igual', 'valor' => '') : filtro }
      sem_valor = receita.merge('gatilho' => receita['gatilho'].merge('filtros' => vazio))
      problemas = Autonomia::Automacao::Receita.new(sem_valor, conta: account, account_user: account.account_users.find_by(user: admin)).problemas

      expect(problemas).to eq([I18n.t('autonomia.automacao.receita.anuncio_sem_valor')])
    end

    it 'casa com o anúncio de automóvel e não com os outros' do
      condicao = ->(conversa) { Autonomia::Automacao::Condicao.new(filtros.last, Autonomia::Automacao::Valores.new(alvo: conversa, quem: admin)) }
      carro = conversa_com(toque(nome_do_carro))
      caminhao = conversa_com(toque('Seguro de caminhão sem complicação'))
      [carro, caminhao].each { |conversa| card_da(conversa) }

      expect(condicao.call(carro)).to be_verdadeira
      expect(condicao.call(caminhao)).not_to be_verdadeira
    end
  end

  describe 'o anúncio que quem ligou a automação não pode ver (#3477)' do
    let(:card) { card_da(conversa_com(toque(nome_do_carro))) }

    def condicao(operador, valor, quem:)
      Autonomia::Automacao::Condicao.new({ 'campo' => { '$valor' => 'card.anuncio' }, 'op' => operador, 'valor' => valor },
                                         Autonomia::Automacao::Valores.new(alvo: card, quem: quem))
    end

    it 'a condição é falsa em qualquer operador: "não posso ver" não é "veio sem anúncio"' do
      %w[igual diferente contem nao_contem vazio preenchido].each do |operador|
        expect(condicao(operador, 'moto', quem: nil)).not_to be_verdadeira, "esperava falso em #{operador}"
      end
    end

    it 'quem vê o anúncio lê como sempre' do
      expect(condicao('diferente', 'moto', quem: admin)).to be_verdadeira
      expect(condicao('nao_contem', 'moto', quem: admin)).to be_verdadeira
      expect(condicao('contem', 'auto', quem: admin)).to be_verdadeira
    end

    it 'diz o motivo, que o histórico traduz' do
      valores = Autonomia::Automacao::Valores.new(alvo: card, quem: nil)
      Autonomia::Automacao::Condicao.new({ 'campo' => { '$valor' => 'card.anuncio' }, 'op' => 'diferente', 'valor' => 'moto' }, valores).verdadeira?

      expect(valores.motivo_sem_acesso).to eq('sem_ver_anuncio_de_origem')
      expect(I18n.t('autonomia.automacao.motivos.sem_ver_anuncio_de_origem', default: nil)).to be_present
      expect(Autonomia::Automacao::Valores.new(alvo: card, quem: admin).motivo_sem_acesso).to be_nil
    end
  end

  describe Autonomia::Automacao::NomesDeAnuncio do
    it 'lista os nomes de anúncio da conta, sem repetir, e deixa de fora o que não é anúncio' do
      conversa_com(toque(nome_do_carro), toque('Fale com a gente'))
      conversa_com(toque(nome_do_carro), toque('Post do Instagram', fonte: 'meta_organic'))
      card_da(conversa_com, metadata: { 'meta_lead_form' => { 'ad_name' => 'Apartamento Jardim' } })
      create(:conversation, account: create(:account), additional_attributes: { 'campaign_touches' => [toque('De outra conta')] })

      expect(described_class.da_conta(account)).to eq(['Apartamento Jardim', 'Fale com a gente', nome_do_carro])
    end

    it 'entrega a lista a quem pode ver o anúncio; sem identidade, vazia' do
      conversa_com(toque(nome_do_carro))
      conta_do_admin = account.account_users.find_by(user: admin)

      expect(described_class.para(account, admin, conta_do_admin)).to eq([nome_do_carro])
      expect(described_class.para(account, nil, nil)).to eq([])
    end
  end

  describe Autonomia::Automacao::ValorSemCorrespondencia do
    def automacao_com(*filtros)
      receita = { 'gatilho' => { 'tipo' => 'mensagem.criada', 'filtros' => filtros }, 'passos' => [{ 'id' => 'p1', 'tipo' => 'parar' }] }
      create(:autonomia_automacao, account: account, ligada_por: admin).tap { |item| item.salvar_versao!(receita: receita, autor: admin) }
    end

    def filtro(campo, operador, valor) = { 'campo' => { '$valor' => campo }, 'op' => operador, 'valor' => valor }

    def avisos(*filtros) = described_class.avisos(automacao_com(*filtros), account.account_users.find_by(user: admin))

    before { conversa_com(toque(nome_do_carro), toque('Fale com a gente')) }

    it 'não avisa quando o pedaço está em algum anúncio da conta, nem quando o nome é um deles' do
      expect(avisos(filtro('card.anuncio', 'contem', 'AUTO'))).to be_empty
      expect(avisos(filtro('card.anuncio', 'igual', 'Fale com a gente'))).to be_empty
    end

    it 'avisa o anúncio que a conta não tem e diz quais existem' do
      expect(avisos(filtro('card.anuncio', 'contem', 'moto')))
        .to eq([{ 'tipo' => 'anuncio', 'valor' => 'moto', 'opcoes' => ['Fale com a gente', nome_do_carro], 'total' => 2 }])
    end

    it 'não avisa em "diferente" nem em "não contém": nesses o filtro casa sempre, e trocar o valor não conserta nada' do
      create(:label, account: account, title: 'vip')

      expect(avisos(filtro('conversa.etiquetas', 'nao_contem', 'spam'), filtro('contato.etiquetas', 'diferente', 'spam'),
                    filtro('card.anuncio', 'diferente', 'moto'), filtro('card.anuncio', 'nao_contem', 'moto'))).to be_empty
    end

    it 'avisa a etiqueta que a conta não tem, e não a que existe', :aggregate_failures do
      create(:label, account: account, title: 'vip')

      expect(avisos(filtro('conversa.etiquetas', 'contem', 'vip'))).to be_empty
      expect(avisos(filtro('contato.etiquetas', 'contem', 'vap')))
        .to eq([{ 'tipo' => 'etiqueta_do_contato', 'valor' => 'vap', 'opcoes' => ['vip'], 'total' => 1 }])
    end

    it 'entra no editor só quando há o que avisar' do
      com_aviso = Autonomia::Automacao::ParaTela.do_editor(automacao_com(filtro('card.anuncio', 'igual', 'moto')),
                                                           account.account_users.find_by(user: admin))
      sem_aviso = Autonomia::Automacao::ParaTela.do_editor(automacao_com(filtro('card.anuncio', 'igual', 'Fale com a gente')),
                                                           account.account_users.find_by(user: admin))

      expect(com_aviso[:sem_correspondencia].pluck('valor')).to eq(['moto'])
      expect(sem_aviso).not_to have_key(:sem_correspondencia)
    end

    # A validação recusa o anúncio vazio ao salvar; o que o serviço precisa aguentar é a versão que já estava guardada com ele
    # (salva antes da regra, ou vinda de fora). Por isso o valor vazio entra direto no banco (a versão é imutável), sem passar por ela.
    it 'fica calado no valor vazio e em campo que não é de nome' do
      automacao = automacao_com(filtro('card.anuncio', 'contem', 'auto'))
      receita = automacao.versao_ativa.receita.deep_dup
      receita['gatilho']['filtros'] = [filtro('card.anuncio', 'contem', ''), filtro('contato.nome', 'contem', 'zzz')]
      Autonomia::Automacao::Versao.where(id: automacao.versao_ativa_id).update_all(receita: receita) # rubocop:disable Rails/SkipsModelValidations
      automacao.reload

      expect(described_class.avisos(automacao, account.account_users.find_by(user: admin))).to be_empty
    end
  end
end
