# O "oi" que o agente responde antes de ser ligado (#4087, `Onboarding::Resposta::Teste`). Toda ação devolve como o teste
# está, que é o que a tela mostra.
class Api::V1::Accounts::PrimeirosPassos::TestesController < Api::V1::Accounts::BaseController
  before_action :ensure_liberado

  def show
    mostrar
  end

  def create
    teste.comecar
    mostrar
  end

  # Com `conversa`, é a do teste; sem ela, "não era este".
  def update
    params[:conversa].present? ? teste.escolher(params[:conversa]) : teste.desfazer
    mostrar
  end

  # `sozinho`: foi o Guia que pediu, pela demora, e não ela.
  def tentar
    teste.tentar_de_novo(retomar: params[:sozinho].blank?)
    mostrar
  end

  def mandar
    render json: teste.to_h.merge(mandou: teste.mandar)
  end

  def ligar
    motivo = teste.ligar
    Rails.logger.warn("[onboarding][teste] não ligou account=#{Current.account.id} motivo=#{motivo}") if motivo
    render json: teste.to_h.merge(motivo: motivo)
  end

  private

  def mostrar
    render json: teste.to_h
  end

  def teste
    @teste ||= Onboarding::Resposta::Teste.new(Current.account, Current.account.inboxes.find(params[:inbox_id]))
  end

  def ensure_liberado
    head :not_found unless Onboarding::Montagem::NaFila.liberada?(Current.account, Current.account_user)
  end
end
