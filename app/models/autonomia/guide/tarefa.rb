# Uma tarefa longa do Guia (#936): um pedido que toca centenas de registros.
#
# O turno do Guia tem 10 idas ao modelo e 180 s de ferramenta; "arruma os 512
# contatos" não cabe. Então o modelo escreve uma RECEITA (`Tarefas::Receita`) e
# uma máquina a aplica item a item (`Tarefas::Lote`, `TarefaJob`), em lotes de
# 25. Cada lote é uma `Execucao` do diário, com o desfazer de 5 dias.
#
# Quem autoriza é a pessoa: tocando no cartão, ou pedindo ao Guia, que começa e
# segue por ela (#4085). Depois do primeiro lote a tarefa para sozinha
# (`aguardando_ok_canario`) e mostra o que mudou, para a pessoa conferir.
#
# `receita_digest` é gravado no OK: se a receita mudar depois, o próximo lote
# não roda.
class Autonomia::Guide::Tarefa < ApplicationRecord
  self.table_name = 'autonomia_guide_tasks'

  PRAZO = 5.days
  MAX_ITENS = 5_000

  AMOSTRA_PRONTA = 'amostra_pronta'.freeze
  NA_FILA = 'na_fila'.freeze
  RODANDO = 'rodando'.freeze
  CANARIO = 'aguardando_ok_canario'.freeze
  PAUSADA = 'pausada'.freeze
  CONCLUIDA = 'concluida'.freeze
  CANCELADA = 'cancelada'.freeze
  FALHOU = 'falhou'.freeze
  DESFAZENDO = 'desfazendo'.freeze
  DESFEITA = 'desfeita'.freeze
  STATUS = [AMOSTRA_PRONTA, NA_FILA, RODANDO, CANARIO, PAUSADA, CONCLUIDA, CANCELADA, FALHOU, DESFAZENDO, DESFEITA].freeze
  ANDANDO = [NA_FILA, RODANDO].freeze

  # O comando da pessoa (ou do Guia, nos que têm volta) e de onde ele pode sair.
  TRANSICOES = {
    'comecar' => [[AMOSTRA_PRONTA], NA_FILA],
    'seguir' => [[CANARIO], NA_FILA],
    'pausar' => [ANDANDO, PAUSADA],
    'retomar' => [[PAUSADA], NA_FILA],
    'cancelar' => [[AMOSTRA_PRONTA, NA_FILA, RODANDO, PAUSADA, CANARIO], CANCELADA],
    'desfazer' => [[CANARIO, PAUSADA, CONCLUIDA, CANCELADA, FALHOU], DESFAZENDO]
  }.freeze

  # Os motivos de pausa que, aceitos uma vez, valem para o resto da tarefa.
  ACEITAVEIS = %w[mensagens pendencia].freeze

  belongs_to :account
  belongs_to :user
  belongs_to :turno, class_name: 'Autonomia::Guide::Turno', optional: true
  has_many :itens, class_name: 'Autonomia::Guide::TarefaItem', foreign_key: :task_id, inverse_of: :tarefa,
                   dependent: :delete_all
  has_many :execucoes, class_name: 'Autonomia::Guide::Execucao', foreign_key: :task_id, inverse_of: :tarefa,
                       dependent: :nullify

  validates :status, inclusion: { in: STATUS }
  validates :descricao, presence: true

  scope :de, ->(account, user) { where(account: account, user: user) }

  before_validation { self.expira_em ||= PRAZO.from_now }

  # A receita como o banco a devolve: o jsonb reordena as chaves, então o
  # digest é tirado da forma canônica (chaves em ordem), nunca do texto enviado.
  def self.digest_de(receita)
    Digest::SHA256.hexdigest(JSON.generate(canonica(receita)))
  end

  def self.canonica(valor)
    case valor
    when Hash then valor.to_h { |chave, item| [chave.to_s, canonica(item)] }.sort.to_h
    when Array then valor.map { |item| canonica(item) }
    else valor
    end
  end

  # Muda de estado só se ainda estiver num dos estados de onde o comando sai. Em
  # SQL, de uma vez: o lote e o clique da pessoa podem chegar juntos.
  def mudar!(comando, **extra)
    origens, destino = TRANSICOES.fetch(comando.to_s)
    mudou = self.class.where(id: id, status: origens)
                .update_all(extra.merge(status: destino, updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
    reload
    mudou == 1
  end

  def receita_intacta?
    receita_digest.present? && receita_digest == self.class.digest_de(receita)
  end

  def andando?
    ANDANDO.include?(status)
  end

  # O que muda junto quando a pessoa lê o motivo da pausa e manda seguir (#4085): o que ela aceitou não para a tarefa de
  # novo, e o limite de custo passa a ser o que ela viu na tela. As mensagens só ficam conferidas quando foram o motivo: a
  # que saiu durante uma pausa por outra razão ela ainda não viu.
  def ao_retomar
    extra = { motivo_pausa: nil, batimento_em: Time.current }
    extra[:mensagens_conferidas_ate] = Time.current if motivo_pausa == 'mensagens'
    extra[:relatorio] = relatorio.merge('aceitos' => aceitos | [motivo_pausa]) if ACEITAVEIS.include?(motivo_pausa)
    extra[:teto_custo] = novo_limite if motivo_pausa == 'custo'
    extra
  end

  def aceito?(motivo) = aceitos.include?(motivo)

  # Até quanto a tarefa inteira pode custar, pelo que ela gastou de verdade até aqui, com a mesma folga do primeiro limite.
  def novo_limite
    processados = [feitos + falhas + pulados, 1].max
    ([custo / processados * total, teto_custo].max * ::Autonomia::Guide::Tarefas::Amostra::FOLGA_DO_TETO).ceil(2)
  end

  def contar!
    contagem = itens.group(:status).count
    update!(feitos: contagem.fetch(::Autonomia::Guide::TarefaItem::FEITO, 0),
            falhas: contagem.values_at(*::Autonomia::Guide::TarefaItem::COM_PROBLEMA).compact.sum,
            pulados: contagem.fetch(::Autonomia::Guide::TarefaItem::PULADO, 0))
  end

  def desfazivel?
    TRANSICOES['desfazer'].first.include?(status) && execucoes_vigentes.any?
  end

  # Até quando dá para desfazer tudo: o prazo do lote mais antigo.
  def desfazer_ate
    execucoes_vigentes.minimum(:expira_em)
  end

  # `acao` ("PATCH contacts/:id"), como nos passos do turno: a tela relê só o que ela muda (#4085).
  def para_tela
    { 'id' => id, 'status' => status, 'descricao' => descricao, 'total' => total, 'feitos' => feitos,
      'acao' => ::Autonomia::Guide::Tarefas::Receita.new(receita).acao,
      'falhas' => falhas, 'pulados' => pulados, 'lotes' => lotes, 'amostra' => amostra, 'canario' => canario,
      'motivo_pausa' => motivo_pausa, 'motivo' => motivo_legivel, 'nao_feitos' => nao_feitos,
      'desfazer' => relatorio['desfazer'], 'desfazivel' => desfazivel?, 'desfazer_ate' => desfazer_ate&.iso8601,
      'criada_em' => created_at.iso8601 }.merge(estimativas)
  end

  # O que vai para a lista "Feito pelo Guia" (#855): a tarefa numa linha só, com os totais.
  def resumo_feito
    { 'id' => "tarefa-#{id}", 'tarefa_id' => id, 'tarefa' => para_tela, 'criada_em' => created_at.iso8601 }
  end

  private

  def aceitos = Array(relatorio['aceitos'])

  def estimativas
    { 'custo_estimado' => custo_estimado.to_f, 'custo' => custo.to_f, 'teto_custo' => teto_custo.to_f,
      'jev_estimado' => jev_estimado, 'jev_restante' => relatorio['jev_restante'], 'tempo_estimado' => tempo_estimado }
  end

  # Os lotes que o desfazer ainda alcança. O que não tem volta não anota mudança nenhuma.
  def execucoes_vigentes
    execucoes.vigentes.where(desfeita_em: nil, id: ::Autonomia::Guide::Mudanca.select(:execution_id))
  end

  def motivo_legivel
    return if motivo_pausa.blank?

    I18n.t("autonomia.guide.tarefa.motivo.#{motivo_pausa}", default: motivo_pausa, gasto: dinheiro(custo), limite: dinheiro(novo_limite))
  end

  def dinheiro(valor)
    ActiveSupport::NumberHelper.number_to_currency([valor.to_f, 0.01].max, unit: 'US$', format: "%u\u00A0%n")
  end

  # Os que não foram feitos, agrupados pelo motivo: o relatório final mostra
  # "12 pulados: já estava certo", e não 12 linhas iguais. Na frente, o que a pessoa precisa conferir.
  def nao_feitos
    agrupados = itens.where(status: [::Autonomia::Guide::TarefaItem::FALHOU, ::Autonomia::Guide::TarefaItem::PULADO]).group(:status, :erro).count
                     .map { |(status, erro), quantos| { 'status' => status, 'motivo' => erro, 'total' => quantos } }
                     .sort_by { |linha| -linha['total'] }
    [::Autonomia::Guide::Tarefas::AConferir.new(self).linha, *agrupados].compact
  end
end
