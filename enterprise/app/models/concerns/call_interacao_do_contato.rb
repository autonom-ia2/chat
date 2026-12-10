# A ligação FEITA pela equipe ou pela IA conta como a última interação do cliente só quando ele atendeu (#3637, regra do
# Rodrigo, 10/12/2026). É o mesmo carimbo da mensagem dele (`contacts.last_activity_at`, Message#update_contact_activity)
# que os segmentos por "última interação" leem (Relacionamentos, filtros, público das campanhas).
#
# A ligação RECEBIDA já conta sempre, pela linha (ou mensagem) dela na conversa, que é do cliente: nada muda aqui. A
# feita não tem o cliente como autor (Waha::Ligacoes::LinhaDeSaida, Voice::CallMessageBuilder), então o carimbo vem da
# ligação: quando ela ganha o início (o cliente atendeu) ou, sem o aviso do início, quando termina concluída e com
# duração (a mesma regra de Waha::Ligacoes::LinhaDeSaida.conversaram?).
module Concerns::CallInteracaoDoContato
  extend ActiveSupport::Concern

  included do
    after_update_commit :contar_como_interacao_do_contato, if: :cliente_atendeu_agora?
  end

  private

  def cliente_atendeu_agora?
    outgoing? && contact.present? && (comecou_agora? || concluiu_sem_inicio?)
  end

  def comecou_agora?
    saved_change_to_started_at? && started_at_before_last_save.nil? && started_at.present?
  end

  def concluiu_sem_inicio?
    saved_change_to_status? && status == 'completed' && started_at.nil? && duration_seconds.to_i.positive?
  end

  def contar_como_interacao_do_contato
    contact.update(last_activity_at: Time.current)
  end
end
