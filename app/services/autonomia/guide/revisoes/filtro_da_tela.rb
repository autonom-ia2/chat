# O filtro avançado de Conversas, com a mesma permissão, inteiro e não uma página (#4082).
class Autonomia::Guide::Revisoes::FiltroDaTela < Conversations::FilterService
  def escopo
    @params[:payload] = Crm::AnuncioDeOrigem::FiltroDeConversas.payload(
      @params[:payload], user: Current.user, account_user: Current.account_user, account: @account
    )
    validate_query_operator
    query_builder(@filters['conversations'])
  end
end
