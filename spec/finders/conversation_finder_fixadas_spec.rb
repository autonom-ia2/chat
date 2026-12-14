require 'rails_helper'

# #3363 — a lista com as conversas que a pessoa fixou na frente. A lista comum (ConversationFinder) e o filtro avançado
# com a pasta salva (Conversations::FilterService) põem as fixadas pela mesma porta, o Conversations::SortService.
RSpec.describe ConversationFinder do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:pessoa) { create(:user, account: account, role: :agent) }
  let(:colega) { create(:user, account: account, role: :agent) }
  # Da mais nova (0) para a mais antiga (6).
  let!(:conversas) { Array.new(7) { |dias| conversa(dias) } }

  before do
    [pessoa, colega].each { |membro| create(:inbox_member, user: membro, inbox: inbox) }
    Current.account = account
  end

  def conversa(dias, **atributos)
    criada = create(:conversation, { account: account, inbox: inbox }.merge(atributos))
    criada.update_columns(last_activity_at: dias.days.ago, created_at: dias.days.ago) # rubocop:disable Rails/SkipsModelValidations
    criada
  end

  def lista(user = pessoa, **params)
    Current.user = user
    described_class.new(user, ActionController::Parameters.new({ assignee_type: 'all', fixadas_primeiro: '1' }.merge(params))).perform
  end

  def ids(user = pessoa, **params)
    lista(user, **params)[:conversations].map(&:id)
  end

  def filtro(user = pessoa, **params)
    payload = [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'], query_operator: nil,
                 custom_attribute_type: '' }.with_indifferent_access]
    Conversations::FilterService.new({ payload: payload, page: 1, fixadas_primeiro: '1' }.merge(params).with_indifferent_access, user, account)
                                .perform
  end

  def fixar(*quais, user: pessoa)
    quais.each { |qual| ConversaFixada.fixar!(user, qual) }
  end

  def posicoes(*quais)
    conversas.values_at(*quais).map(&:id)
  end

  describe 'quem não pediu ou não fixou recebe a consulta de sempre' do
    let(:ordem_de_sempre) { 'ORDER BY "conversations"."last_activity_at" DESC, "conversations"."id" DESC LIMIT 25 OFFSET 0' }

    it 'sem nada fixado, o SQL da lista e do filtro é o mesmo, com ou sem o parâmetro' do
      fixar(conversas.last, user: colega)

      expect(lista[:conversations].to_sql).to eq(lista(fixadas_primeiro: nil)[:conversations].to_sql)
      expect(lista[:conversations].to_sql).to end_with(ordem_de_sempre)
      expect(filtro[:conversations].to_sql).to eq(filtro(fixadas_primeiro: nil)[:conversations].to_sql)
      expect(filtro[:conversations].to_sql).to end_with(ordem_de_sempre)
    end

    it 'com fixadas e sem o parâmetro (aplicativo, API e MCP), o SQL é o de quem nunca fixou' do
      antes = [lista(fixadas_primeiro: nil), filtro(fixadas_primeiro: nil)].map { |resposta| resposta[:conversations].to_sql }
      fixar(conversas.last)

      expect([lista(fixadas_primeiro: nil), filtro(fixadas_primeiro: nil)].map { |resposta| resposta[:conversations].to_sql }).to eq(antes)
      expect(ids(fixadas_primeiro: nil)).to eq(conversas.map(&:id))
    end

    it 'sem o parâmetro, nem lê a tabela das fixadas' do
      lidas = []
      ouvir = ->(*, dados) { lidas << dados[:sql] if dados[:sql].include?('conversas_fixadas') }

      ActiveSupport::Notifications.subscribed(ouvir, 'sql.active_record') { ids(fixadas_primeiro: nil) }

      expect(lidas).to be_empty
    end
  end

  it 'põe a antiga na primeira página e segue com as outras na ordem de sempre' do
    fixar(conversas[6])

    with_modified_env(CONVERSATION_RESULTS_PER_PAGE: '3') do
      expect(ids).to eq(posicoes(6, 0, 1))
      expect(ids(page: 2)).to eq(posicoes(2, 3, 4))
      expect(ids(page: 3)).to eq([conversas[5].id])
    end
  end

  it 'não repete nem pula ao andar pelas páginas, em toda ordenação, e mantém as fixadas na frente' do
    conversas[1].update_columns(priority: :urgent, waiting_since: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    conversas[4].update_columns(priority: :low, waiting_since: 3.days.ago) # rubocop:disable Rails/SkipsModelValidations
    fixar(conversas[4], conversas[2])

    with_modified_env(CONVERSATION_RESULTS_PER_PAGE: '3') do
      Conversations::SortService::SORT_OPTIONS.each_key do |ordenacao|
        sem_fixar = (1..3).flat_map { |pagina| ids(sort_by: ordenacao, page: pagina, fixadas_primeiro: nil) }
        com_fixadas = (1..3).flat_map { |pagina| ids(sort_by: ordenacao, page: pagina) }
        na_frente, resto = sem_fixar.partition { |id| posicoes(2, 4).include?(id) }

        expect(com_fixadas).to eq(na_frente + resto), "ordenação #{ordenacao}"
      end
    end
  end

  it 'não muda os contadores' do
    antes = [lista[:count], filtro[:count]]
    fixar(conversas[5], conversas[6])

    expect([lista[:count], filtro[:count]]).to eq(antes)
  end

  it 'não traz para a aba, o status ou a caixa a conversa que não é dali' do
    resolvida = conversa(9, status: :resolved)
    outra_caixa = create(:inbox, account: account, enable_auto_assignment: false)
    create(:inbox_member, user: pessoa, inbox: outra_caixa)
    fixar(conversas[6], resolvida)

    expect(ids).not_to include(resolvida.id)
    expect(ids(status: 'resolved')).to eq([resolvida.id])
    expect(ids(assignee_type: 'me')).to be_empty
    expect(ids(inbox_id: outra_caixa.id)).to be_empty
    expect(filtro[:conversations].map(&:id).first).to eq(conversas[6].id)
    expect(filtro[:conversations].map(&:id)).not_to include(resolvida.id)
  end

  it 'é de cada pessoa e de cada conta' do
    outra_conta = create(:account)
    create(:account_user, account: outra_conta, user: pessoa, role: :administrator)
    de_fora = create(:conversation, account: outra_conta)
    fixar(conversas[6], user: colega)
    fixar(de_fora)

    expect(ids).to eq(conversas.map(&:id))
    expect(ids(colega).first).to eq(conversas[6].id)
    expect(ConversaFixada.no_topo('1', pessoa, account)).to be_empty
  end

  it 'não dá acesso: sem a caixa, a fixada some da lista e do filtro' do
    fixar(conversas[6])
    InboxMember.find_by(user: pessoa, inbox: inbox).destroy!

    expect(ids(pessoa.reload)).to be_empty
    expect(filtro[:conversations]).to be_empty
  end
end
