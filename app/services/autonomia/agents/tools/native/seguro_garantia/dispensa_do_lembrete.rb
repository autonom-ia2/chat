# QUANDO O LEMBRETE DE VENCIMENTO NÃO CABE (#3991, `LembreteDeVencimento`): ninguém recebe nada, nem o cliente nem a equipe.
# - `sem_conversa`: a conversa foi apagada. Apagar é decisão da equipe (pode ser um pedido do cliente), e sem ela não se sabe a caixa
#   nem o contato;
# - `contato_recusou`: o cliente pediu para não receber mensagens, ou foi bloqueado;
# - `cotada_de_novo`: a mesma garantia foi cotada depois da emissão, com o mesmo número ou com o novo: ele já voltou para mudar ou
#   renovar;
# - `cancelada`: a Akad diz que a apólice foi cancelada (o cancelamento é pedido por e-mail à Akad, pela equipe).
module Autonomia::Agents::Tools::Native::SeguroGarantia::DispensaDoLembrete
  Akad = Autonomia::Seguradoras::Akad
  UmaPorProcesso = Autonomia::Agents::Tools::Native::SeguroGarantia::UmaPorProcesso
  # A situação da apólice na Akad: em homologação, "Em Vigência". A do cancelamento não está documentada; vale o começo da palavra.
  CANCELADA = 'cancel'.freeze
  VIGENTE = 'Em Vigência'.freeze

  module_function

  # -> o motivo, ou nil quando o lembrete cabe. O log leva só a emissão e o motivo, sem dado do cliente.
  def motivo(emissao)
    qual = motivo_de(emissao)
    Rails.logger.info("[autonomia][seguro_garantia] lembrete_dispensado emissao=#{emissao.id} motivo=#{qual}") if qual
    qual
  end

  def motivo_de(emissao)
    conversa = emissao.conversation
    return 'sem_conversa' if conversa.nil?
    return 'contato_recusou' if Contact.campaign_refusal_now(conversa.contact_id)
    return 'cotada_de_novo' if cotada_de_novo?(emissao)

    'cancelada' if cancelada?(emissao)
  end

  def cotada_de_novo?(emissao)
    depois = Autonomia::Agents::CotacaoDeGarantia.where(account_id: emissao.account_id).where('created_at > ?', emissao.tentada_em)
    return do_processo?(depois, emissao) if UmaPorProcesso.judicial?(emissao.cotacao)

    depois.exists?(["chave_da_garantia = :chave OR cotacao ->> 'chave_anterior' = :chave", { chave: emissao.chave_da_garantia }])
  end

  # Num processo, a chave é a mesma para outra ação ou para quem mais recebe (#4061): cotar essa não dispensa o lembrete desta.
  def do_processo?(depois, emissao)
    documento = Autonomia::Agents::Tools::Native::SeguroGarantia::ChavesDaGarantia.do_documento(emissao.chave_da_garantia)
    depois.exists?(["cotacao ->> 'chave_anterior' = ?", documento]) ||
      depois.where(chave_da_garantia: emissao.chave_da_garantia).any? { |cotacao| UmaPorProcesso.mesma?(cotacao, emissao.cotacao) }
  end

  # Sem acesso à Akad, ou com ela fora, a apólice vale como vigente: o lembrete só pergunta, e o cliente responde que cancelou.
  def cancelada?(emissao)
    acesso = emissao.cotacao&.agent&.acesso_da_seguradora
    return false unless acesso&.ok?

    situacao(emissao, acesso).downcase.start_with?(CANCELADA)
  rescue Akad::Erro => e
    Rails.logger.warn("[autonomia][seguro_garantia] lembrete_sem_situacao emissao=#{emissao.id} codigo=#{e.codigo}")
    false
  end

  # As outras situações fora de vigência ("baixada", "substituída") ainda não estão confirmadas com a Akad: ficam no log.
  def situacao(emissao, acesso)
    situacao = Akad::Cliente.do_acesso(acesso).apolice(emissao.certificado)&.dig('situacao').to_s
    Rails.logger.info("[autonomia][seguro_garantia] lembrete_situacao emissao=#{emissao.id} situacao=#{situacao}") unless situacao == VIGENTE
    situacao
  end
end
