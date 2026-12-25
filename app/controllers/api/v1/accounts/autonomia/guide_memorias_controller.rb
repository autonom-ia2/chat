# O que o Guia lembra (#933), no painel "O que eu sei": ver, corrigir, apagar e desfazer.
#
# Cada pessoa vê as dela e as da corretora. A de outra pessoa responde 404,
# igual a uma que não existe (como `GuideConversasController`). A da corretora
# todo mundo vê, e só administrador corrige ou apaga (403). Mesmo gate do Guia.
class Api::V1::Accounts::Autonomia::GuideMemoriasController < Api::V1::Accounts::BaseController
  MEMORIA = ::Autonomia::Guide::Memoria
  APAGADA = ::Autonomia::Guide::MemoriaApagada

  before_action :ensure_guide_enabled
  before_action :carregar_memoria, only: [:update, :destroy]
  before_action :so_administrador_na_corretora, only: [:update, :destroy]

  def index
    render json: {
      pessoais: MEMORIA.pessoais(Current.account, Current.user).em_ordem.includes(:turno).map(&:para_tela),
      corretora: MEMORIA.da_corretora_em_ordem(Current.account).map(&:para_tela),
      pode_editar_corretora: administrador?,
      limites: { pessoais: MEMORIA::TETO_PESSOAL, corretora: MEMORIA::TETO_CORRETORA }
    }
  end

  def update
    if @memoria.corrigir(params[:texto].to_s.squish, autor: Current.user)
      render json: @memoria.para_tela.merge('sairam' => Array(@memoria.sairam))
    else
      render json: { error: @memoria.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end
  end

  # Sai na hora. O `token` é o que o "Desfazer" manda de volta.
  def destroy
    render json: { token: APAGADA.apagar(@memoria, user: Current.user) }
  end

  # A permissão vale a de agora, e não a de quando apagou. `memoria` nula: o dado era de uma empresa que a conta não é mais.
  def desfazer
    apagada = APAGADA.abrir(params[:token], account: Current.account, user: Current.user)
    return head :not_found if apagada.nil?
    return head :forbidden if apagada.corretora? && !administrador?

    render json: { memoria: apagada.devolver&.para_tela }
  end

  private

  def carregar_memoria
    @memoria = MEMORIA.visiveis(Current.account, Current.user).find_by(id: params[:id])
    head :not_found if @memoria.nil?
  end

  def so_administrador_na_corretora
    head :forbidden if @memoria.corretora? && !administrador?
  end

  def administrador?
    Current.account_user&.administrator? == true
  end

  def ensure_guide_enabled
    head :not_found unless ::Autonomia::Guide::Seed.eligible?(Current.account)
  end
end
