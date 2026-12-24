# Cuidar dos comentários (#4059, #4010): a hora da última resposta de uma pessoa da equipe em cada conversa, pelo painel ou pelo aplicativo do
# Instagram. Lida em lotes e sem o texto: a conversa pode ser longa. O eco do aplicativo vem sem remetente; robô e modelo ficam de fora já no
# banco. A que falhou no envio não conta: a pessoa não a recebeu.
module Crm::MetaAds::ComentariosIa::UltimaDaEquipe
  # O que diz se a mensagem é de uma pessoa da equipe, sem trazer o texto.
  SO_A_AUTORIA = %i[id conversation_id created_at message_type sender_type private status content_attributes additional_attributes].freeze
  EQUIPE = Autonomia::Agents::Operate::PessoaDaEquipe

  module_function

  # mensagens: o recorte de quem pergunta (quais conversas, e desde quando). -> { conversation_id => Time }
  def por_conversa(mensagens)
    da_equipe = mensagens.unscope(:order).select(SO_A_AUTORIA).where(message_type: :outgoing, private: false, sender_type: ['User', nil])
    da_equipe.find_each.with_object({}) do |mensagem, ultima|
      next if mensagem.failed? || !(EQUIPE.da_pessoa?(mensagem) || EQUIPE.eco_do_celular?(mensagem))

      ultima[mensagem.conversation_id] = [ultima[mensagem.conversation_id], mensagem.created_at].compact.max
    end
  end
end
