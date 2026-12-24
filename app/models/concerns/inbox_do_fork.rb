# O que o fork pendura na caixa e precisa sair pela app quando ela é apagada (destroy síncrono, antes do DELETE).
# Incluído no mesmo ponto do Inbox em que as associações ficavam: a ordem dos callbacks de destroy não muda.
module InboxDoFork
  extend ActiveSupport::Concern

  included do
    # Conserto "caixa deletada" (Autonomia Agents): a FK autonomia_agent_inboxes.inbox_id (sem
    # ON DELETE CASCADE) barrava o Inbox#destroy quando havia agente conectado. dependent: :destroy
    # (síncrono, NÃO _async) remove o vínculo ANTES da deleção do Inbox → some a FK; e o
    # after_destroy de cada AgentInbox limpa o AgentBot-espelho + AgentBotInbox. Agente vira "sem caixa".
    # Inerte em instalações sem o módulo (tabela ausente ⇒ nenhuma linha associada).
    has_many :autonomia_agent_inboxes, class_name: 'Autonomia::Agents::AgentInbox', dependent: :destroy
    # #4010: o cuidado de um anúncio só guarda a caixa para vender no Direct dela, e pode responder também no Facebook. Sem a caixa,
    # ele para de vender e fica. Antes do dependent abaixo.
    before_destroy :soltar_cuidados_de_anuncio
    # #2487: o cuidado dos comentários sai pela app (não pela cascata do banco), para levar o material só do post junto
    # com os trechos e o arquivo.
    has_many :crm_meta_ads_comment_cares, class_name: 'Crm::MetaAdsCommentCare', dependent: :destroy
    # #3326: os períodos de conexão da caixa WAHA, com os avisos deles no sino, e o que está aberto agora.
    has_many :waha_conexoes, class_name: 'Waha::Conexao', dependent: :destroy
    has_one :waha_conexao_aberta, -> { abertas }, class_name: 'Waha::Conexao', dependent: false, inverse_of: :inbox
    # #4066: os vínculos que restam saem depois, quando já não dá para saber de que canal eram (Carteira::TelefoneDeclarado).
    before_destroy { Carteira::TelefoneDeclarado.guardar(ContactInbox.where(inbox_id: id)) }
  end

  private

  def soltar_cuidados_de_anuncio
    crm_meta_ads_comment_cares.where(target_kind: 'ad').find_each { |care| care.update_columns(inbox_id: nil, selling_since: nil) } # rubocop:disable Rails/SkipsModelValidations
    crm_meta_ads_comment_cares.reset
  end
end
