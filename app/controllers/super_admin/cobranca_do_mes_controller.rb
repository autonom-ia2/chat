# A cobrança do mês no super admin (#3719 PR 5b, decisão 7): quem paga cada agente no mês escolhido, com os totais
# e o CSV para cobrar. A conta e as regras ficam em `Autonomia::PlanosDeAgente::CobrancaDoMes`; aqui só a página.
# O mês vem no link (`?mes=2026-12`), com as setas de anterior e próximo, sem lista de escolha.
class SuperAdmin::CobrancaDoMesController < SuperAdmin::ApplicationController
  def show
    @mes = Autonomia::PlanosDeAgente::CobrancaDoMes.mes(params[:mes])
    @cobranca = Autonomia::PlanosDeAgente::CobrancaDoMes.new(@mes)

    respond_to do |format|
      format.html
      format.csv do
        send_data @cobranca.csv, filename: "cobranca-dos-agentes-#{@mes.strftime('%Y-%m')}.csv", type: 'text/csv; charset=utf-8'
      end
    end
  end
end
