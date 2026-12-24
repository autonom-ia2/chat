# Carteira de seguros (E4, #2897): os seguros da pessoa. Apagar o contato apaga as apólices dele pelo app, uma a uma:
# a chave `carteira_apolices.contact_id` não tem cascata de propósito, porque a apólice guarda um PDF e a cascata do
# banco apagaria a linha e deixaria o arquivo no armazenamento. Vale para todo caminho que destrói o contato com
# callbacks (DELETE contacts/:id, exclusão em lote, mescla). Na mescla as apólices passam antes para o contato que fica
# (ContactMergeAction), e na exclusão da conta elas saem antes dos contatos (Autonomia::ExclusaoDaConta).
module ContactCarteira
  extend ActiveSupport::Concern

  included do
    has_many :apolices, class_name: 'Carteira::Apolice', dependent: :destroy

    # #4147: a ficha passou para outro WhatsApp, ou outro e-mail. O que foi dito antes não prova quem é o de agora. Vem antes do `preservar`: também
    # muda os atributos.
    before_update(if: -> { will_save_change_to_custom_attributes? || will_save_change_to_email? }) { Carteira::NumeroDaConversa.marcar_troca(self) }

    # #4066: a marca do telefone que a própria pessoa pode ter informado, e a da troca de WhatsApp (#4147), não saem com a gravação de
    # quem leu a ficha antes delas.
    # Depois de todo before_save: a empresa também muda os atributos ali (ContactCompanyAssociation).
    before_create(if: :will_save_change_to_additional_attributes?) { Carteira::TelefoneDeclarado.preservar(self) }
    before_update(if: :will_save_change_to_additional_attributes?) { Carteira::TelefoneDeclarado.preservar(self) }
  end
end
