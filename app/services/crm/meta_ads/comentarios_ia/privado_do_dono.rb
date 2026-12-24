# Cuidar dos comentários (#3489): em quais comentários que ficaram com o dono ele pode mandar o privado do agente, e por que
# não nos outros. É a régua única do botão: o Painel a usa para dizer, comentário a comentário, se o botão aparece
# (`can_send_private`) e de novo na hora de pedir (Painel#mandar_privado!), porque a tela pode estar velha; e o job
# (CuidarPeloDono) a usa de novo antes de mandar, com os mesmos guardas, porque entre o toque e o envio o comentário pode ter
# mudado. Nenhum guarda mora só num dos lados.
#
# Cabe quando o cuidado está ligado com o modo privado, a rede libera o privado, o comentário tem até 7 dias (a Meta não aceita
# mais) e o motivo de estar com o dono é um que o privado resolve: a IA não cuidou, não era o caso, era pergunta, o privado
# foi recusado, chegou antes de ligar. Não cabe na reclamação (vai para a equipe, com urgência), no que o dono já recebeu ou
# pode ter saído (confira no Direct antes de mandar outro), no que já passou de 7 dias, no que a equipe já respondeu, e no
# comentário que o motor (a IA) ainda está decidindo: mandar por cima dele é a pessoa receber dois privados.
#
# Cada recusa é um código que a tela explica com o que fazer (SEND_PRIVATE.ERRORS, metaAdsComentariosIa.json).
class Crm::MetaAds::ComentariosIa::PrivadoDoDono
  # Os motivos (Painel, `kind`) em que o privado resolve.
  MOTIVOS = %w[unread skipped no_private kept not_caught waiting failed material material_pending queue_off].freeze
  # #4009: o recado pessoal de quem é próximo do dono. Fora dos MOTIVOS: o privado leva o material da empresa, e quem responde é ele.
  PESSOA_PROXIMA = 'close_person'.freeze
  # Os motivos em que o privado já saiu, ou pode ter saído.
  JA_SAIU = %w[already_sent unsure].freeze
  ACAO_DO_PRIVADO = 'private_reply'.freeze
  # Quanto a IA tem para decidir um comentário que leu (a mesma espera do Painel, ESPERA_DA_IA): antes disso, sem nenhum
  # desfecho gravado, ela ainda pode estar trabalhando nele.
  ESPERA_DO_MOTOR = Crm::MetaAds::ComentariosIa::Painel::ESPERA_DA_IA
  # As linhas que não são desfecho do motor: a leitura, o assunto da pessoa próxima e a marca do pedido do dono.
  SEM_DESFECHO = [Crm::MetaAds::ComentariosIa::Registro::LIDO, Crm::MetaAds::ComentariosIa::Registro::ASSUNTO,
                  Crm::MetaAds::ComentariosIa::Registro::TENTOU_O_DONO].freeze

  # `fonte`: a tela do cuidado (Painel), que diz por qual caixa o Facebook manda. `inbox`: o job, que já tem a caixa do comentário.
  # `so_guardado` (#4059): a contagem da lista, que não vai à Meta perguntar se a Página pode mandar o privado.
  def initialize(account:, cuidado:, fonte: nil, inbox: nil, so_guardado: false)
    @account = account
    @cuidado = cuidado
    @fonte = fonte
    @inbox = inbox
    @so_guardado = so_guardado
    @na_rede = {}
    @acoes = {}
  end

  # As ações já gravadas nestes comentários, numa consulta só: o Painel as carrega antes de perguntar de cada um.
  def carregar(ids)
    novos = ids.map(&:to_s).uniq - @acoes.keys
    return if novos.empty?

    @acoes.merge!(novos.index_with { [] })
    Crm::MetaAdsCommentAction.where(account_id: @account.id, comment_id: novos).find_each { |acao| @acoes[acao.comment_id] << acao }
  end

  def pode?(linha, motivo)
    recusa(linha, motivo).nil?
  end

  # nil quando cabe; senão o código do porquê.
  def recusa(linha, motivo)
    do_cuidado || da_linha(linha, motivo)
  end

  # #4039: o privado sairia neste comentário, se o cuidado estivesse ligado e mandando no privado: a tela leva a ligar o que falta.
  def so_falta_o_cuidado?(linha, motivo)
    @cuidado.present? && da_linha(linha, motivo).nil?
  end

  # O motivo de estar com o dono, pelo que está gravado, para quem não tem a tela (o job). O Painel o conta com mais detalhe
  # (`older`, `paused`, `not_caught`), e todos esses são decididos aqui pelos outros guardas (prazo, cuidado ligado).
  def motivo_gravado(linha)
    da_ia = acoes_do(linha).select { |acao| acao.actor == 'ai' }.map(&:action)
    motivo = da_ia.filter_map { |acao| Crm::MetaAds::ComentariosIa::Painel::MOTIVO_DA_ACAO[acao] }.first
    return PESSOA_PROXIMA if recado_pessoal?(linha, motivo)

    motivo || (da_ia.include?(Crm::MetaAds::ComentariosIa::Registro::LIDO) ? 'skipped' : 'waiting')
  end

  # #4009: ficou com o dono (`kept_for_owner`) porque a IA leu um recado pessoal. A pergunta da empresa que ficou com ele não é.
  def recado_pessoal?(linha, motivo)
    return false unless motivo == 'no_private'

    assunto = acoes_do(linha).find { |acao| acao.action == Crm::MetaAds::ComentariosIa::Registro::ASSUNTO }
    assunto.present? && assunto.ai_decision != Crm::MetaAds::ComentariosIa::AssuntoPessoal::DA_EMPRESA
  end

  # A hora em que o último pedido do dono terminou, ou nil: a tela a compara com a que viu quando tocou.
  def tentou_em(linha)
    acoes_do(linha).select { |acao| acao.action == Crm::MetaAds::ComentariosIa::Registro::TENTOU_O_DONO }.map(&:at).max
  end

  private

  def do_cuidado
    return 'not_on' unless @cuidado&.status == 'on'

    'no_private_mode' unless @cuidado.no_privado?
  end

  def da_linha(linha, motivo)
    do_motivo(linha, motivo) || da_rede(linha) || da_fila(linha) || do_comentario(linha)
  end

  def do_motivo(linha, motivo)
    return 'too_old' unless recente?(linha)
    return 'already_sent' if JA_SAIU.include?(motivo)

    'not_waiting' unless MOTIVOS.include?(motivo)
  end

  def da_rede(linha)
    'private_unavailable' unless liberado_na_rede?(linha[:network])
  end

  # Quem espera a vez no limite por hora da Meta (#4010) já vai receber.
  def da_fila(linha)
    'ai_working' if acoes_do(linha).any? { |acao| acao.action == Crm::MetaAds::ComentariosIa::Registro::NA_FILA }
  end

  # O que já aconteceu no comentário, lido do banco. O privado já reservado ou mandado (toque duplo, outro dono, o próprio
  # motor) trava outro: ele é uma linha só por comentário, e a Meta pode ter entregado. A reserva que ficou para trás (o
  # worker caiu antes de chamar a Meta) não conta: o envio a apaga ao tentar.
  def do_comentario(linha)
    acoes = acoes_do(linha)
    return 'already_sent' if acoes.any? { |acao| acao.action == ACAO_DO_PRIVADO && !acao.abandoned? }
    return 'not_waiting' if acoes.any? { |acao| a_pessoa_agiu?(acao) }

    'ai_working' if motor_decidindo?(acoes)
  end

  # A equipe já respondeu, escondeu ou apagou pela plataforma, ou a IA já respondeu no comentário: não precisa mais do privado.
  def a_pessoa_agiu?(acao)
    (acao.actor == 'user' && Crm::MetaAdsCommentAction::BY_USER.include?(acao.action)) ||
      (acao.actor == 'ai' && acao.action == 'reply')
  end

  # A IA leu o comentário há pouco e ainda não gravou nenhum desfecho: ela pode estar escrevendo, ou a fila dela ainda não
  # terminou. Passada a espera, é um comentário que ela leu e deixou para o dono (`skipped`).
  def motor_decidindo?(acoes)
    da_ia = acoes.select { |acao| acao.actor == 'ai' }
    leitura = da_ia.find { |acao| acao.action == Crm::MetaAds::ComentariosIa::Registro::LIDO }
    leitura.present? && leitura.at > ESPERA_DO_MOTOR.ago && (da_ia.map(&:action) - SEM_DESFECHO).empty?
  end

  def acoes_do(linha)
    carregar([linha[:id]])
    @acoes[linha[:id].to_s]
  end

  def recente?(linha)
    linha[:momento].present? && linha[:momento] >= Crm::MetaAds::ComentariosIa::Cuidar::JANELA.ago
  end

  def liberado_na_rede?(network)
    return @na_rede[network] if @na_rede.key?(network)

    @na_rede[network] =
      if @fonte
        Crm::MetaAds::ComentariosIa::Rede.privado_na_fonte?(@account, network, @fonte, so_guardado: @so_guardado)
      else
        Crm::MetaAds::ComentariosIa::Rede.privado_liberado?(network, @inbox, so_guardado: @so_guardado)
      end
  end
end
