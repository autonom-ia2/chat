# O que um pedido de escrita faz e que o desfazer não alcança, além das rotas de `Acoes::SEM_DESFAZER`.
# `Acoes#desfazivel?` pergunta aqui; cada regra mora na própria classe.
# Não é regra de domínio (o guarda do #932 proíbe arquivo `*sem_volta*` por domínio): só reúne as classes de regra.
module Autonomia::Guide::PeloQueFaz
  module_function

  # `conferencia` é a `Formatos::Conferencia` do pedido (nil sem dados).
  def sem_volta?(account, acao, dados, conferencia)
    # #3106: as regras leem o corpo como a plataforma o recebe (envelope aberto ou fechado pela conferência).
    # Lendo o corpo cru, `{automation_rule: {active: true}}` passava por desligado e ia ligado.
    dados = dados&.merge(corpo: conferencia.corpo)
    # O que cai num nó `x-sem-volta` do esquema (regra que manda mensagem).
    conferencia&.sem_volta? || pelas_regras?(account, acao, dados)
  end

  # #858: regra com Decisor que fica ligada. #2889: ajuste numa automação do motor novo ligada vale na hora.
  # #4143: ligar o lembrete da renovação, que passa a falar com os clientes sozinho.
  # #3106: trocar a credencial do canal da caixa, promover agente a administrador e ligar automação gravada que manda.
  def pelas_regras?(account, acao, dados)
    ::Autonomia::Guide::RegraComDecisor.new(account).fica_ligada?(acao, dados) ||
      ::Autonomia::Guide::MotorNovo.new(account).ajusta_ligada?(acao, dados) ||
      ::Autonomia::Guide::CredencialDaCaixa.troca?(acao, dados) ||
      ::Autonomia::Guide::SaiDaPlataforma.vira_administrador?(acao, dados) ||
      ::Autonomia::Guide::LigaComEnvio.liga?(account, acao, dados) ||
      ::Carteira::Renovacao::AvisoAoCliente.liga_pelo_guia?(acao, dados)
  end
end
