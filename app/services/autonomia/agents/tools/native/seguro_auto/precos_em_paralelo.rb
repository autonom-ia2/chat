# OS PREÇOS DOS PLANOS DE UMA COTAÇÃO do Seguro Auto Justos (#3273, T12), em paralelo: um `POST /pricing` por plano
# (0,5–1,1 s cada; em fila, os 4 planos somariam até 4 s no turno). O preço mostrado é sempre o anual do pricing
# (`Precos.de`), nunca `plans[].price` nem `annual_price` (R2).
#
# THREADS (R-P22, guia de threads do Rails; T12 correção 1): `dos` entra na Justos na thread do turno (`cliente.entrar`)
# antes dos futuros, e cada futuro chama o preço com `reentrar: false`: só usa esse Bearer, sem `Rails.cache`, sem
# trocar o Bearer do cliente e sem ActiveRecord, dentro de `Rails.application.executor.wrap`. Quem espera chama `.value!`
# dentro de `ActiveSupport::Dependencies.interlock.permit_concurrent_loads` (sem isso, um autoload na thread com o pai
# esperando é deadlock no dev/test sem eager load).
#
# 401/403 NUM FUTURO vira `INDISPONIVEL`, nunca `ACESSO_RECUSADO`: o mesmo acesso acabou de cotar, então não é o login
# da corretora que caiu, e o acesso não é marcado como recusado (o modelo tenta uma vez de novo, com login novo se for o
# caso). Escolhido por ser o caminho mais simples (sem recalcular em fila).
#
# FALHAS: o preço dos planos prontos é obrigatório: qualquer erro sobe antes de qualquer gravação, e plano sem preço
# nunca entra em `planos` (contrato T9). O 4xx no preço do PERSONALIZADO (a combinação de coberturas não existe para
# este carro) só o tira da lista: os prontos seguem e quem chama avisa o modelo.
#
# O ERRO QUE SOBE É O DO PRIMEIRO PLANO QUE FALHOU, como veio (CI de c4b35eee59): `zip(...).value!` embrulha as razões
# em `Concurrent::MultipleErrors` quando mais de um futuro falha (o 401 ou o 4xx batem em todos os planos), e essa classe
# escapava do `Justos::Cliente::Erro` que a ferramenta trata. Por isso espera todos (`zip(...).wait`, que não levanta;
# nenhum futuro fica rodando depois da volta) e lê cada um em ordem (`value!` do futuro levanta a razão dele). Razão que
# não é `Cliente::Erro` também sobe como veio (C9).
module Autonomia::Agents::Tools::Native::SeguroAuto::PrecosEmParalelo
  Erro = Autonomia::Seguradoras::Justos::Cliente::Erro
  Codigos = Autonomia::Seguradoras::Justos::Codigos

  module_function

  # -> os planos (`{ 'chave', 'nome', 'selecao', ... }`) com `'precos'`, na mesma ordem; o personalizado recusado fica de
  # fora. Erro em qualquer preço de pronto sobe.
  def dos(cliente:, quote_id:, planos:)
    cliente.entrar
    futuros = planos.map { |plano| futuro(cliente, quote_id, plano) }
    anuais = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { esperar(futuros) }
    planos.zip(anuais).filter_map do |plano, anual|
      plano.merge('precos' => Autonomia::Agents::Tools::Native::SeguroAuto::Precos.de(anual)) if anual
    end
  end

  # -> os anuais na ordem dos planos; o primeiro futuro que falhou levanta a razão dele.
  def esperar(futuros)
    Concurrent::Promises.zip(*futuros).wait
    futuros.map(&:value!)
  end

  def futuro(cliente, quote_id, plano)
    Concurrent::Promises.future { Rails.application.executor.wrap { preco(cliente, quote_id, plano) } }
  end

  # -> o anual, ou nil para o personalizado que a Justos recusou.
  def preco(cliente, quote_id, plano)
    cliente.precificar(quote_id, plano['selecao'], reentrar: false)
  rescue Erro => e
    return if e.codigo == Codigos::PEDIDO_INVALIDO && plano['chave'] == Autonomia::Agents::Tools::Native::SeguroAuto::PlanosDoAuto::PERSONALIZADO
    raise Erro, Codigos::INDISPONIVEL if e.codigo == Codigos::ACESSO_RECUSADO

    raise
  end
end
