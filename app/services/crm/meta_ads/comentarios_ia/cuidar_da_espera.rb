# IA cuida dos comentários (#4010): a vez de quem esperava o limite de mensagens por hora da Meta (EsperaDoLimite). É o mesmo
# envio do motor (Cuidar): a escrita, o privado, a conversa e a frase pública. Só não pergunta de novo à IA o que fazer: a decisão
# é a do lugar na fila, e a leitura (`ai_seen`) e a pessoa continuam reservadas para este comentário.
#
# Entre entrar na fila e a vez dela, muita coisa muda. Os guardas valem como agora:
# - passaram os 7 dias: a Meta não aceita mais, e o dono vê o porquê (`private_reply_expired`);
# - a equipe já agiu no comentário, ele foi apagado ou o cuidado não existe mais: sai da fila, sem mandar;
# - cuidado pausado, chave desligada, Meta ou IA fora do ar: `call` devolve :depois, e a fila chama de novo;
# - a chamada à Meta já saiu numa vez anterior (o processo morreu no meio): nunca manda outra. Sem confirmação, o dono confere.
class Crm::MetaAds::ComentariosIa::CuidarDaEspera < Crm::MetaAds::ComentariosIa::Cuidar
  include Crm::MetaAds::ComentariosIa::TrocaOMotivo

  def initialize(lugar, **)
    super(lugar.comentario, **)
    @lugar = lugar
  end

  # :saiu (o comentário deixa a fila), :mandou (deixa a fila e a Meta aceitou), :limite (continua, a fila para) ou :depois.
  def call
    return venceu unless na_janela?
    return sem_mandar if dono_do_lugar.nil? || pessoa_agiu?
    return ja_chamou_a_meta if @registro.chamou_a_meta?(registrado)
    return :depois unless pode_agora?

    mandar_na_vez
  rescue Crm::MetaAds::ComentariosIa::Rede::Indisponivel, Crm::MetaAds::ComentariosIa::Classificador::Indisponivel
    :depois
  end

  private

  def mandar_na_vez
    lido = rede.ler
    return sem_mandar if lido.nil?

    @comentario = @comentario.lido(**lido)
    esquecer_o_motivo if @lugar.de_novo
    care.privado? && rede.privado_disponivel? ? privado(@lugar.decisao) : @registro.gravar!(registrado, FICA_COM_O_DONO)
    desfecho
  end

  def desfecho
    return :limite if @no_limite

    @mandou ? :mandou : :saiu
  end

  # A pessoa já está na vez: não volta para o fim da fila por haver mais gente nela.
  def esperar(_decisao)
    @no_limite = true
  end

  def na_conversa(...)
    @mandou = true
    super
    esquecer_a_espera if @lugar.de_novo
  end

  def venceu
    esquecer_o_motivo if @lugar.de_novo
    @registro.gravar!(registrado, Crm::MetaAds::ComentariosIa::Registro::VENCEU_NA_FILA)
    sem_mandar
  end

  def ja_chamou_a_meta
    para_voce('private_reply_unsure') unless privado_confirmado?
    :saiu
  end

  # A pessoa fica livre para outro comentário dela neste post.
  def sem_mandar
    @registro.soltar_pessoa_do_comentario!(@comentario)
    :saiu
  end

  def pode_agora?
    inbox.present? && rede.present? && care.present? && inbox.account.feature_enabled?(FLAG)
  end

  # O cuidado em que a pessoa entrou na fila, ligado ou não.
  def dono_do_lugar
    @dono_do_lugar ||= Crm::MetaAdsCommentCare.find_by(id: @lugar.care_id, account_id: @comentario.account_id)
  end

  def care
    dono_do_lugar if dono_do_lugar&.status == 'on'
  end

  def registrado
    self.class.registrado(@comentario, dono_do_lugar)
  end
end
