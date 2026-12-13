# As respostas da cobrança de um agente (#3719): a do contratado (`Agents::PlanoController`) e a do Agente de Cotação
# (`Insurance::PlanoController`, PR 3c). Aceitar, parar e ver o histórico é só do administrador da conta (decisão 6:
# plano, faturas e pagamentos não viram chave de função, regra do Financeiro no CLAUDE.md). Quem inclui define
# `cobranca`.
module Autonomia::RespostasDoPlano
  extend ActiveSupport::Concern

  private

  def administrador?
    Current.account_user&.administrator? || false
  end

  def somente_administrador
    return if administrador?

    render json: { error: 'somente_administrador', message: mensagem_do_plano('somente_administrador') }, status: :forbidden
  end

  def aceitar_ou_parar
    render json: { payload: yield }
  rescue ::Autonomia::PlanosDeAgente::Cobranca::Invalida => e
    recusar(e.codigo)
  end

  # A janela mudou: a resposta leva o estado de agora, e a tela mostra a janela nova sem outro pedido.
  def recusar(codigo)
    corpo = { error: codigo, message: mensagem_do_plano(codigo) }
    return render(json: corpo.merge(payload: cobranca.estado(administrador: true)), status: :conflict) if codigo == 'aviso_mudou'

    render json: corpo, status: :unprocessable_entity
  end

  def mensagem_do_plano(codigo)
    I18n.t("autonomia.planos_de_agente.errors.#{codigo}")
  end
end
