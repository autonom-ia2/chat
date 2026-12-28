# == Schema Information
#
# Table name: autonomia_guide_executions
#
#  id                 :bigint           not null, primary key
#  desfeita_em        :datetime
#  expira_em          :datetime         not null
#  jobs               :jsonb            not null
#  passos             :jsonb            not null
#  pendencias         :jsonb            not null
#  relatorio_desfazer :jsonb            not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  desfeita_por_id    :bigint
#  task_id            :bigint
#  user_id            :bigint           not null
#
# Indexes
#
#  idx_autonomia_guide_executions_dono                  (account_id,user_id,created_at)
#  index_autonomia_guide_executions_on_account_id       (account_id)
#  index_autonomia_guide_executions_on_desfeita_por_id  (desfeita_por_id)
#  index_autonomia_guide_executions_on_expira_em        (expira_em)
#  index_autonomia_guide_executions_on_task_id          (task_id)
#  index_autonomia_guide_executions_on_user_id          (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (desfeita_por_id => users.id) ON DELETE => nullify
#  fk_rails_...  (task_id => autonomia_guide_tasks.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# Um turno em que o Guia mexeu na conta, com o que dá para desfazer (#855).
#
# O Guia age sem pedir confirmação — o que protege é poder voltar. Cada passo
# executado fica aqui, com as linhas do banco que ele criou, alterou ou apagou
# (`Mudanca`). Por 5 dias, quem pediu desfaz o turno inteiro com um clique.
#
# `pendencias` diz, com honestidade, o que NÃO volta: a plataforma escreveu
# numa tabela sem passar pelo Rails (update_all, delete_all, SQL direto), e
# essa escrita não tem o "antes" guardado.
class Autonomia::Guide::Execucao < ApplicationRecord
  self.table_name = 'autonomia_guide_executions'

  PRAZO = 5.days
  ENVIAR_MENSAGEM = 'POST conversations/:conversation_id/messages'.freeze

  belongs_to :account
  belongs_to :user
  belongs_to :desfeita_por, class_name: 'User', optional: true
  # #936 — cada lote de uma tarefa longa é uma execução.
  belongs_to :tarefa, class_name: 'Autonomia::Guide::Tarefa', foreign_key: :task_id, optional: true, inverse_of: :execucoes
  has_many :mudancas, -> { order(:ordem) }, class_name: 'Autonomia::Guide::Mudanca',
                                            foreign_key: :execution_id, inverse_of: :execucao,
                                            dependent: :delete_all

  scope :vigentes, -> { where('expira_em > ?', Time.current) }
  scope :de, ->(account, user) { where(account: account, user: user) }
  # #943 — deixou alguma parte sem desfazer.
  scope :com_pendencia, -> { where("pendencias <> '[]'::jsonb") }

  before_validation { self.expira_em ||= PRAZO.from_now }

  def self.abrir(account:, user:)
    create!(account: account, user: user)
  end

  def registrar_passo(acao:, frase:, feito:, registro: nil)
    self.passos = passos + [{ 'acao' => acao.to_s, 'frase' => frase.to_s, 'ok' => feito, 'registro' => registro }]
    save!
    passos.size - 1
  end

  # #4083 — o passo entra antes de a ação rodar, com `ok` vazio, e recebe o desfecho depois. Se o processo cair no
  # meio, a retomada sabe que aquele passo pode ou não ter acontecido. `marca`: a ação e os dados dela, resumidos.
  # `alvo`: o cliente em que ela toca (`AlvoDoPasso`), ou nil. `item`: o da tarefa longa.
  # `sem_volta`: o desfazer não alcança. `caminho`: os ids da rota, que dizem em qual registro a ação mexe.
  def comecar_passo(acao:, frase:, marca: nil, caminho: nil, alvo: nil, item: nil, sem_volta: false) # rubocop:disable Metrics/ParameterLists
    self.passos = passos + [{ 'acao' => acao.to_s, 'frase' => frase.to_s, 'ok' => nil, 'registro' => nil,
                              'marca' => marca, 'alvo' => alvo, 'item' => item, **(sem_volta ? { 'sem_volta' => true } : {}),
                              **(caminho.present? ? { 'caminho' => caminho } : {}) }]
    save!
    passos.size - 1
  end

  def terminar_passo(indice, feito:, registro: nil)
    self.passos = passos.each_with_index.map { |passo, i| i == indice ? passo.merge('ok' => feito, 'registro' => registro) : passo }
    save!
  end

  def anotar_no_passo(indice, dados)
    update!(passos: passos.each_with_index.map { |passo, i| i == indice ? passo.merge(dados) : passo })
  end

  # A campanha que o passo deixou marcada, como ela está na conta; nil nos outros.
  def campanha_do_passo(indice) = ::Autonomia::Guide::CartaoDaCampanha::DoPasso.da_execucao(self, indice)

  # O que foi feito e o desfazer não alcança.
  def sem_volta? = passos.any? { |passo| passo['ok'] && passo['sem_volta'] }

  def passos_terminados = passos.reject { |passo| passo['ok'].nil? }

  # #936 — os jobs que o passo deixou na fila, de toda classe: a pausa de segurança de uma
  # tarefa longa mostra quantos ("25 automações, 0 webhooks").
  def anotar_jobs(contagem)
    return if contagem.blank?

    update!(jobs: jobs.merge(contagem) { |_classe, antes, agora| antes + agora })
  end

  def anotar_pendencias(tabelas)
    novas = Array(tabelas) - pendencias
    update!(pendencias: pendencias + novas) if novas.any?
  end

  def desfeita?
    desfeita_em.present?
  end

  def vencida?
    expira_em <= Time.current
  end

  def desfazivel?
    !desfeita? && !vencida? && mudancas.exists?
  end

  # A lista "Feito pelo Guia": cada turno numa linha, e os lotes de uma tarefa longa (#936) juntos
  # numa linha só, com os totais da tarefa, no lugar do lote mais recente dela. A que não tem passo terminado não aparece.
  def self.resumos(lista)
    vistas = Set.new
    lista.filter_map do |execucao|
      next execucao.resumo_do_feito if execucao.task_id.nil?
      next unless vistas.add?(execucao.task_id)

      execucao.tarefa&.resumo_feito
    end
  end

  # #943 — a pendência como leitura da conta: o nome da ação e as tabelas, sem a frase do turno.
  def pendencia_para_tela
    { 'id' => id, 'acoes' => passos.pluck('acao').uniq, 'pendencias' => pendencias, 'desfeita_em' => desfeita_em&.iso8601,
      'criada_em' => created_at.iso8601 }
  end

  # -> nil quando nenhum passo terminou: não há o que mostrar.
  def resumo_do_feito = (resumo if passos_terminados.any?)

  # O que a tela mostra embaixo da resposta e na lista "Feito pelo Guia".
  def resumo
    { 'id' => id, 'passos' => passos_para_tela,
      'pendencias' => pendencias, 'desfazivel' => desfazivel?,
      'desfeita_em' => desfeita_em&.iso8601, 'expira_em' => expira_em.iso8601,
      'criada_em' => created_at.iso8601,
      'relatorio' => relatorio_desfazer.presence && ::Autonomia::Guide::PausadasPeloBloco.atualizar(relatorio_desfazer) }
  end

  private

  # Depois do desfazer, cada passo que não voltou diz isso nele mesmo, e não numa conta embaixo da lista (#4085).
  def passos_para_tela
    ficaram = passos_que_ficaram
    textos = textos_enviados
    passos.each_with_index.filter_map do |passo, indice|
      next if passo['ok'].nil? || resolvido_depois?(passo, indice)

      passo.slice('acao', 'frase', 'ok', 'registro', 'sem_volta')
           .merge(ficaram[indice].to_h, campanha_do_passo(indice)&.para_tela.to_h, textos[indice].to_h)
    end
  end

  # A tentativa que falhou e que o Guia refez com sucesso no mesmo pedido: não é falha para a pessoa. É a mesma com os
  # mesmos dados, ou com a mesma frase no mesmo registro. Só a frase não basta: a falha em outro registro sumiria. E o que
  # não tem volta (duas mensagens ao mesmo cliente) só casa pelos dados.
  def resolvido_depois?(passo, indice)
    return false if passo['ok']

    chaves = passo['sem_volta'] || passo['caminho'].blank? ? %w[acao marca] : %w[acao caminho frase]
    passos.drop(indice + 1).any? do |outro|
      outro['ok'] && [%w[acao marca], chaves].any? { |iguais| iguais.all? { |chave| passo[chave].present? && passo[chave] == outro[chave] } }
    end
  end

  # -> { passo => { 'texto' => o que saiu para o cliente } }. Lido da conversa, e não copiado no passo: a mensagem que foi
  # apagada, ou a conversa que a pessoa deixou de ver, não aparece aqui.
  def textos_enviados
    enviados = passos.each_with_index.select { |passo, _| passo['ok'] && passo['acao'] == ENVIAR_MENSAGEM }
    return {} if enviados.empty?

    legiveis = ::Conversations::PermissionFilterService.new(account.conversations, user, account, for_reading: true).perform
    mensagens = account.messages.where(id: enviados.map { |passo, _| passo['registro'] }, conversation_id: legiveis.reorder(nil).select(:id))
                       .reject(&:deleted).index_by(&:id)
    enviados.to_h { |passo, indice| [indice, { 'texto' => mensagens[passo['registro']]&.content }.compact_blank] }
  end

  # -> { passo => { 'ficou' => 'tudo' ou 'parte', 'porque' => a frase do servidor, quando há } }. O passo que deixou uma
  # automação pausada traz só 'pausou': a automação tem a linha dela, com o botão de ligar.
  def passos_que_ficaram
    pausadas, outros = conflitos_com_passo.partition { |conflito| conflito['motivo'] == ::Autonomia::Guide::PausadasPeloBloco::MOTIVO }
    pausou = pausadas.to_h { |conflito| [conflito['passo'], { 'pausou' => true }] }
    pausou.merge(o_que_ficou(outros.group_by { |conflito| conflito['passo'] }))
  end

  def o_que_ficou(por_passo)
    return {} if por_passo.empty?

    mudou = mudancas.reorder(nil).group(:passo).count
    por_passo.to_h do |passo, dele|
      [passo, { 'ficou' => dele.size < mudou[passo].to_i ? 'parte' : 'tudo', 'porque' => dele.pluck('texto').compact.first }.compact]
    end
  end

  # O desfazer antigo não guardou o passo.
  def conflitos_com_passo = Array(relatorio_desfazer.to_h['conflitos']).select { |conflito| conflito['passo'] }
end
