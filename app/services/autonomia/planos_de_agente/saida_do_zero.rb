# A INSTALAÇÃO SAIU DO PREÇO 0 (#3719, decisão do Rodrigo de 12/12: "(b) Só enquanto zerado").
#
# O preço 0 em `AUTONOMIA_PRECOS_DOS_AGENTES` quer dizer sem cobrança enquanto zerado: quem começa com ele grava o plano
# com preço 0, e `Contratados::Gratis` lê esse plano como liberado. Quando a configuração é salva com o preço de um
# agente saindo do 0 (antes 0, agora maior que 0), os planos daquele agente com preço 0 recebem:
# - o preço e os dias grátis da instalação de agora (se o super admin pôs R$ 297, é R$ 297, não o padrão do código);
# - `gratis_desde` = agora: os dias grátis contam da saída do 0, e ninguém está grátis num dia e pausado no outro sem
#   aviso. A faixa e o aceite seguem como em qualquer conta nos dias grátis. Com 0 dias na instalação: grátis até a
#   meia-noite e pausa no dia seguinte ("No dia seguinte").
#
# É A ÚNICA EXCEÇÃO à imutabilidade do plano (`Autonomia::PlanoDeAgente`): o `update_all` não passa por
# `gravados_nao_mudam`, nem pela regra de `gratis_desde` só ir de nulo para uma data. Só este serviço pode, e só em
# plano com preço 0. Plano com preço maior que 0 não muda.
#
# O plano liberado pelo super admin também recebe o preço: liberado, ele segue sem cobrança; se a liberação for
# desligada depois, vale o preço da instalação, não o 0 de quando foi gravado.
#
# Roda no `after_save` da configuração (`Autonomia::PrecosDosAgentesNaConfig`), na mesma transação do save. Nenhuma
# leitura grava: `Gratis` só lê. Agente cujo preço não saiu do 0 neste save não é tocado. Quem mudar a configuração
# direto no banco pula este passo; o SQL equivalente está em docs/runbooks/cobranca-dos-agentes.md. Corrida estreita,
# aceita: uma contratação no mesmo instante do save pode ler o 0 ainda em cache e gravar o plano depois da troca; a
# prévia do runbook a encontra.
module Autonomia::PlanosDeAgente::SaidaDoZero
  module_function

  # `antes` e `depois`: o valor da configuração antes e depois do save (Hash ou JSON em texto).
  # -> { agente => quantos planos mudaram } dos agentes que saíram do 0 neste save.
  def aplicar(antes:, depois:, agora: Time.current)
    saindo(antes: antes, depois: depois).to_h do |agente, novo|
      [agente, Autonomia::PlanoDeAgente.where(agente: agente, preco_mensal_centavos: 0).update_all( # rubocop:disable Rails/SkipsModelValidations
        preco_mensal_centavos: novo.preco_mensal_centavos, dias_gratis: novo.dias_gratis, gratis_desde: agora, updated_at: agora
      )]
    end
  end

  # A prévia do que `aplicar` faria, sem gravar (a página "Preços dos agentes" a mostra antes de salvar).
  # -> { agente => { preco: o Preco novo, planos: quantos planos com preço 0 passam a ter o preço novo, liberados:
  # quantos deles estão liberados pelo super admin e seguem sem cobrança enquanto liberados } }.
  def previa(antes:, depois:)
    saindo(antes: antes, depois: depois).to_h do |agente, novo|
      zerados = Autonomia::PlanoDeAgente.where(agente: agente, preco_mensal_centavos: 0)
      [agente, { preco: novo, planos: zerados.count, liberados: zerados.where(liberado: true).count }]
    end
  end

  # -> [[agente, Preco novo]] dos agentes cujo preço sai do 0 (antes 0, depois maior que 0). A mesma regra para
  # `aplicar` e `previa`. Com o `antes` ilegível (JSON quebrado), não há como saber se o agente estava no 0: conta como
  # saindo quem ainda tem plano com preço 0, senão esses planos ficariam sem cobrança para sempre.
  def saindo(antes:, depois:)
    antes = ler(antes)
    depois = ler(depois)
    return [] if depois.nil?

    Autonomia::PlanoDeAgente.agentes.filter_map do |agente|
      novo = Autonomia::PrecosDosAgentes.de(agente, depois)
      [agente, novo] if novo.preco_mensal_centavos.positive? && estava_no_zero?(agente, antes)
    end
  end

  def estava_no_zero?(agente, antes)
    return Autonomia::PlanoDeAgente.exists?(agente: agente, preco_mensal_centavos: 0) if antes.nil?

    Autonomia::PrecosDosAgentes.de(agente, antes).preco_mensal_centavos.zero?
  end

  # JSON quebrado: `nil`. No `depois`, nada muda (o save segue; quem lê cai nos padrões); no `antes`, ver `saindo`.
  def ler(bruto)
    Autonomia::PrecosDosAgentes.ler(bruto)
  rescue JSON::ParserError
    nil
  end
end
