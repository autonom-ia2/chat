# A LIBERAÇÃO SEM COBRANÇA DO AGENTE DE COTAÇÃO (#3719 PR 3a, opção "Dois botões" do Rodrigo, 12/12). A marca da
# Cotação no super admin (`Insurance::Config::INTERNAL_ATTR_KEY`) deixou de ser o liga e desliga do módulo: virou a
# liberação, como a dos contratados (`Autonomia::ContratadosLiberados`). Ligar e tirar passam por aqui, do botão da
# conta e da aba "Agentes cobrados", e o plano espelha a escolha:
# - ligar: a marca e o plano liberado (o plano que não existe nasce liberado, origem `super_admin`, com o começo e o
#   preço de hoje);
# - tirar: a marca desligada e o plano sem a liberação, se ele existe. A conta passa a seguir o plano: dias grátis,
#   pausa e aceite. Quem precisa tirar a Cotação da conta na hora usa o bloqueio (`Insurance::Config.bloquear!`).
# A conta fica travada na leitura e na gravação: duas ações ao mesmo tempo não gravam uma por cima da outra.
module Autonomia::Insurance::Liberacao
  Gratis = Autonomia::Agents::Contratados::Gratis
  AGENTE = Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO

  module_function

  def mudar!(account, ligar)
    account.with_lock do
      ligar ? Autonomia::Insurance::Config.enable_for!(account) : Autonomia::Insurance::Config.disable_for!(account)
      espelhar_no_plano(account, ligar)
    end
    account
  end

  def espelhar_no_plano(account, ligar)
    plano = Autonomia::PlanoDeAgente.de(account, AGENTE)
    if plano
      plano.update!(liberado: ligar) unless plano.liberado? == ligar
    elsif ligar
      comeco = Gratis.inicio(account, AGENTE)
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: AGENTE, origem: 'super_admin', liberado: true,
                                         gratis_desde: comeco, preco: Gratis.preco_sem_plano(AGENTE, comeco))
    end
  end
end
