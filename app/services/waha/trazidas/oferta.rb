# O que a tela de conexão oferece (#3326): se dá para trazer conversas nesta caixa agora, o período da queda ainda não trazido e
# como está a última vez. Nada aqui fala com o motor.
class Waha::Trazidas::Oferta
  # A caixa WAHA comum, com o dono do token do conector gravado (sem ele não há como saber que foi o conector).
  def self.caixa?(inbox)
    inbox.channel_type == 'Channel::Api' && inbox.channel.waha_provider?
  end

  def self.dono_id(inbox)
    inbox.channel.additional_attributes[Waha::RichNative::Inbound::OWNER_KEY].presence&.to_s
  end

  def initialize(inbox)
    @inbox = inbox
  end

  def json
    return { disponivel: false, recebe_grupos: false, queda: nil, trazida: nil } unless disponivel?

    queda = periodo.queda
    { disponivel: true, recebe_grupos: recebe_grupos?, queda: queda && { de: queda.inicio.to_i, ate: queda.fim.to_i },
      trazida: da_tela(Waha::Trazida.ultima_da(@inbox)) }
  end

  def disponivel?
    self.class.caixa?(@inbox) && liberada? && self.class.dono_id(@inbox).present? && motor_sabe? && conectada?
  end

  def recebe_grupos?
    Waha::GruposDaConta.ligada?(@inbox.account)
  end

  private

  def liberada?
    @inbox.channel.additional_attributes[Waha::Trazidas::LIBERADA] != false
  end

  def periodo
    @periodo ||= Waha::Trazidas::Periodo.new(@inbox)
  end

  def motor_sabe?
    motor = Waha::EngineCapabilities.engine_for(@inbox.channel.webhook_url)
    Waha::EngineCapabilities.signals(motor).include?(Waha::Trazidas::CAPACIDADE)
  end

  def conectada?
    conexao = Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)
    conexao.present? && conexao.conectada_em.present? && conexao.caiu_em.nil? && conexao.conector_desligado_em.nil?
  end

  def da_tela(trazida)
    return if trazida.nil?

    { situacao: trazida.situacao, de: trazida.periodo_inicio.to_i, ate: trazida.periodo_fim.to_i,
      chegou_em: trazida.chegou_em&.to_i, grupos: trazida.com_grupos, recente: recente?(trazida),
      **trazida.slice(:trazidas, :ja_existiam, :falharam, :sem_resposta, :sem_arquivo).symbolize_keys }
  end

  # O resultado ainda é notícia: terminou há pouco, e a caixa não caiu e voltou depois dele.
  def recente?(trazida)
    trazida.terminou_em.present? && trazida.terminou_em > [Waha::Trazidas::RESULTADO.ago, periodo.ultima_volta].compact.max
  end
end
