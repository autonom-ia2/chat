# Cuidar dos comentários (#3489): em quais comentários que ficaram com o dono ele pode mandar o privado do agente, e por que
# não nos outros. É a régua única do botão: o Painel a usa para dizer, comentário a comentário, se o botão aparece
# (`can_send_private`), e de novo na hora de pedir (Painel#mandar_privado!), porque a tela pode estar velha.
#
# Cabe quando o cuidado está ligado com o modo privado, a rede libera o privado, o comentário tem até 7 dias (a Meta não aceita
# mais) e o motivo de estar com o dono é um que o privado resolve: a IA não cuidou, não era o caso, era pergunta, o privado
# foi recusado, chegou antes de ligar. Não cabe na reclamação (vai para a equipe, com urgência), no que o dono já recebeu ou
# pode ter saído (confira no Direct antes de mandar outro) e no que já passou de 7 dias.
#
# Cada recusa é um código que a tela explica com o que fazer (SEND_PRIVATE.ERRORS, metaAdsComentariosIa.json).
class Crm::MetaAds::ComentariosIa::PrivadoDoDono
  # Os motivos (Painel, `kind`) em que o privado resolve.
  MOTIVOS = %w[unread skipped no_private kept not_caught waiting failed].freeze
  # Os motivos em que o privado já saiu, ou pode ter saído.
  JA_SAIU = %w[already_sent unsure].freeze
  ACAO_DO_PRIVADO = 'private_reply'.freeze

  def initialize(account:, cuidado:, fonte:)
    @account = account
    @cuidado = cuidado
    @fonte = fonte
    @na_rede = {}
  end

  def pode?(linha, motivo)
    recusa(linha, motivo).nil?
  end

  # nil quando cabe; senão o código do porquê.
  def recusa(linha, motivo)
    return 'not_on' unless @cuidado&.status == 'on'
    return 'no_private_mode' unless @cuidado.no_privado?
    return 'too_old' unless recente?(linha)
    return 'already_sent' if JA_SAIU.include?(motivo)
    return 'not_waiting' unless MOTIVOS.include?(motivo)

    'private_unavailable' unless liberado_na_rede?(linha[:network])
  end

  # O privado deste comentário já foi reservado ou mandado (toque duplo, outro dono, o próprio motor): outro não sai. A reserva
  # que ficou para trás (o worker caiu antes de chamar a Meta) não conta: o envio a apaga ao tentar.
  def em_andamento?(linha)
    Crm::MetaAdsCommentAction.where(account_id: @account.id, network: linha[:network], comment_id: linha[:id].to_s,
                                    action: ACAO_DO_PRIVADO).any? { |acao| !acao.abandoned? }
  end

  private

  def recente?(linha)
    linha[:momento].present? && linha[:momento] >= Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago
  end

  def liberado_na_rede?(network)
    return @na_rede[network] if @na_rede.key?(network)

    @na_rede[network] = Crm::MetaAds::ComentariosIa::Rede.privado_na_fonte?(@account, network, @fonte)
  end
end
