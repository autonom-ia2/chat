# Os modelos da Meta do lembrete da renovação (#4143), só para o WhatsApp oficial: fora da conversa aberta, a Meta só deixa
# sair modelo aprovado. Os três (Whatsapp::Templates::Finalidades::RenovacaoAviso) são pedidos assim que a conta liga
# (Carteira::Renovacao::ModelosDoAvisoJob) e, se faltar, no próprio envio.
#
# Só com a autorização do custo (WhatsappTemplateConsent): `utility` sempre, e `marketing` se a Meta classificou todos os
# aprovados como propaganda, que custa mais. O texto de um momento serve para o outro: enquanto o do dia não é aprovado, sai
# um que já foi.
module Carteira::Renovacao::AvisoAoCliente::Modelos
  Aviso = Carteira::Renovacao::AvisoAoCliente
  Regras = Whatsapp::Templates::EnvioForaDaJanela::Regras
  FINALIDADE = 'renovacao_aviso'.freeze
  UTILIDADE = 'utility'.freeze
  PROPAGANDA = 'marketing'.freeze
  PRONTO = :pronto
  AUSENTE = 'ausente'.freeze
  # O que não muda sozinho: a Meta recusou, ou há outro modelo com o mesmo nome.
  SEM_VOLTA = %w[recusado desativado formato texto_diferente botoes_diferentes].freeze
  # O pedido que falhou é refeito por dentro, uma vez por dia (AvisosDaContaJob). O modelo que ainda assim não está na lista
  # da caixa depois disto não foi aceito.
  PRAZO_DO_PEDIDO = 2.days

  module_function

  # -> [momento do texto, resultado do Garantir] que pode sair agora para o contato, ou nil. `criar` só pede à Meta o do dia.
  def para(caixa, marco, contato)
    return unless WhatsappTemplateConsent.ativo?(caixa.account, UTILIDADE)

    [marco, *(Aviso::MARCOS.keys - [marco])].each do |momento|
      modelo = garantir(caixa, momento, criar: momento == marco)
      return [momento, modelo] if modelo[:status] == PRONTO && pode?(caixa.account, contato, modelo[:categoria])
    end
    nil
  end

  # O WhatsApp oficial com o custo autorizado.
  def pode_pedir?(caixa)
    Aviso.oficial?(caixa) && WhatsappTemplateConsent.ativo?(caixa.account, UTILIDADE)
  end

  # Autorizado, e algum dos três ainda não está na lista da caixa.
  def falta_pedir?(caixa)
    pode_pedir?(caixa) && lidos(caixa).any? { |modelo| modelo[:motivo] == AUSENTE }
  end

  def garantir(caixa, momento, criar:)
    Whatsapp::Templates::Garantir.call(inbox: caixa, finalidade: FINALIDADE, momento: momento, criar: criar)
  end

  # A marca da autorização que falta ligar nesta caixa, ou nil.
  def falta_autorizar(caixa)
    return unless caixa && Aviso.oficial?(caixa)
    return UTILIDADE unless pode_pedir?(caixa)

    PROPAGANDA if so_como_propaganda?(caixa)
  end

  # Todo aprovado custa como propaganda, e a conta não autorizou esse preço.
  def so_como_propaganda?(caixa)
    prontos = lidos(caixa).select { |modelo| modelo[:status] == PRONTO }
    prontos.any? && prontos.none? { |modelo| liberado?(caixa.account, modelo[:categoria]) }
  end

  # -> :prontos, :em_analise ou :recusados. Um aprovado basta: o texto dele serve para os três momentos.
  def situacao(caixa, config)
    modelos = lidos(caixa)
    return :prontos if modelos.any? { |modelo| modelo[:status] == PRONTO }

    modelos.all? { |modelo| sem_volta?(modelo, caixa.account, config) } ? :recusados : :em_analise
  end

  def lidos(caixa)
    Aviso::MARCOS.keys.map { |momento| garantir(caixa, momento, criar: false) }
  end

  def pode?(account, contato, categoria)
    liberado?(account, categoria) && Regras.impedimento_do_contato(contato, categoria).nil?
  end

  def liberado?(account, categoria)
    Regras.impedimento(account: account, categoria: categoria, sistema: true).nil?
  end

  def sem_volta?(modelo, account, config)
    return SEM_VOLTA.include?(modelo[:motivo]) unless modelo[:motivo] == AUSENTE

    pedido_em = [config.aviso_ligado_em, WhatsappTemplateConsent.ultima(account, UTILIDADE)&.created_at].compact.max
    pedido_em.present? && pedido_em < PRAZO_DO_PEDIDO.ago
  end
end
