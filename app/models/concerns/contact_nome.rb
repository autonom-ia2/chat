# #4260 — o nome que uma pessoa escreve no painel (na conversa, na ficha, pelo Guia) nunca mais é trocado sozinho.
# A pessoa é quem está na requisição (Current.user). O que o WhatsApp troca passa por `trocar_nome_pelo_whatsapp`, que
# não conta como escrito mesmo quando a troca acontece com a conversa aberta. Ver Whatsapp::NomeTrocado.
module ContactNome
  extend ActiveSupport::Concern

  included do
    before_save :marcar_nome_escrito, if: :nome_escrito_agora?
  end

  def trocar_nome_pelo_whatsapp(nome, atributos)
    @nome_pelo_whatsapp = true
    update(name: nome, additional_attributes: atributos)
  ensure
    @nome_pelo_whatsapp = false
  end

  def trocar_nome_pelo_whatsapp!(nome, atributos)
    trocar_nome_pelo_whatsapp(nome, atributos) || raise(ActiveRecord::RecordInvalid, self)
  end

  private

  def nome_escrito_agora?
    will_save_change_to_name? && !@nome_pelo_whatsapp && Current.user.is_a?(User) && !Waha::NomeAutomatico.automatico?(name, self)
  end

  def marcar_nome_escrito
    self.additional_attributes = additional_attributes.to_h.except(Whatsapp::NomeTrocado::TROCADO)
                                                      .merge(Whatsapp::NomeTrocado.marca_de_escrito(self))
  end
end
