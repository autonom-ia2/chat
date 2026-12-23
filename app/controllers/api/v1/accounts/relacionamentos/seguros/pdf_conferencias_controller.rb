# O PDF que está diferente do cadastro, resolvido com um toque na gaveta do seguro (#4066; Carteira::Pdf::Conferencia). As duas
# ações pedem poder editar a pessoa, como corrigir o seguro. Guardar a apólice nova fecha o card da renovação aberta: pede também
# poder fechar aquele card no quadro (Crm::CardPolicy#close?).
class Api::V1::Accounts::Relacionamentos::Seguros::PdfConferenciasController < Api::V1::Accounts::Relacionamentos::CarteiraController
  before_action :achar_seguro
  before_action :poder_editar

  # POST seguros/:id/pdf/conferencia: { usar: 'pdf' | 'cadastro' | 'certo' | 'apolice_nova' }. Devolve o seguro como ficou; em
  # `apolice_nova`, o seguro novo.
  def create
    usar = corpo(:usar)['usar']
    poder_fechar_o_card if usar == ::Carteira::Pdf::Conferencia::APOLICE_NOVA
    seguro = pdf_diferente.usar(usar)
    responder_seguro(seguros_da_conta.find(seguro.id))
  end

  # DELETE seguros/:id/pdf/conferencia: o "Desfazer".
  def destroy
    corpo
    responder_seguro(pdf_diferente.desfazer)
  end

  private

  def poder_fechar_o_card
    card = @seguro.crm_card
    authorize card, :close? if card&.open?
  end

  def pdf_diferente
    ::Carteira::Pdf::Conferencia.new(@seguro, user: Current.user)
  end
end
