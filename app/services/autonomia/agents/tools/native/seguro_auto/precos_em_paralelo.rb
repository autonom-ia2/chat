# OS PREÇOS DOS PLANOS DE UMA COTAÇÃO do Seguro Auto Justos (#3273, T12), em paralelo: um `POST /pricing` por plano
# (0,5–1,1 s cada; em fila, os 4 planos somariam até 4 s no turno). O preço mostrado é sempre o anual do pricing
# (`Precos.de`), nunca `plans[].price` nem `annual_price` (R2).
#
# THREADS (R-P22, guia de threads do Rails): o cliente já entrou ANTES dos futuros (o `Justos::Cliente` faz o login na
# primeira chamada, a cotação, na thread do turno), então cada futuro só faz HTTP, sem ActiveRecord nem `Rails.cache`,
# dentro de `Rails.application.executor.wrap`; quem espera chama `.value!` dentro de
# `ActiveSupport::Dependencies.interlock.permit_concurrent_loads` (sem isso, um autoload na thread com o pai esperando
# é deadlock no dev/test sem eager load). O `zip(...).value!` levanta o erro original do futuro que falhou (o
# `Justos::Cliente::Erro`), antes de qualquer gravação: plano sem preço nunca entra em `planos` (contrato T9).
#
# Limite aceito: o 401 com o Bearer guardado faz o cliente apagar o guardado e entrar de novo de dentro do futuro (o
# `Rails.cache` do Bearer, que é seguro entre threads); só acontece quando o Bearer venceu entre a cotação e o preço.
module Autonomia::Agents::Tools::Native::SeguroAuto::PrecosEmParalelo
  module_function

  # -> os planos (`{ 'chave', 'nome', 'selecao', ... }`) com `'precos'`, na mesma ordem. Erro em qualquer preço sobe.
  def dos(cliente:, quote_id:, planos:)
    futuros = planos.map do |plano|
      Concurrent::Promises.future { Rails.application.executor.wrap { cliente.precificar(quote_id, plano['selecao']) } }
    end
    anuais = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { Concurrent::Promises.zip(*futuros).value! }
    planos.zip(anuais).map do |plano, anual|
      plano.merge('precos' => Autonomia::Agents::Tools::Native::SeguroAuto::Precos.de(anual))
    end
  end
end
