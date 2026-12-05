# A conferência das caixas WAHA a cada 10 minutos (#3326): um pedido só ao motor, com todas as sessões, e o registro de
# quem está conectado, caiu ou voltou (Waha::Conexao).
#
# Ninguém é confirmado fora, e nada é avisado, quando o problema é do servidor:
# - o motor não respondeu ou devolveu a lista vazia;
# - muitas caixas que estavam conectadas caíram juntas (reinício ou troca de versão: logo depois de ligar, o motor lista
#   como paradas as sessões que ainda não subiram).
# A trava dura mais duas conferências depois da última vez que isso foi visto. Quem continuar fora segue o caminho normal. Quem
# está fora há mais de uma hora não conta mais como reinício: para quem atende, é queda.
#
# Sessão que não está na lista do motor: nada, só a contagem no log. A faixa da lista mostra a caixa desconectada, e o botão da tela a
# refaz (#3390, #3407); o aviso a quem gerencia fica para quando soubermos quantas são.
class Waha::Conexoes::Conferencia
  CONECTADA = Waha::Conexoes::Reconexao::CONECTADA
  QUEDA_GERAL = 'waha:conexoes:queda_geral'.freeze
  # Um pouco menos que duas conferências, para o atraso da fila não somar uma terceira.
  SEGURA = 19.minutes
  MINIMO_DA_QUEDA_GERAL = 3
  LIMITE_DA_QUEDA_GERAL = 1.hour

  def initialize(client: Waha::Client.new)
    @client = client
  end

  def perform
    return if caixas.empty?
    return motor_sem_resposta! if sessoes.empty?

    na_lista = caixas.select { |inbox| sessoes.key?(sessao_da(inbox)) }
    segurar!('muitas caixas caíram juntas') if queda_geral?(na_lista)
    segurando = segurando?
    na_lista.each { |inbox| conferir(inbox, segurando) }
    Rails.logger.info("[waha][conferencia] caixas=#{caixas.size} na_lista=#{na_lista.size} " \
                      "conectadas=#{na_lista.count { |inbox| conectada?(inbox) }} segurando=#{segurando}")
  end

  private

  # Sem a caixa que ainda está sendo criada: ela nunca teve conexão a perder.
  def caixas
    @caixas ||= Inbox.where(channel: Channel::Api.where("additional_attributes ->> 'provider' = 'waha'"))
                     .includes(:channel, :account, :waha_conexao_aberta)
                     .reject { |inbox| inbox.channel.additional_attributes[Waha::InboxProvisioner::PENDING_KEY] }
  end

  def sessoes
    @sessoes ||= ler_sessoes
  end

  def ler_sessoes
    Array(@client.list_sessions(all: true)).index_by { |sessao| sessao['name'] }
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha][conferencia] motor sem resposta: #{e.class} status=#{e.status}")
    {}
  end

  def sessao_da(inbox)
    inbox.channel.additional_attributes['session']
  end

  def conectada?(inbox)
    sessoes[sessao_da(inbox)]['status'] == CONECTADA
  end

  # Entre as que estavam conectadas até há pouco, mais da metade está fora agora. Duas caixas na mesma sessão contam como uma.
  def queda_geral?(na_lista)
    estavam = na_lista.select { |inbox| conectada_ha_pouco?(inbox.waha_conexao_aberta) }.uniq { |inbox| sessao_da(inbox) }
    fora = estavam.reject { |inbox| conectada?(inbox) }
    fora.size >= MINIMO_DA_QUEDA_GERAL && fora.size * 2 > estavam.size
  end

  def conectada_ha_pouco?(conexao)
    return false if conexao&.conectada_em.nil? || conexao.confirmada_em

    conexao.caiu_em.nil? || conexao.caiu_em > LIMITE_DA_QUEDA_GERAL.ago
  end

  def segurar!(motivo)
    ::Redis::Alfred.setex(QUEDA_GERAL, Time.current.to_i, SEGURA.to_i)
    Rails.logger.error("[waha][conferencia] avisos segurados: #{motivo}")
  end

  def segurando?
    ::Redis::Alfred.get(QUEDA_GERAL).to_i > SEGURA.ago.to_i
  end

  # Sem resposta não dá para saber quem está fora: as falhas ainda não confirmadas recomeçam a contar. As de quem pediu para
  # reconectar ficam.
  def motor_sem_resposta!
    segurar!('motor sem resposta')
    # rubocop:disable Rails/SkipsModelValidations -- só uma coluna de data, em lote
    Waha::Conexao.abertas.where(confirmada_em: nil, reconectada_por_id: nil, conector_desligado_em: nil)
                 .where.not(conectada_em: nil).where.not(caiu_em: nil).update_all(caiu_em: nil, updated_at: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
  end

  # O erro de uma caixa não para as outras.
  def conferir(inbox, segurando)
    conexao = inbox.waha_conexao_aberta || Waha::Conexao.aberta_da(inbox)
    if conexao.conector_desligado_em
      resolver(inbox)
      # Conferido agora: a sessão está reiniciando com o conector ligado, e a próxima conferência fecha a linha.
      return if conexao.reload.conector_desligado_em.nil?

      conexao.fora!(segurar: segurando)
    elsif conectada?(inbox)
      Waha::Conexoes::NumeroTrocado.registrar!(inbox.id, sessoes[sessao_da(inbox)]['me'], sessao_da(inbox))
      conexao.conectada!
    else
      conexao.fora!(segurar: segurando)
    end
    Waha::Conexoes::Aviso.new(conexao).enviar_se_for_hora! unless segurando
  rescue StandardError => e
    Rails.logger.error("[waha][conferencia] falhou inbox=#{inbox.id}: #{e.class}")
  end

  # O conector só volta com o celular certo conectado. Motor ou painel sem resposta: fica para a próxima conferência.
  def resolver(inbox)
    Waha::Conexoes::Reconexao.new(inbox, client: @client).resolver!
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    Rails.logger.error("[waha][conferencia] conector continua desligado inbox=#{inbox.id}: #{e.class}")
  end
end
