# == Schema Information
#
# Table name: waha_conexoes
#
#  id                    :bigint           not null, primary key
#  avisada_em            :datetime
#  caiu_em               :datetime
#  conectada_em          :datetime
#  conector_desligado_em :datetime
#  confirmada_em         :datetime
#  lembrada_em           :datetime
#  motivo                :string
#  motivo_ate            :datetime
#  motivo_causa          :string
#  outro_numero_em       :datetime
#  voltou_em             :datetime
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :bigint           not null
#  inbox_id              :bigint           not null
#  reconectada_por_id    :bigint
#
# Indexes
#
#  index_waha_conexoes_on_account_id            (account_id)
#  index_waha_conexoes_on_inbox_id_aberta       (inbox_id) UNIQUE WHERE (voltou_em IS NULL)
#  index_waha_conexoes_on_inbox_id_and_caiu_em  (inbox_id,caiu_em)
#  index_waha_conexoes_on_reconectada_por_id    (reconectada_por_id) WHERE (reconectada_por_id IS NOT NULL)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (reconectada_por_id => users.id) ON DELETE => nullify
#

# Um período de conexão do WhatsApp de uma caixa WAHA (#3326): desde quando estava conectada, quando caiu, quando voltou e
# quem reconectou. Uma linha aberta por caixa (`voltou_em` nulo, índice único no banco). A volta fecha a linha e abre outra.
#
# Quem escreve é a rotina de 10 minutos (Waha::Conexoes::Conferencia) e as telas de conexão. Queda só existe depois de duas
# conferências seguidas fora (`confirmada_em`). Com `conectada_em` vazia, a caixa nunca foi vista conectada: não há data de
# queda a mostrar nem aviso a mandar. Para trazer as conversas, o começo dessa queda é a última mensagem de cliente que chegou
# ao vivo (Waha::Trazidas::Periodo).
class Waha::Conexao < ApplicationRecord
  self.table_name = 'waha_conexoes'

  # Entre a primeira e a segunda conferência fora. Um minuto menos que o passo da rotina, para o atraso da fila não somar 10.
  ENTRE_CONFERENCIAS = 9.minutes
  # Fora por mais tempo que isto foram pelo menos duas conferências, mesmo sem confirmação (a queda geral segura a dela).
  DUAS_CONFERENCIAS = 15.minutes
  LEMBRETE = 24.hours
  # A tela de conexão aberta consulta a cada 3 segundos: não grava a mesma coisa a cada consulta.
  REGISTRO = 5.minutes
  # Vista conectada há menos que isto: cobre uma conferência perdida da rotina de 10 minutos.
  VISTA_HA_POUCO = 25.minutes

  belongs_to :account
  belongs_to :inbox
  belongs_to :reconectada_por, class_name: 'User', optional: true
  # O aviso no sino tem esta linha como ator: sem ela, o aviso não tem o que abrir, e a lista do sino da pessoa dá erro.
  has_many :notifications, as: :primary_actor, dependent: :delete_all

  scope :abertas, -> { where(voltou_em: nil) }

  def self.aberta_da(inbox)
    abertas.find_by(inbox_id: inbox.id) ||
      transaction(requires_new: true) { create!(account_id: inbox.account_id, inbox_id: inbox.id) }
  rescue ActiveRecord::RecordNotUnique
    abertas.find_by!(inbox_id: inbox.id)
  end

  # O conector desta caixa está desligado até o número do celular ser conferido: nada entra nem sai por ela.
  def self.conector_desligado?(inbox_id)
    abertas.where(inbox_id: inbox_id).where.not(conector_desligado_em: nil).exists?
  end

  # O número da caixa está no ar, pelo que já está guardado (#4010): para o meio de uma resposta, onde não dá para esperar o motor. Olha a
  # hora, e não só `caiu_em`: quando o motor não responde, a conferência limpa essa coluna, e tudo pareceria conectado. O número que para
  # sem dizer o motivo ainda parece no ar por uns 10 minutos; quem envia pergunta ao motor.
  def self.no_ar?(inbox)
    conexao = inbox.waha_conexao_aberta
    return false if conexao.nil? || conexao.conectada_em.nil? || conexao.conectada_em < VISTA_HA_POUCO.ago
    return false if conexao.caiu_em || conexao.conector_desligado_em || conexao.motivo

    !Waha::Conexoes::EstadoDaSessao.sem_login?(inbox.id)
  end

  # O motor respondeu: o que as telas guardaram desta caixa, e o "não deu para ver", não valem mais.
  def self.esquecer_estado(inbox_id)
    Rails.cache.delete(chave_do_estado(inbox_id))
    Waha::Conexoes::SemResposta.esquecer
  end

  # O estado que a faixa da lista consulta (WahaInboxesController#status), guardado por alguns segundos.
  def self.chave_do_estado(inbox_id)
    "waha/inbox_status/#{inbox_id}"
  end

  def queda?
    confirmada_em.present? && voltou_em.nil?
  end

  # #3419: por que a caixa caiu, quando o motor disse (Waha::Conexoes::EstadoDaSessao): `banned` ou `engine_issue`. Quem escolheu
  # outro número descartou o login do número bloqueado: passado o prazo, não há o que esperar, e a tela volta ao QR Code de sempre.
  def motivo_vigente
    return if motivo.blank? || voltou_em
    return if outro_numero_em && motivo_ate&.past?

    motivo
  end

  def sem_motivo!
    update!(motivo: nil, motivo_ate: nil, motivo_causa: nil, outro_numero_em: nil) if motivo || outro_numero_em
  end

  # Só há data de queda de quem já foi visto conectado.
  def desde
    caiu_em if conectada_em
  end

  def avisar?
    queda? && conectada_em.present? && avisada_em.nil?
  end

  def lembrar?
    queda? && avisada_em.present? && lembrada_em.nil? && avisada_em <= LEMBRETE.ago
  end

  # A caixa foi vista conectada, com o conector ligado. Depois de uma queda, fecha esta linha e abre outra; uma falha só
  # não é queda.
  def conectada!
    return if registrada_agora?

    primeira_vez = false
    fechou = with_lock do
      next false if voltou_em || conector_desligado_em
      next fechar! if periodo_fora?

      primeira_vez = conectada_em.nil?
      ainda_conectada!
    end
    encerrar_avisos if fechou
    # #3651: vista conectada pela primeira vez sem ninguém ter pedido outro QR Code. A lista de canais que o painel guarda
    # ainda diz "nunca conectou": sem renovar a chave, a jornada de conectar e a lista seguem dizendo que falta ler o QR Code.
    inbox.update_account_cache if primeira_vez
  end

  # A caixa foi vista fora. `segurar`: muitas caíram juntas (Waha::Conexoes::Conferencia), então ninguém é confirmado agora.
  # `desde`: a queda começou antes desta conferência (a sessão sumiu do motor sem ninguém ver).
  def fora!(segurar: false, desde: Time.current)
    confirmou = with_lock do
      next false if voltou_em

      update!(caiu_em: desde) if caiu_em.nil?
      next false if segurar || confirmada_em || caiu_em > ENTRE_CONFERENCIAS.ago

      update!(confirmada_em: Time.current)
    end
    inbox.update_account_cache if confirmou
  end

  # Alguém pediu para reconectar: a conexão que havia acaba aqui.
  def pedida!(user)
    update!(caiu_em: caiu_em || Time.current, reconectada_por: user)
    self.class.esquecer_estado(inbox_id)
  end

  def push_event_data
    { id: id, inbox_id: inbox_id }
  end

  private

  def registrada_agora?
    caiu_em.nil? && conectada_em.present? && conectada_em > REGISTRO.ago
  end

  def periodo_fora?
    caiu_em.present? && (confirmada_em.present? || reconectada_por_id.present? || caiu_em <= DUAS_CONFERENCIAS.ago)
  end

  def fechar!
    update!(voltou_em: Time.current)
    self.class.create!(account_id: account_id, inbox_id: inbox_id, conectada_em: voltou_em)
    true
  end

  def ainda_conectada!
    update!(caiu_em: nil, conectada_em: Time.current, motivo: nil, motivo_ate: nil, motivo_causa: nil, outro_numero_em: nil)
    false
  end

  # O texto do aviso passa a dizer que reconectou, e ele sai dos não lidos.
  def encerrar_avisos
    self.class.esquecer_estado(inbox_id)
    inbox.update_account_cache
    notifications.where(read_at: nil).find_each { |aviso| aviso.update!(read_at: Time.current) }
  end
end
