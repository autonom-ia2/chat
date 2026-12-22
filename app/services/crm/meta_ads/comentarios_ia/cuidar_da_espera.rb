# IA cuida dos comentários (#4010): a vez de quem esperava o limite de mensagens por hora da Meta (EsperaDoLimite). É o mesmo
# envio do motor (Cuidar): a escrita, o privado, a conversa e a frase pública. Só não pergunta de novo à IA o que fazer: a decisão
# é a do lugar na fila, e a leitura (`ai_seen`) e a pessoa continuam reservadas para este comentário.
#
# Entre entrar na fila e a vez dela, muita coisa muda. Os guardas valem como agora:
# - a equipe já agiu no comentário, ele foi apagado ou o cuidado não existe mais: sai da fila, sem mandar;
# - a chamada à Meta já saiu numa vez anterior (o processo morreu no meio): nunca manda outra. Sem confirmação, o dono confere;
# - passaram os 7 dias: a Meta não aceita mais, e o dono vê o porquê (`private_reply_expired`);
# - cuidado pausado ou chave desligada: espera o cuidado voltar. Meta ou IA fora do ar: a fila chama de novo daqui a pouco.
class Crm::MetaAds::ComentariosIa::CuidarDaEspera < Crm::MetaAds::ComentariosIa::Cuidar
  include Crm::MetaAds::ComentariosIa::PedidoDoDono

  def self.ligado?(care)
    care.status == 'on' && care.account.feature_enabled?(FLAG)
  end

  def initialize(lugar, **)
    super(lugar.comentario, **)
    @lugar = lugar
  end

  # :saiu (deixa a fila), :mandou (deixa a fila, e a Meta aceitou), :limite (continua, e a fila para), :parado ou :depois.
  def call
    return sem_mandar if nao_e_mais_dela?
    return ja_chamou_a_meta if @registro.chamou_a_meta?(registrado)
    return venceu unless na_janela?

    self.class.ligado?(care) ? mandar_na_vez : :parado
  rescue Crm::MetaAds::ComentariosIa::Rede::Indisponivel, Crm::MetaAds::ComentariosIa::Classificador::Indisponivel
    :depois
  end

  private

  def nao_e_mais_dela?
    care.nil? || inbox.nil? || pessoa_agiu?
  end

  def mandar_na_vez
    return :depois if rede.nil?
    return sem_mandar unless ler_o_comentario

    esquecer_o_motivo if @lugar.de_novo
    return sem_o_privado unless care.privado? && rede.privado_disponivel?

    privado(@lugar.decisao)
    desfecho
  end

  def desfecho
    return :limite if @no_limite

    @mandou ? :mandou : :saiu
  end

  def ler_o_comentario
    lido = rede&.ler
    lido && (@comentario = @comentario.lido(**lido))
  end

  # O pedido do dono sai mesmo que a IA não saiba escrever, como no envio na hora (PedidoDoDono).
  def textos_reservados(...)
    @lugar.de_novo ? textos_do_dono : super
  end

  # O limite de novo: a pessoa já está na vez, e o lugar é o mesmo.
  def esperar(_decisao)
    @no_limite = true
  end

  def na_conversa(...)
    @mandou = true
    super
    esquecer_a_espera if @lugar.de_novo
  end

  # O dono desligou o privado enquanto a pessoa esperava.
  def sem_o_privado
    @registro.gravar!(registrado, FICA_COM_O_DONO)
    sem_mandar
  end

  def venceu
    esquecer_o_motivo if @lugar.de_novo
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::VENCEU_NA_FILA)
    sem_mandar
  end

  # A equipe recebe a conversa com o que a pessoa escreveu. Apagado o comentário, fica só o motivo.
  def ja_chamou_a_meta
    return :saiu if privado_confirmado?

    ler_o_comentario ? para_voce('private_reply_unsure') : @registro.gravar!(registrado, 'private_reply_unsure')
    :saiu
  end

  # A pessoa fica livre para outro comentário dela neste post.
  def sem_mandar
    @registro.soltar_pessoa_do_comentario!(@comentario)
    :saiu
  end

  # O cuidado em que a pessoa entrou na fila, ligado ou não.
  def care
    @care ||= Crm::MetaAdsCommentCare.find_by(id: @lugar.care_id, account_id: @comentario.account_id)
  end
end
