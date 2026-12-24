# "Ajustar renovações" (E5, #2898): ler e guardar onde ficam as renovações da conta. Ler pede o mesmo que ver a carteira
# (ver contatos). Guardar muda uma escolha da conta inteira e diz em que funil o CRM recebe os cards: pede editar
# contatos (`contact_manage`) e a chave de funis, uma das duas (`crm_manage_pipelines` ou `crm_admin`, a mesma régua
# da Automação: Carteira::Renovacao::Ajustes.pode_mudar?). Ligar o lembrete ao cliente (#4143) é a mesma permissão; aceitar
# o custo da Meta não é daqui, é da rota da autorização (WhatsappTemplateConsentsController), com a chave do financeiro. Só
# aceita funil que quem pede enxerga no quadro. Quem só lê recebe `semPermissao`, e a tela não oferece o salvar.
class Api::V1::Accounts::Relacionamentos::Seguros::RenovacoesController < Api::V1::Accounts::Relacionamentos::CarteiraController
  CAMPOS = ::Carteira::Renovacao::SalvarAjustes::CAMPOS

  before_action :sem_parametros, only: :show
  before_action :poder_mudar, only: :update

  def show
    render json: ::Carteira::Renovacao::Ajustes.new(Current.account, funis: funis, quem: Current.account_user).call
  end

  def update
    config = ::Carteira::Renovacao::SalvarAjustes.new(Current.account, pedido, user: Current.user, funis: funis).call
    render json: ::Carteira::Renovacao::Ajustes.guardados(config).merge(aviso: ::Carteira::Renovacao::Ajustes.aviso(config, Current.account_user))
  end

  private

  # O `permit` fica escrito aqui: é dele que sai o formato com que o Guia sabe os campos desta ação. O `corpo` recusa o resto.
  def pedido
    corpo(*CAMPOS)
    params.permit(*CAMPOS).to_h
  end

  # Os funis que a pessoa vê no quadro, como no "Criar cards" da lista. Com o CRM desligado, ou para quem a função não
  # dá o CRM, não há funil para escolher.
  def funis
    return ::Crm::Pipeline.none unless ::Crm::Config.enabled? && policy(::Crm::Pipeline).index?

    policy_scope(::Crm::Pipeline)
  end

  def poder_mudar
    raise Pundit::NotAuthorizedError unless ::Carteira::Renovacao::Ajustes.pode_mudar?(Current.account_user)
  end
end
