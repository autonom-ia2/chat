require 'rails_helper'
require 'timeout'

# #4010: ela para de vender no instante em que o servidor grava o começo, com duas conexões reais. É um anúncio que nunca teve cuidado, e a
# Meta não responde a quem para: sem a fonte e sem o cuidado, não se sabe a caixa, e quem segura é a trava do alvo (Venda.travar!).
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Comecar, :relationships_committed_fixtures do
  self.use_transactional_tests = false

  include_context 'with a venda na conversa'

  let(:cuidados) { Crm::MetaAdsCommentCare.where(account_id: account.id, target_kind: 'ad', target_id: '7') }
  let(:seguir) { Queue.new }
  let(:threads) { [] }

  before do
    na_porta(agente('Clara'))
    dona
    lido = Crm::MetaAds::ComentariosIa::Venda::LerOTexto::Lido.new(excerpts: [], broken_link: false)
    allow(Crm::MetaAds::ComentariosIa::Venda::LerOTexto).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Venda::LerOTexto, call: lido))
  end

  after do
    seguir << true
    threads.each { |thread| thread.join(2) || thread.kill.join }
  ensure
    cuidados.delete_all
    AccessToken.where(owner_type: 'AgentBot', owner_id: AgentBot.where(account_id: account.id).select(:id)).delete_all
    Autonomia::Agents::Agent.where(account_id: account.id).find_each(&:destroy!)
    AgentBot.where(account_id: account.id).find_each(&:destroy!)
    account.inboxes.find_each(&:destroy!)
    Integrations::Hook.where(account_id: account.id).delete_all
    account.account_users.destroy_all
    account.destroy!
    NotificationSetting.where(user_id: user.id).delete_all
    AccessToken.where(owner: user).delete_all
    user.destroy!
    Audited::Audit.where(associated: account).or(Audited::Audit.where(auditable: account)).delete_all
  end

  def painel(fonte:, **alvo)
    Crm::MetaAds::ComentariosIa::Painel.new(account: account, fonte: fonte, conversation_access: ->(_) { true }, viewer: user,
                                            alvo: { 'kind' => 'ad', 'ad_id' => '7', 'networks' => [], 'post_ids' => [] }.merge(alvo.stringify_keys))
  end

  # Em conexão própria. pid: a fila onde ela diz quem é no banco.
  def em_thread(pid: Queue.new)
    threads << Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |conexao|
        conexao.execute("SET lock_timeout = '10s'")
        pid << conexao.select_value('SELECT pg_backend_pid()')
        yield
      ensure
        conexao.execute('RESET lock_timeout')
      end
    end
    threads.last
  end

  # Grava o cuidado e a venda, e fica parado antes de confirmar.
  def comecar_e_parar_no_meio
    no_meio = Queue.new
    fonte = instance_double(Crm::MetaAds::ComentariosIa::Fonte, redes: { 'instagram' => { inbox_id: inbox.id, post_id: '99' } })
    com_a_meta = painel(fonte: fonte, networks: ['instagram'], post_ids: ['99'])
    thread = em_thread do
      described_class.new(painel: com_a_meta, account_user: dona).call(sells_text: 'Curso por R$ 97', ainda: ->(_) { true }) do
        com_a_meta.salvar!(message: 'Oi! Quer saber do curso?', para_quem: 'Quem quer o curso', phrases: ['Te chamei no privado'], status: 'on',
                           user: user)
        no_meio << true
        seguir.pop
      end
    end
    Timeout.timeout(10) { no_meio.pop }
    thread
  end

  def esperar_travada(pid, thread)
    Timeout.timeout(5) do
      sleep 0.02 until !thread.alive? || ActiveRecord::Base.connection.select_value(
        "SELECT wait_event_type = 'Lock' FROM pg_stat_activity WHERE pid = #{pid.to_i}"
      )
    end
  end

  it 'quem para espera, acha o cuidado que acabou de nascer e tira a venda dele', :aggregate_failures do
    comecando = comecar_e_parar_no_meio
    pid = Queue.new
    parando = em_thread(pid: pid) { described_class.parar!(painel(fonte: nil), desistindo: true) }
    esperar_travada(Timeout.timeout(5) { pid.pop }, parando)
    seguir << true
    [comecando, parando].each(&:value)

    expect(cuidados.sole).to have_attributes(sells_text: 'Curso por R$ 97', selling_since: nil)
  end
end
