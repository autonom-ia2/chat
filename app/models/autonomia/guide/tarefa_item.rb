# Um registro que uma tarefa longa do Guia vai mudar (#936). Só a referência
# (`record_type` é o recurso da leitura, `record_id` o id que ela devolveu): o
# dado em si é lido de novo na hora do lote, com a permissão do dono.
#
# A lista é congelada quando a tarefa é planejada e não muda mais. Item `feito`
# nunca repete: o lote só pega os `pendente`.
#
# `fazendo` (#4083): o que manda ou cria algo (POST) sai de `pendente` antes de rodar. Se o processo cair no meio, não se
# sabe se terminou, e o lote seguinte não o refaz: o cliente poderia receber duas vezes. `erro` guarda o nome do registro. Ele acaba
# `conferir`: não é falha nem feito, e a pessoa lê qual olhar (`Tarefas::AConferir`).
class Autonomia::Guide::TarefaItem < ApplicationRecord
  self.table_name = 'autonomia_guide_task_items'

  PENDENTE = 'pendente'.freeze
  FAZENDO = 'fazendo'.freeze
  FEITO = 'feito'.freeze
  FALHOU = 'falhou'.freeze
  PULADO = 'pulado'.freeze
  CONFERIR = 'conferir'.freeze
  STATUS = [PENDENTE, FAZENDO, FEITO, FALHOU, PULADO, CONFERIR].freeze
  # Os que não contam como feitos por um problema, e não por escolha.
  COM_PROBLEMA = [FALHOU, CONFERIR].freeze
  MAX_ERRO = 255

  belongs_to :tarefa, class_name: 'Autonomia::Guide::Tarefa', foreign_key: :task_id, inverse_of: :itens

  validates :status, inclusion: { in: STATUS }

  scope :pendentes, -> { where(status: PENDENTE).order(:posicao) }

  # O lote que cuidava destes caiu: a pessoa lê, no relatório da tarefa, quais conferir.
  def self.fechar_os_interrompidos = where(status: FAZENDO).find_each(&:sem_confirmar!)

  def concluir!(status, erro = nil)
    update!(status: status, erro: erro.to_s.first(MAX_ERRO).presence)
  end

  # Numa ida só ao banco: um lote que ficou parado e voltou não pega o item que outro já pegou. -> se é deste lote.
  def comecar!(rotulo)
    pegou = self.class.where(id: id, status: PENDENTE)
                .update_all(status: FAZENDO, erro: rotulo.to_s.first(MAX_ERRO).presence, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    reload
    pegou == 1
  end

  # Começou, e não se sabe se terminou. Enquanto ele está `fazendo`, `erro` é o nome do registro.
  def sem_confirmar!
    concluir!(CONFERIR, erro.presence || "##{record_id}")
  end

  def fazendo? = status == FAZENDO

  # Ainda sem desfecho anotado.
  def aberto? = [PENDENTE, FAZENDO].include?(status)
end
