# Cuidar dos comentários (#3489): o dono manda o privado do agente num comentário que a IA deixou com ele ("não cuidei",
# "não era o caso", "pergunta"…). É o mesmo envio do motor (Cuidar): a reserva da pessoa, a escrita, o caminho "só para quem
# segue" ou o privado direto, a conversa e a frase pública. Só não há a pergunta à IA: quem decide é o dono, olhando o
# comentário. Por isso é um filho do Cuidar, que reaproveita cada passo dele em vez de copiá-lo.
#
# O que a IA tinha registrado no comentário (`Esperando::COM_O_DONO`) é trocado pelo resultado de agora: o privado saiu (o
# comentário deixa o "Esperando você" e a conversa é a do privado), ou o motivo novo de não ter saído (recusa da Meta, a Meta
# não respondeu, a pessoa já tem um privado deste post). O motivo de antes não vale mais, e o Painel não mostra os dois.
#
# Os guardas são os da régua do botão (PrivadoDoDono), a mesma que o Painel usou para mostrá-lo: cuidado ligado com o modo
# privado, rede que libera o privado, até 7 dias, ninguém da equipe ter agido, nenhum envio em andamento e a IA não estar
# decidindo o comentário agora. A reserva do comentário (`ai_seen`) é a mesma: o comentário que a IA nunca leu (chegou com o
# cuidado pausado, antes de ligar, ou a fila dela não chegou nele) passa a ser do dono, e a IA não decide por cima. O envio em
# andamento em outro lugar (toque duplo, dois donos) não manda de novo: o privado é uma linha só por comentário.
#
# Só se solta o que este pedido reservou: a pessoa reservada por outro envio do mesmo comentário não é apagada por um erro daqui.
# E o pedido sempre deixa um desfecho visível (Registro::TENTOU_O_DONO, mais o que o envio gravar): sem isso o botão voltaria
# sem dizer nada.
class Crm::MetaAds::ComentariosIa::CuidarPeloDono < Crm::MetaAds::ComentariosIa::Cuidar
  # `care_id`: o cuidado da tela em que o dono tocou. O motor acha o cuidado pelo post; num post impulsionado pode haver o do
  # post e o do anúncio, e a mensagem que sai é a do cuidado que o dono estava vendo.
  def initialize(comentario, care_id: nil, **)
    super(comentario, **)
    @care_id = care_id
  end

  def call
    tentar
  rescue StandardError => e
    soltar_o_que_e_meu
    marcar_a_tentativa unless e.is_a?(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)
    raise
  end

  private

  def tentar
    recusa = recusa_do_dono
    return recusado(recusa) if recusa

    @reservou = @registro.reservar!(registrado)
    # Quem chegou à reserva no meio (a IA lendo o comentário agora) deixa de ser a vez do dono.
    recusa = recusa_do_dono unless @reservou
    return recusado(recusa) if recusa

    mandar_o_privado
    marcar_a_tentativa
  end

  # Os mesmos guardas do botão, sobre o que está gravado agora.
  def recusa_do_dono
    return 'not_on' if inbox.nil? || care.nil? || rede.nil? || !inbox.account.feature_enabled?(FLAG)

    regua = Crm::MetaAds::ComentariosIa::PrivadoDoDono.new(account: inbox.account, cuidado: care, inbox: inbox)
    linha = { id: @comentario.comment_id.to_s, network: @comentario.network, momento: @comentario.momento }
    regua.recusa(linha, regua.motivo_gravado(linha))
  end

  def recusado(recusa)
    Rails.logger.info("[comentarios_ia] privado do dono recusado motivo=#{recusa} #{ids}")
    marcar_a_tentativa
  end

  # A marca que falha não troca o erro de quem chamou, nem faz o pedido parecer falho depois de ter saído.
  def marcar_a_tentativa
    @registro.tentou_pelo_dono!(registrado)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: inbox&.account).capture_exception
  end

  def soltar_o_que_e_meu
    return if @agiu

    soltar_leitura if @reservou
    soltar_minha_pessoa
  end

  # A pessoa que só este pedido reservou (:nova). A que já estava reservada por outro envio do comentário não é dele.
  def soltar_minha_pessoa
    @registro.soltar_pessoa!(registrado) if @pessoa_nossa
  end

  def mandar_o_privado
    lido = rede.ler
    return sem_o_que_mandar('comentario_nao_lido') if lido.nil?

    @comentario = @comentario.lido(**lido)
    return sem_o_que_mandar('sem_quem_comentou') if sem_autor?

    reserva = @registro.reservar_pessoa_do_dono!(registrado)
    return trocar_o_motivo { ja_tem_privado } if reserva.nil?

    @pessoa_nossa = reserva == :nova
    enviar(textos_do_dono)
  end

  def sem_autor?
    da_conta? || @comentario.from_id.blank? || @comentario.post_id.blank?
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
  # estiver fora do ar, o dono já decidiu: vai o que ele escreveu no cuidado, e o motivo vai ao log, só com ids.
  def textos_do_dono
    return {} unless Crm::MetaAds::ComentariosIa::Escrita.ligada?(inbox.account)

    textos = textos_escritos('private')
    return textos unless textos.key?(:dono)

    Rails.logger.info("[comentarios_ia] privado do dono: o agente não soube escrever, vai o texto do dono #{ids}")
    {}
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro => e
    Rails.logger.warn("[comentarios_ia] privado do dono: o agente não escreveu (#{e.class.name}), vai o texto do dono #{ids}")
    {}
  end

  # Outro envio saindo ou já feito: não é falha, e nada é trocado. A recusa solta a pessoa (se foi este pedido que a reservou)
  # para o próximo comentário dela.
  def nao_saiu_do_dono(envio)
    return if envio.erro == Crm::MetaAds::ComentariosIa::Rede::JA_FEITO
    return trocar_o_motivo { para_voce('private_reply_unsure') } if envio.talvez_entregue

    soltar_minha_pessoa
    trocar_o_motivo { para_voce('private_reply_failed', recusa: { codigo: envio.codigo, subcodigo: envio.subcodigo }) }
  end

  # O comentário continua como estava: a leitura que este pedido reservou não fica sem decisão, e o motivo de antes (o dono já o
  # vê na tela) não ganha um segundo. O porquê vai ao log, só com ids; a tela sabe que o pedido acabou pela hora gravada.
  def sem_o_que_mandar(motivo)
    soltar_leitura if @reservou
    Rails.logger.info("[comentarios_ia] privado do dono sem o que mandar motivo=#{motivo} #{ids}")
  end

  # Antes de a Meta ser chamada, nada saiu: sai a linha do privado e, se foi este pedido que a reservou, a pessoa.
  def desfazer_o_privado
    @registro.soltar!(registrado, 'private_reply')
    soltar_minha_pessoa
    @agiu = false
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

  # Só o cuidado ligado da tela em que o dono tocou: pausado entre o toque e o envio, nada sai. Sem `care_id`, o do motor.
  def care
    return @care if defined?(@care)

    @care = @care_id ? Crm::MetaAdsCommentCare.on.find_by(id: @care_id, account_id: @comentario.account_id) : super
  end
end
