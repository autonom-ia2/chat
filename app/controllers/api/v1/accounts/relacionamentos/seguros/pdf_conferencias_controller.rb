# O PDF que está diferente do cadastro, resolvido com um toque na gaveta do seguro (#4066; Carteira::Pdf::Conferencia). As duas
# ações pedem poder editar a pessoa, como corrigir o seguro, e a `versao` do aviso que a tela mostrava (`pdfParaConferir`). Guardar
# a apólice nova fecha o card da renovação aberta: pede também poder fechar aquele card no quadro (Crm::CardPolicy#close?).
class Api::V1::Accounts::Relacionamentos::Seguros::PdfConferenciasController < Api::V1::Accounts::Relacionamentos::CarteiraController
  before_action :achar_seguro
  before_action :poder_editar

  # POST seguros/:id/pdf/conferencia: { usar: 'pdf' | 'cadastro' | 'certo' | 'e_apolice' | 'apolice_nova', versao: }. Devolve o seguro como
  # ficou; em `apolice_nova`, o seguro novo.
  def create
    pedido = corpo(:usar, :versao)
    seguro = pdf_diferente.usar(pedido['usar'], versao: pedido['versao']) { |card| authorize card, :close? }
    ::Carteira::ComAEquipe::PdfResolvido.avisar(@seguro, user: Current.user, nova: (seguro if seguro.id != @seguro.id))
    responder_seguro(seguros_da_conta.find(seguro.id))
  end

  # DELETE seguros/:id/pdf/conferencia: { versao: }, a mesma do toque. O "Desfazer".
  def destroy
    responder_seguro(pdf_diferente.desfazer(versao: corpo(:versao)['versao']))
  end

  private

  def pdf_diferente
    ::Carteira::Pdf::Conferencia.new(@seguro, user: Current.user)
  end
end
