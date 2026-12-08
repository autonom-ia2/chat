# Cuidar dos comentários (#3489): o dono manda o privado do agente num comentário que a IA deixou com ele ("não cuidei",
# "não era o caso", "pergunta"…). É o mesmo envio do motor (Cuidar): a reserva da pessoa, a escrita, o caminho "só para quem
# segue" ou o privado direto, a conversa e a frase pública. Só não há a pergunta à IA: quem decide é o dono, olhando o
# comentário. Por isso é um filho do Cuidar, que reaproveita cada passo dele em vez de copiá-lo.
#
# O que a IA tinha registrado no comentário (`Esperando::COM_O_DONO`) é trocado pelo resultado de agora: o privado saiu (o
# comentário deixa o "Esperando você" e a conversa é a do privado), ou o motivo novo de não ter saído (recusa da Meta, a Meta
# não respondeu, a pessoa já tem um privado deste post). O motivo de antes não vale mais, e o Painel não mostra os dois.
#
# Os guardas são os do motor: cuidado ligado com o modo privado, rede que libera o privado, até 7 dias, a pessoa da
# equipe ainda não ter agido no comentário. A reserva do comentário (`ai_seen`) é a mesma: o comentário que a IA nunca leu (chegou
# com o cuidado pausado, antes de ligar, ou a fila dela não chegou nele) passa a ser do dono, e a IA não decide por cima.
# O envio em andamento em outro lugar (toque duplo, dois donos) não manda de novo: o privado é uma linha só por comentário.
class Crm::MetaAds::ComentariosIa::CuidarPeloDono < Crm::MetaAds::ComentariosIa::Cuidar
  # `care_id`: o cuidado da tela em que o dono tocou. O motor acha o cuidado pelo post; num post impulsionado pode haver o do
  # post e o do anúncio, e a mensagem que sai é a do cuidado que o dono estava vendo.
  def initialize(comentario, care_id: nil, **)
    super(comentario, **)
    @care_id = care_id
  end

  def call
    return unless dono_pode_mandar?

    @reservou = @registro.reservar!(registrado)
    mandar_o_privado
  rescue StandardError
    soltar_leitura if @reservou && !@agiu
    @registro.soltar_pessoa_do_comentario!(registrado) unless @agiu
    raise
  end

  private

  def dono_pode_mandar?
    return false if inbox.nil? || care.nil? || rede.nil? || !care.no_privado? || !rede.privado_disponivel?
    return false unless inbox.account.feature_enabled?(FLAG)

    na_janela? && !pessoa_agiu?
  end

  def mandar_o_privado
    lido = rede.ler
    return sem_o_que_mandar { descartar } if lido.nil?

    @comentario = @comentario.lido(**lido)
    return sem_o_que_mandar { nao_cuidou('sem_quem_comentou') } if da_conta? || @comentario.from_id.blank? || @comentario.post_id.blank?
    return trocar_o_motivo { ja_tem_privado } unless @registro.reservar_pessoa!(registrado)

    enviar(textos_do_dono)
  end

  def enviar(textos)
    inicio = Time.current
    envio = mandar(textos[:privado])
    return nao_saiu_do_dono(envio) unless envio.ok

    @registro.soltar_com_o_dono!(registrado)
    na_conversa(envio.conversation, inicio)
    esquecer_a_espera
    responder('private', textos[:publico])
  end

  # O "esperando você" do perfil em Seus posts é guardado (SeusPosts::Leitura): o comentário que acabou de ser cuidado não
  # pode voltar a ele. O privado já saiu: uma falha aqui vai para o rastreador e não impede a frase pública.
  def esquecer_a_espera
    SeusPosts::Leitura.esquecer_esperando(inbox.account, inbox.channel)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox.account).capture_exception
  end

  # Com a escrita ligada, a IA escreve a mensagem e a frase deste comentário, como no motor. Se ela não souber o que dizer ou
  # estiver fora do ar, o dono já decidiu: vai o que ele escreveu no cuidado.
  def textos_do_dono
    return {} unless Crm::MetaAds::ComentariosIa::Escrita.ligada?(inbox.account)

    textos = textos_escritos('private')
    textos.key?(:dono) ? {} : textos
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro
    {}
  end

  # Outro envio saindo ou já feito: não é falha, e nada é trocado. A recusa solta a pessoa para o próximo comentário dela.
  def nao_saiu_do_dono(envio)
    return if envio.erro == Crm::MetaAds::ComentariosIa::Rede::JA_FEITO
    return trocar_o_motivo { para_voce('private_reply_unsure') } if envio.talvez_entregue

    @registro.soltar_pessoa!(registrado)
    trocar_o_motivo { para_voce('private_reply_failed', recusa: { codigo: envio.codigo, subcodigo: envio.subcodigo }) }
  end

  # O comentário continua como estava: a leitura que este toque reservou não fica sem decisão, e o motivo de antes (o dono já o
  # vê na tela) não ganha um segundo.
  def sem_o_que_mandar
    soltar_leitura if @reservou
    Rails.logger.info("[comentarios_ia] privado do dono sem o que mandar #{ids}")
  end

  def trocar_o_motivo
    @conversa_do_dono = @registro.conversa_do_dono(registrado)
    @registro.soltar_com_o_dono!(registrado)
    yield
  end

  # A conversa "para você" que o motivo de antes já abriu serve ao de agora: cada toque em "Tentar de novo" não abre outra,
  # atribuída e notificada para alguém da equipe.
  def para_voce(motivo, recusa: {})
    codigos = recusa.compact
    opcoes = { conversation: @conversa_do_dono || @conversa.para_voce!(@comentario, care, motivo) }.merge(codigos.empty? ? {} : { recusa: codigos })
    @registro.gravar!(registrado, motivo, **opcoes)
  end

  def care
    @care ||= (@care_id && Crm::MetaAdsCommentCare.find_by(id: @care_id, account_id: @comentario.account_id)) || super
  end
end
