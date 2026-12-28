# #4260 — o nome que uma pessoa escreve no painel (na conversa, na ficha, pelo Guia) nunca mais é trocado sozinho.
# Quem recebe o pedido diz que foi uma pessoa (`nome_escrito_por_pessoa`, no ContactsController). O conector do WhatsApp usa a
# mesma API com o token de um usuário, e o nome que ele grava veio do WhatsApp: continua acompanhando. Ver
# Whatsapp::NomeTrocado.
module ContactNome
  extend ActiveSupport::Concern

  included do
    attr_accessor :nome_escrito_por_pessoa

    before_save :marcar_nome_escrito, if: :nome_escrito_agora?
  end

  private

  def nome_escrito_agora?
    nome_escrito_por_pessoa && will_save_change_to_name? && !Waha::NomeAutomatico.automatico?(name, self)
  end

  def marcar_nome_escrito
    self.additional_attributes = additional_attributes.to_h.except(Whatsapp::NomeTrocado::TROCADO)
                                                      .merge(Whatsapp::NomeTrocado.marca_de_escrito(self))
  end
end
