# ATÉ QUANDO O MESMO PEDIDO VALE (entrega 10), E O DIA EM QUE A EXECUÇÃO FOI ABERTA (chat#3294).
#
# Separado do `ToolRun` pelo mesmo motivo de `ListasDeEntrega` e `ConsultaHttp`: a classe está no teto de linhas.
module Autonomia::Agents::ToolRun::ValidadeDoPedido
  extend ActiveSupport::Concern

  # Por quanto tempo uma consulta ENCERRADA com entrega ainda conta como "este pedido já foi feito", quando a
  # ferramenta não diz outra coisa (`Native::Base.pedido_ainda_vale?`; a cotação de seguro responde pelo dia).
  # Depois disso, repetir os mesmos dados é um pedido novo (o preço muda; a cotação do portal vence).
  # É decisão registrada, não medida: o plano fala em "última execução" sem prazo; sem prazo, dados
  # idênticos ficariam barrados para sempre na conversa.
  PEDIDO_VALE_POR = 24.hours

  # -> a ferramenta ainda dá esta execução encerrada como pedido feito? A consulta HTTP (#1430) e o slug fora do
  # catálogo ficam na janela padrão: o slug da HTTP pode ser o de uma nativa.
  def pedido_ainda_vale?
    ferramenta = consulta_http? ? nil : ::Autonomia::Agents::Tools::Registry.find(slug)
    ferramenta ? ferramenta.pedido_ainda_vale?(self) : encerrada_em > PEDIDO_VALE_POR.ago
  end

  # PREÇO DE COTAÇÃO SÓ VALE NO DIA EM QUE SAIU (decisão do Rodrigo, 01/12/2026, chat#3294). O dia é o da ABERTURA, no
  # fuso dos relatórios da conta (o mesmo das datas que o especialista lê, `Specialists::Materia#data`): é quando o
  # portal calculou o preço, e nem o encerramento nem uma publicação adiada o renovam. O portal não diz até quando a
  # cotação vale.
  # -> a data da abertura no fuso da conta.
  def dia_da_abertura
    created_at.in_time_zone(fuso_da_conta).to_date
  end

  # -> a execução foi aberta hoje, no fuso da conta?
  def do_dia?(agora = Time.current)
    dia_da_abertura == agora.in_time_zone(fuso_da_conta).to_date
  end

  private

  def fuso_da_conta
    ActiveSupport::TimeZone[account&.reporting_timezone.to_s] || Time.zone
  end
end
