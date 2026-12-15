# A LIBERAÇÃO SEM COBRANÇA DA PROSPECÇÃO (#3912, decisão 2 do Rodrigo, 15/12). A marca da Prospecção no super admin
# (`Prospecting::Config::INTERNAL_ATTR_KEY`) é a liberação, como a da Cotação (`Insurance::Liberacao`). Ligar e tirar
# passam por aqui, do botão da conta e da aba "Agentes cobrados", e o plano espelha a escolha:
# - ligar: a marca e o plano liberado (o plano que não existe nasce liberado, origem `super_admin`, com o preço de hoje);
# - tirar: a marca desligada e o plano sem a liberação, se ele existe. A conta passa a seguir o plano: dias grátis,
#   pausa das buscas novas e aceite. Sem plano, a Prospecção sai da conta, como antes.
# A conta fica travada na leitura e na gravação: duas ações ao mesmo tempo não gravam uma por cima da outra.
module Autonomia::Prospecting::Liberacao
  AGENTE = Autonomia::PlanoDeAgente::PROSPECCAO

  module_function

  def mudar!(account, ligar)
    account.with_lock do
      ligar ? Autonomia::Prospecting::Config.enable_for!(account) : Autonomia::Prospecting::Config.disable_for!(account)
      espelhar_no_plano(account, ligar)
    end
    account
  end

  def espelhar_no_plano(account, ligar)
    plano = Autonomia::PlanoDeAgente.de(account, AGENTE)
    if plano
      plano.update!(liberado: ligar) unless plano.liberado? == ligar
    elsif ligar
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: AGENTE, origem: 'super_admin', liberado: true,
                                         gratis_desde: nil, preco: Autonomia::PrecosDosAgentes.de(AGENTE))
    end
  end
end
