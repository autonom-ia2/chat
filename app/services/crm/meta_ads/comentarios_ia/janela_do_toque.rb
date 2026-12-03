# Cuidar dos comentários (#3306): o toque no botão do caminho abre a janela de resposta da Meta, como uma mensagem da pessoa,
# mas entra na conversa como atividade (Toque). A hora do último toque fica na própria conversa: Conversations::
# MessageWindowService e Meta::HumanAgentTag a somam à última mensagem recebida, sem outra ida ao banco por conversa da lista.
# Só no Instagram, onde o caminho existe.
module Crm::MetaAds::ComentariosIa::JanelaDoToque
  CHAVE = 'meta_ads_comment_tapped_at'.freeze
  # Na atividade do toque: a tela aberta libera o campo de resposta na hora (store/modules/conversations/actions.js, addMessage).
  ABRE_A_JANELA = { 'opens_reply_window' => true }.freeze

  module_function

  # Sem callbacks: não é mudança da conversa para webhook, robô ou automação.
  def anotar!(conversation)
    conversation.with_lock do
      conversation.update_columns( # rubocop:disable Rails/SkipsModelValidations
        additional_attributes: conversation.additional_attributes.to_h.merge(CHAVE => Time.current.to_i)
      )
    end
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
