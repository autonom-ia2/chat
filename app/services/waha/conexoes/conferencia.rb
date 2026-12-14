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
# Sessão que não está na lista do motor (#3407): é caixa fora, como as outras. Quem já foi vista conectada ganha o aviso da queda, e o
# botão da tela refaz a sessão (#3390). Sessão não some sozinha em grupo: três ou mais sumindo juntas é o servidor (lista pela
# metade), seja qual for a proporção.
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

    segurar!('muitas caixas caíram juntas') if queda_geral?(caixas)
    segurando = segurando?
    conferir_todas(segurando)
    Rails.logger.info("[waha][conferencia] caixas=#{caixas.size} na_lista=#{caixas.count { |inbox| sessoes.key?(sessao_da(inbox)) }} " \
                      "conectadas=#{caixas.count { |inbox| conectada?(inbox) }} segurando=#{segurando}")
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
    sessoes[sessao_da(inbox)].to_h['status'] == CONECTADA
  end

  # Entre as que estavam conectadas até há pouco, mais da metade está fora agora. Duas caixas na mesma sessão contam como uma.
  def queda_geral?(todas)
    estavam = todas.select { |inbox| conectada_ha_pouco?(inbox.waha_conexao_aberta) }.uniq { |inbox| sessao_da(inbox) }
    fora = estavam.reject { |inbox| conectada?(inbox) }
    return true if fora.count { |inbox| !sessoes.key?(sessao_da(inbox)) } >= MINIMO_DA_QUEDA_GERAL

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

  def conferir_todas(segurando)
    caixas.each { |inbox| conferir(inbox, segurando) unless esperando_ip?(inbox) }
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
      Waha::Conexoes::EstadoDaSessao.com_login!(inbox.id)
      numero_trocado!(inbox)
      conexao.conectada!
    else
      conexao.fora!(segurar: segurando, desde: caiu_desde(inbox, conexao))
    end
    Waha::Conexoes::Aviso.new(conexao).enviar_se_for_hora! unless segurando
  rescue StandardError => e
    Rails.logger.error("[waha][conferencia] falhou inbox=#{inbox.id}: #{e.class}")
  end

  # #3451: a sessão parada de propósito, esperando o IP da Webshare (WhatsappProxy::Hold), não é queda nem recebe lembrete: a
  # tela diz que não há o que fazer no painel. A queda que já estava aberta fecha quando a sessão voltar. Só a STOPPED, a mesma
  # regra da tela (ConectorDaCaixa#preparing?): atribuição pendente com o celular desvinculado (SCAN_QR_CODE, FAILED) ou
  # sessão que sumiu do motor é queda de verdade, e só a pessoa resolve.
  def esperando_ip?(inbox)
    sessoes[sessao_da(inbox)].to_h['status'] == 'STOPPED' && WhatsappProxy::Hold.held?(sessao_da(inbox))
  end

  def numero_trocado!(inbox)
    Waha::Conexoes::NumeroTrocado.registrar!(inbox.id, sessoes[sessao_da(inbox)]['me'], sessao_da(inbox))
  end

  # A queda começa agora. A exceção é a sessão que sumiu do motor sem ninguém ver (as caixas de antes do #3407, que a
  # conferência pulava): caiu depois da última vez que foi vista conectada. Ela não volta sozinha, então a queda já sai
  # confirmada, com a data certa no aviso.
  def caiu_desde(inbox, conexao)
    antiga = conexao.conectada_em&.<(Waha::Conexao::DUAS_CONFERENCIAS.ago)
    antiga && !sessoes.key?(sessao_da(inbox)) ? conexao.conectada_em : Time.current
  end

  # O conector só volta com o celular certo conectado. Motor ou painel sem resposta: fica para a próxima conferência.
  def resolver(inbox)
    Waha::Conexoes::Reconexao.new(inbox, client: @client).resolver!
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    Rails.logger.error("[waha][conferencia] conector continua desligado inbox=#{inbox.id}: #{e.class}")
  end
end
