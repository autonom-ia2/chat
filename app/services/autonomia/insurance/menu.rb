# A PÍLULA DO ITEM "COTAÇÃO" NO MENU (#3719 PR 4, decisão 8). Acompanha a situação do Agente de Cotação na conta, com a
# mesma regra da faixa da página (`Contratados::Gratis.estado`), para o menu e a página nunca dizerem coisas diferentes:
#
#   - OFERTA      a oferta aparece (`Config.oferta?`): "7 dias grátis" (os dias da página Preços dos agentes)
#   - GRATIS      nos dias grátis, sem o OK: "4 dias grátis" (os que faltam, como "Faltam 4 dias grátis" da faixa).
#                 Também com o plano começado e sem o agente: os dias estão guardados e ainda não contam.
#   - ULTIMO_DIA  hoje é o último dia grátis, sem o OK (âmbar)
#   - PAUSA       o agente está em pausa pelo plano, ou a Cotação foi suspensa pelo super admin (âmbar)
#   - nil         sem pílula: deu o OK, está pagando, liberado, ou de antes da oferta (marca sem plano)
#
# -> { 'pilula' => situação, 'dias' => número ou nil }, ou nil. Só lê o plano quando a página abre ou a oferta aparece:
# a conta sem Cotação não paga consulta a mais no payload. Quem vê o item é o menu que decide (quem administra, ou a
# função com a Cotação); a oferta só chega a quem administra (`cotacaoAbre`).
module Autonomia::Insurance::Menu
  OFERTA = 'oferta'.freeze
  GRATIS = 'gratis'.freeze
  ULTIMO_DIA = 'ultimo_dia'.freeze
  PAUSA = 'pausa'.freeze

  CONFIG = Autonomia::Insurance::Config
  GRATIS_DO_PLANO = Autonomia::Agents::Contratados::Gratis

  module_function

  def para(account, agora: Time.current)
    return if account.blank? || !CONFIG.master_enabled?
    return pilula(OFERTA, Autonomia::PrecosDosAgentes.de(CONFIG::AGENTE).dias_gratis) if CONFIG.oferta?(account)

    do_plano(account, CONFIG.plano(account), agora)
  end

  def do_plano(account, plano, agora)
    # A suspensão vale também na Cotação de antes da oferta (marca sem plano): o agente não atende.
    return pilula(PAUSA) if CONFIG.bloqueada?(account) && (plano || CONFIG.account_enabled?(account))
    return if plano.nil?

    do_estado(GRATIS_DO_PLANO.estado(account, CONFIG::AGENTE, agora: agora, plano: plano))
  end

  def do_estado(estado)
    return pilula(PAUSA) if estado.situacao == GRATIS_DO_PLANO::PAUSADO
    return unless estado.situacao == GRATIS_DO_PLANO::GRATIS && estado.aceite.nil?
    return dias_guardados(estado.dias_restantes) if estado.ultimo_dia_gratis.nil?

    estado.dias_restantes.zero? ? pilula(ULTIMO_DIA) : pilula(GRATIS, estado.dias_restantes)
  end

  # Sem o agente, os dias estão guardados (ainda não há último dia): zero dias guardados não têm o que mostrar.
  def dias_guardados(dias)
    pilula(GRATIS, dias) if dias.positive?
  end

  def pilula(situacao, dias = nil)
    { 'pilula' => situacao, 'dias' => dias }
  end
end
