# "Criar campanha" da lista de Relacionamentos (#4144): as pessoas do grupo viram um Público de Campanhas, para quem pode
# montar campanha (a mesma chave de criar Público em Campanhas). Com os Públicos desligados na instalação, 404.
class Api::V1::Accounts::Relacionamentos::PublicoController < Api::V1::Accounts::Relacionamentos::AcaoEmGrupoController
  CAMPOS = %w[pessoa_ids nome].freeze

  before_action :exigir_publicos

  def create
    authorize ::CampaignImport, :create?
    pedido = corpo(params.permit(:nome, pessoa_ids: []))
    render json: ::Relacionamentos::CriarPublico.new(**de_quem_pede, **pedido).call, status: :created
  end

  private

  def exigir_publicos
    head :not_found unless ::CampaignJourney::Config.enabled? && ::CampaignImports::Config.enabled?
  end
end
