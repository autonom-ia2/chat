# O QUE AS FERRAMENTAS DEPOIS DA COTAÇÃO LEEM da última cotação de auto (#3273, T13): `simular_seguro_auto` e
# `escolher_plano_seguro_auto` (e, no T14, a proposta) trabalham sobre a última `CotacaoDeAuto` DESTE agente na conversa
# e recusam do mesmo jeito quando ela não serve. Incluído na instância de cada ferramenta (usa `delivery`, `agent` e o
# `recusar` do `Native::Base`).
#
# RECUSA POR CÓDIGO LITERAL, uma chamada por motivo, cada uma no seu método (T10 correção 2; o id da saída é
# `leitura_da_cotacao_auto.rb#<método>#1`): sem cotação (`sem_cotacao_auto`; sem conversa, como no Testar, também não há
# cotação), cotação vencida (`cotacao_auto_vencida`: o preço não vale mais) e chave de plano que a cotação não tem
# (`plano_auto_inexistente`, com as chaves que existem). A ordem é de cada ferramenta.
#
# O texto ao modelo nunca leva dado pessoal nem comissão: só chaves de plano, nomes de campo e o resumo do plano
# (`PlanosDoAuto.resumo_do_plano`). A falha da Justos passa por `FalhasDoAuto`, com o 4xx de fora da cotação como
# indisponível (`FalhasDoAuto.fora_da_cotacao`, contrato T12).
module Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  TEXTO_SEM_COTACAO = 'Esta conversa ainda não tem cotação de seguro auto. Cote primeiro com `cotar_seguro_auto`.'.freeze
  TEXTO_VENCIDA = 'A cotação desta conversa passou da validade da Justos e o preço dela não vale mais. Cote de novo com ' \
                  '`cotar_seguro_auto`, com `manter_plano` se o cliente já escolheu um plano, e só então siga.'.freeze
  TEXTO_DO_PLANO = 'A última cotação desta conversa não tem esse plano. Chame de novo com uma das chaves de `planos`.'.freeze

  private

  def conversa
    delivery.try(:conversation)
  end

  # nil sem conversa.
  def ultima_cotacao_auto
    return if conversa.nil?

    @ultima_cotacao_auto ||= Autonomia::Agents::CotacaoDeAuto.ultima_da_conversa(conversa.id, agent.id)
  end

  def recusa_sem_cotacao_auto
    recusar('sem_cotacao_auto', TEXTO_SEM_COTACAO)
  end

  def recusa_da_cotacao_vencida
    recusar('cotacao_auto_vencida', TEXTO_VENCIDA)
  end

  # `campo`: o parâmetro que trouxe a chave (`plano_base`, `plano`).
  def recusa_do_plano_inexistente(cotacao, campo)
    texto = JSON.generate({ instrucao: TEXTO_DO_PLANO, faltando: [campo], planos: Array(cotacao.planos).pluck('chave') })
    recusar('plano_auto_inexistente', texto, faltando: [campo])
  end

  # O que o modelo lê de um plano (`extra`: o que cada ferramenta soma), com a cobertura sem rótulo rastreada (contrato T9).
  def json_do_plano(cotacao, plano, extra = {})
    SeguroAuto::ResumoDaCotacaoAuto.rastrear_plano(cotacao, plano)
    JSON.generate(SeguroAuto::PlanosDoAuto.resumo_do_plano(plano, cotacao.opcoes).merge(extra))
  end

  def falhou(erro)
    SeguroAuto::FalhasDoAuto.tratar(SeguroAuto::FalhasDoAuto.fora_da_cotacao(erro), acao: self.class.slug, agent: agent,
                                                                                    conversation: conversa)
  end

  # R-P13: o cliente do acesso gravado do agente, com a conta para guardar o Bearer.
  def cliente
    @cliente ||= Autonomia::Seguradoras::Justos::Cliente.do_acesso(agent.acesso_da_seguradora)
  end
end
