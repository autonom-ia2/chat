# IA cuida dos comentários (#4010): a vez de quem esperava o limite de mensagens por hora da Meta (EsperaDoLimite). É o mesmo
# envio do motor (Cuidar): a escrita, o privado, a conversa e a frase pública. Só não pergunta de novo à IA o que fazer: a decisão
# é a do lugar na fila, e a leitura (`ai_seen`) e a pessoa continuam reservadas para este comentário.
#
# Entre entrar na fila e a vez dela, muita coisa muda. Os guardas valem como agora:
# - a equipe já agiu no comentário, ele foi apagado ou o cuidado não existe mais: sai da fila, sem mandar;
# - a vez já teve desfecho e o processo morreu antes de ela sair da fila: só sai;
# - o privado já saiu, numa vez anterior (o processo morreu no meio) ou à mão, pela equipe: nunca manda outro. Sem confirmação, o
#   dono confere;
# - passaram os 7 dias: a Meta não aceita mais, e o dono vê o porquê (`private_reply_expired`);
# - quem pediu o material numa resposta (#4039) e saiu da fila sem receber não aparece no "Esperando você": a conversa dela abre;
# - quem comentou é próximo do dono (#4009) e o comentário é, ou virou, pessoal: fica com o dono, menos quando foi ele que pediu. O recado
#   não abre a conversa do pedido, nem se a pessoa tinha pedido antes;
# - o mesmo se ela está num envio para todos (#4039): o dono não decidiu por esta pessoa, e fica com ele, com o botão do cartão;
# - cuidado pausado ou chave desligada: espera o cuidado voltar. Meta ou IA fora do ar: a fila chama de novo daqui a pouco.
class Crm::MetaAds::ComentariosIa::CuidarDaEspera < Crm::MetaAds::ComentariosIa::Cuidar
  include Crm::MetaAds::ComentariosIa::PedidoDoDono

  def self.ligado?(care)
    care.status == 'on' && care.account.feature_enabled?(FLAG)
  end

  def initialize(lugar, **)
    super(lugar.comentario, **)
    @lugar = lugar
    @pedido = lugar.pedido
  end

  # :saiu (deixa a fila), :mandou (deixa a fila, e a Meta aceitou), :limite (continua, e a fila para), :parado ou :depois.
  def call
    return sem_mandar if nao_e_mais_dela?

    @lugar.de_novo ? trocando_o_motivo { na_vez } : na_vez
  rescue Crm::MetaAds::ComentariosIa::Rede::Indisponivel, Crm::MetaAds::ComentariosIa::Classificador::Indisponivel
    :depois
  end

  # A vez acabou: o que estava com o dono antes de o comentário entrar na fila deixa de valer. Quem chama é a VezNaFila, junto com a marca.
  def soltar_o_motivo_de_antes!
    @registro.soltar_motivos!(registrado, @motivos_de_antes) if @motivos_de_antes.present?
  end

  private

  def nao_e_mais_dela?
    care.nil? || inbox.nil? || pessoa_agiu?
  end

  def na_vez
    return sem_mandar if @registro.teve_desfecho_na_fila?(registrado)
    return :depois if @registro.chamando_a_meta?(registrado)
    return ja_chamou_a_meta if @registro.alguem_chamou_a_meta?(registrado)
    return venceu unless na_janela?

    self.class.ligado?(care) ? mandar_na_vez : :parado
  end

  # O motivo de antes e a conversa que ele abriu valem até a vez acabar: com o limite de novo, a próxima vez ainda os encontra.
  def trocando_o_motivo
    @motivos_de_antes = @registro.motivos_antes_da_espera(registrado)
    @conversa_do_dono = @registro.conversa_do_dono(registrado)
    yield
  end

  def mandar_na_vez
    # Outro envio desta caixa bateu no limite depois que este foi chamado: volta para a fila, sem gastar IA nem Meta.
    return :limite if Crm::MetaAds::ComentariosIa::EsperaDoLimite.fechada?(@comentario.inbox_id)
    return :depois if rede.nil?
    return sem_mandar unless ler_o_comentario && !da_conta?
    return deixar_com_o_dono if so_o_dono_decide?
    return sem_o_privado unless manda_no_privado?

    privado(@lugar.decisao)
    desfecho
  end

  def desfecho
    return :limite if @no_limite
    return :depois if @outro_envio

    @mandou ? :mandou : :saiu
  end

  def ler_o_comentario
    lido = rede&.ler
    lido && (@comentario = @comentario.lido(**lido))
  end

  def leu_o_comentario?
    ler_o_comentario.present?
  rescue Crm::MetaAds::ComentariosIa::Rede::Indisponivel
    false
  end

  # A mesma régua do envio na hora: o que o dono pediu não depende de o cuidado dizer para quem mandar (PrivadoDoDono).
  def manda_no_privado?
    (@lugar.de_novo ? care.no_privado? : care.privado?) && rede.privado_disponivel?
  end

  # O pedido do dono sai mesmo que a IA não saiba escrever, como no envio na hora (PedidoDoDono). Com a IA fora do ar, a pessoa
  # continua reservada para este comentário, que ainda está na fila.
  def textos_reservados(decisao)
    return textos_do_dono if @lugar.de_novo
    return {} unless Crm::MetaAds::ComentariosIa::Escrita.ligada?(inbox.account)

    textos_escritos(decisao).tap { |textos| soltar_a_pessoa if textos.key?(:dono) }
  end

  # Um erro nosso antes de a Meta ser chamada: volta depois, e a pessoa continua reservada.
  def desfazer_o_privado
    @registro.soltar!(registrado, 'private_reply')
    @agiu = false
  end

  # É a vez dela.
  def gente_na_frente?
    false
  end

  # O limite de novo: a pessoa já está na vez, e o lugar é o mesmo.
  def esperar(_decisao, limite: false)
    Crm::MetaAds::ComentariosIa::EsperaDoLimite.fechar!(@comentario.inbox_id) if limite
    @no_limite = true
  end

  # Outro envio deste comentário ainda está saindo: espera para ver no que deu, com a pessoa reservada.
  def outro_envio
    @outro_envio = !privado_confirmado?
  end

  def na_conversa(...)
    @mandou = true
    super
    esquecer_a_espera if @lugar.de_novo
  end

  # Quem é próximo do dono: o recado pessoal e, no envio para todos, qualquer comentário dela.
  def so_o_dono_decide?
    @lugar.para_todos ? quem_comentou.proxima? : recado_pessoal?
  end

  def deixar_com_o_dono
    @lugar.para_todos ? proxima_fica_com_o_dono : recado_fica_com_o_dono
  end

  def recado_pessoal?
    !@lugar.de_novo && conversa_pessoal?
  end

  # #4009: a pessoa editou o comentário, ou foi marcada como próxima, enquanto esperava. Os mesmos registros do envio na hora. O pedido que
  # veio com o lugar na fila (#4039) deixa de valer: a conversa não abre dizendo que ela pediu o material.
  def recado_fica_com_o_dono
    @pedido = nil
    decisao = decisao_da_conversa_pessoal
    decisao ? executar(decisao) : nao_cuidou('sem_certeza')
    sem_mandar
  end

  # O envio para todos não alcança quem é próximo do dono (Painel#so_no_cartao): marcada depois do toque, vale o mesmo.
  def proxima_fica_com_o_dono
    @registro.gravar!(registrado, FICA_COM_O_DONO, motivo: Crm::MetaAds::ComentariosIa::Registro::PROXIMA_NA_FILA)
    sem_mandar
  end

  # O dono desligou o privado enquanto a pessoa esperava: ela volta para ele, com esse motivo. A rede que deixou de liberar o privado não é
  # escolha dele: fica o motivo de sempre.
  def sem_o_privado
    @registro.gravar!(registrado, FICA_COM_O_DONO, motivo: (Crm::MetaAds::ComentariosIa::Registro::DESLIGADO_NA_FILA unless care.no_privado?),
                                                   conversation: (conversa_do_pedido if pedido_numa_resposta?))
    sem_mandar
  end

  # Sem conseguir ler o que a pessoa escreveu (apagado, login vencido), ou com um recado pessoal, fica só o motivo.
  def venceu
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::VENCEU_NA_FILA,
                      conversation: (conversa_do_pedido if ainda_e_pedido?))
    sem_mandar
  end

  def ainda_e_pedido?
    pedido_numa_resposta? && ler_o_comentario.present? && !recado_pessoal?
  rescue Crm::MetaAds::ComentariosIa::Rede::Indisponivel
    false
  end

  # A equipe recebe a conversa com o que a pessoa escreveu. Apagado o comentário, ou sem a Meta para ler (o login pode ter vencido, e
  # a espera não teria fim), fica só o motivo.
  def ja_chamou_a_meta
    return :saiu if privado_confirmado?

    leu_o_comentario? ? para_voce('private_reply_unsure') : @registro.gravar!(registrado, 'private_reply_unsure')
    :saiu
  end

  def sem_mandar
    soltar_a_pessoa
    :saiu
  end

  # A pessoa fica livre para outro comentário dela neste post, a não ser que um privado deste já tenha saído, ou possa ter saído.
  def soltar_a_pessoa
    @registro.soltar_pessoa_do_comentario!(@comentario) unless @registro.alguem_chamou_a_meta?(@comentario)
  end

  # O cuidado em que a pessoa entrou na fila, ligado ou não.
  def care
    @care ||= Crm::MetaAdsCommentCare.find_by(id: @lugar.care_id, account_id: @comentario.account_id)
  end
end
