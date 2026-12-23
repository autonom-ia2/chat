# IA cuida dos comentários (#2212, B1/B2): o "Ler e mandar" do dono. Os comentários que chegaram antes de ligar o
# cuidado (`started_at`), com até 7 dias (o privado não alcança os mais velhos), vão para a fila do motor como
# comentários novos: cada um no seu CuidarJob, que lê o texto na Meta e decide se é o caso. O motor não repete o que já
# fez (a reserva `ai_seen`). Os argumentos e os jobs levam só ids. Com a flag meta_ads_comentarios_ia, também
# as respostas de cliente dentro dos comentários (#2454, Fonte.que_esperam), com o id do de cima (`parent_id`).
#
# A Meta fora do ar tenta de novo poucas vezes (TENTATIVAS). Esgotado, ou com uma recusa que não passa com o tempo (sem
# permissão), o job solta a marca `read_old_at` (Painel#ler_antigos!): o botão volta e o dono pode tentar de novo. O
# mesmo quando o perfil, a conexão ou o anúncio não existem mais (`not_found`), ou quando a leitura do anúncio falha
# antes de chegar aos comentários (AdManagement::Error).
#
# Anúncio nas duas redes com uma só lida (#2522): os comentários da rede que leu vão para a fila, e a falha da outra
# segue a mesma regra (tenta de novo ou solta a marca). Pôr na fila de novo não repete nada: o motor tem a reserva.
# Lê as mesmas páginas que a tela contou (#4059, LeituraEmPaginas): a página que falhou no meio também tenta de novo.
class Crm::MetaAds::ComentariosIa::LerAntigosJob < ApplicationJob
  # A Meta não respondeu à leitura dos comentários.
  class MetaIndisponivel < StandardError; end

  TENTATIVAS = 3
  PASSAGEIRO = 'meta_unavailable'.freeze
  SUMIU = 'not_found'.freeze

  queue_as :low
  retry_on MetaIndisponivel, attempts: TENTATIVAS, wait: 1.minute do |job, _erro|
    soltar!(*job.arguments, PASSAGEIRO)
  end

  def self.soltar!(account_id, alvo, status)
    care = Crm::MetaAds::ComentariosIa::Painel.cuidado_do(account_id, alvo)
    return if care.nil?

    # Sem validar: um cuidado que não passaria na validação de hoje não pode deixar o "Ler e mandar" travado.
    care.update_columns(read_old_at: nil, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    Rails.logger.warn("[comentarios_ia] ler_antigos solto account=#{account_id} care=#{care.id} status=#{status}")
  end

  def perform(account_id, alvo)
    account = Account.find_by(id: account_id)
    care = account && Crm::MetaAds::ComentariosIa::Painel.cuidado_do(account.id, alvo)
    return if care.nil?

    lido = ler(account, alvo)
    if lido[:status] == 'ready'
      enfileirar_antigos(account, alvo.to_h.stringify_keys, care, Crm::MetaAds::ComentariosIa::Fonte.que_esperam(account, lido))
    end
    falha = falha_de(lido)
    return if falha.nil?
    raise MetaIndisponivel if falha == PASSAGEIRO

    self.class.soltar!(account_id, alvo, falha)
  end

  private

  # O que faltou na leitura: a rede que não leu (#2522) ou, sem o status por rede, o da leitura. nil: tudo lido. Com
  # mais de uma rede faltando, a Meta fora do ar vem antes: a recusa de uma não corta a nova tentativa da outra.
  def falha_de(lido)
    falhas = lido[:status_das_redes].to_h.values.reject { |status| status == 'ready' }
    falhas = [lido[:status]] if falhas.empty? && lido[:status] != 'ready'
    falhas << PASSAGEIRO if lido[:incompleta] == Crm::MetaAds::ComentariosIa::LeituraEmPaginas::FALHOU
    falhas.include?(PASSAGEIRO) ? PASSAGEIRO : falhas.first
  end

  def ler(account, alvo)
    fonte = Crm::MetaAds::ComentariosIa::Fonte.do_alvo(account, alvo)
    fonte ? fonte.ler(Crm::MetaAds::ComentariosIa::LeituraEmPaginas.no_job) : { status: SUMIU }
  rescue Crm::MetaAds::AdManagement::Error => e
    { status: e.code }
  end

  def enfileirar_antigos(account, alvo, care, linhas)
    linhas.each { |linha| enfileirar(account, alvo, linha) if recente?(linha) && linha[:momento] < care.started_at }
  end

  def enfileirar(account, alvo, linha)
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(
      network: linha[:network], account_id: account.id, inbox_id: linha[:inbox_id], post_id: linha[:post_id],
      ad_id: alvo['kind'] == 'ad' ? alvo['ad_id'] : nil, comment_id: linha[:id].to_s, parent_id: linha[:parent_id],
      created_time: linha[:momento]
    )
    Crm::MetaAds::ComentariosIa::CuidarJob.perform_later(comentario.para_o_job.stringify_keys)
  end

  def recente?(linha)
    linha[:momento].present? && linha[:momento] >= Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago
  end
end
