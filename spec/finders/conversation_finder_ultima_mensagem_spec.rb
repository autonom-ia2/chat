require 'rails_helper'

# Filtro "Última mensagem" da lista de conversas (#3901): `ultima_mensagem_de` e `ultima_mensagem_ate` trazem só as
# conversas cuja última mensagem do cliente ou do atendente cai entre os dois dias, no fuso que o painel manda. Nota
# interna e atividade não contam. As contagens das abas seguem o mesmo período.
RSpec.describe ConversationFinder do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }

  # 14/12 02:00 UTC = 13/12 23:00 em São Paulo.
  let!(:hoje_em_sp) { conversa(Time.utc(2026, 12, 14, 15, 0), assignee: admin) }
  let!(:ontem_em_sp) { conversa(Time.utc(2026, 12, 14, 2, 0)) }
  let!(:semana_passada) { conversa(Time.utc(2026, 12, 8, 15, 0)) }
  let!(:parada_com_nota_hoje) { conversa(Time.utc(2026, 7, 1, 15, 0)) }

  before do
    Current.account = account
    mensagem(parada_com_nota_hoje, Time.utc(2026, 12, 14, 16, 0), message_type: :outgoing, private: true)
    mensagem(parada_com_nota_hoje, Time.utc(2026, 12, 14, 16, 5), message_type: :activity)
    travel_to(Time.utc(2026, 12, 14, 18, 0))
  end

  def conversa(ultima, assignee: nil)
    create(:conversation, account: account, inbox: inbox, assignee: assignee).tap { |c| mensagem(c, ultima) }
  end

  def mensagem(conversation, quando, message_type: :incoming, private: false)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: message_type,
                     private: private, created_at: quando)
  end

  def perform(**params)
    described_class.new(admin, ActionController::Parameters.new({ assignee_type: 'all' }.merge(params))).perform
  end

  it 'traz só as conversas com a última mensagem no período, no fuso pedido, e as abas contam o mesmo' do
    result = perform(ultima_mensagem_de: '2026-12-14', ultima_mensagem_ate: '2026-12-14', fuso: 'America/Sao_Paulo')

    expect(result[:conversations]).to contain_exactly(hoje_em_sp)
    expect(result[:count]).to eq(mine_count: 1, assigned_count: 1, unassigned_count: 0, all_count: 1)
  end

  it 'pega os dias inteiros entre o primeiro e o último' do
    result = perform(ultima_mensagem_de: '2026-12-08', ultima_mensagem_ate: '2026-12-14', fuso: 'America/Sao_Paulo')

    expect(result[:conversations]).to contain_exactly(hoje_em_sp, ontem_em_sp, semana_passada)
  end

  it 'aceita os dias invertidos' do
    result = perform(ultima_mensagem_de: '2026-12-14', ultima_mensagem_ate: '2026-12-13', fuso: 'America/Sao_Paulo')

    expect(result[:conversations]).to contain_exactly(hoje_em_sp, ontem_em_sp)
  end

  it 'num período que já passou, deixa de fora a conversa que teve mensagem depois dele' do
    mensagem(semana_passada, Time.utc(2026, 12, 6, 15, 0))

    result = perform(ultima_mensagem_de: '2026-12-01', ultima_mensagem_ate: '2026-12-07', fuso: 'America/Sao_Paulo')

    expect(result[:conversations]).to be_empty
  end

  it 'nota interna e atividade não contam como última mensagem' do
    result = perform(ultima_mensagem_de: '2026-07-01', ultima_mensagem_ate: '2026-07-01', fuso: 'America/Sao_Paulo')

    expect(result[:conversations]).to contain_exactly(parada_com_nota_hoje)
  end

  it 'sem os dois dias, ou com um dia inválido, nada muda' do
    expect(perform[:conversations].size).to eq(4)
    expect(perform(ultima_mensagem_de: '2026-12-14')[:conversations].size).to eq(4)
    expect(perform(ultima_mensagem_de: '14/12/2026', ultima_mensagem_ate: '2026-12-14')[:conversations].size).to eq(4)
  end
end
