# Cuidar dos comentários (#3306): o toque no botão do caminho abre a janela de resposta da Meta, como uma mensagem da pessoa,
# mas entra na conversa como atividade (Toque). A hora do último toque fica na própria conversa: Conversations::
# MessageWindowService e Meta::HumanAgentTag a somam à última mensagem recebida, sem outra ida ao banco por conversa da lista.
# Só no Instagram, onde o caminho existe.
module Crm::MetaAds::ComentariosIa::JanelaDoToque
  CHAVE = 'meta_ads_comment_tapped_at'.freeze
  # Na atividade do toque: a tela aberta libera o campo de resposta na hora (store/modules/conversations/actions.js, addMessage).
  ABRE_A_JANELA = { 'opens_reply_window' => true }.freeze

  module_function

  # Sem callbacks: não é mudança da conversa para webhook, robô ou automação. Num UPDATE só, e não com with_lock: a conversa
  # pode ter nascido neste mesmo toque, e nela o with_lock falha (o display_id vem do banco e fica como mudança não gravada).
  #
  # `hora`: quando a pessoa abriu a janela, se quem chama a sabe (#4012). Vale a mais recente, comparada no banco: um evento
  # atrasado ou repetido não encurta nem estica a janela.
  def anotar!(conversation, hora: Time.current)
    marca = { CHAVE => [hora, toque(conversation)].compact.max.to_i }
    Conversation.where(id: conversation.id).update_all( # rubocop:disable Rails/SkipsModelValidations
      [<<~SQL.squish, { chave: CHAVE, hora: marca[CHAVE] }]
        additional_attributes = COALESCE(additional_attributes, '{}'::jsonb) ||
          jsonb_build_object(:chave, GREATEST(:hora, (additional_attributes ->> :chave)::bigint))
      SQL
    )
    conversation.additional_attributes = conversation.additional_attributes.to_h.merge(marca)
    conversation.clear_attribute_changes([:additional_attributes])
  end

  # A última vez em que a pessoa abriu a janela: escreveu ou tocou. nil quando nenhuma das duas.
  def ultima_abertura(conversation, last_incoming)
    [last_incoming&.created_at, toque(conversation)].compact.max
  end

  def toque(conversation)
    return unless conversation.inbox&.channel_type == 'Channel::Instagram'

    conversation.additional_attributes.to_h[CHAVE]&.then { |segundos| Time.zone.at(segundos) }
  end
end
