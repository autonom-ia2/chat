# O AVISO À EQUIPE quando a conexão com o Aggilizador cai por causa NOSSA (#3736, decisão 8 da #3703). Antes, a
# corretora via "Pedir ajuda ao suporte" e era ela quem precisava avisar a gente de um defeito nosso.
#
# Causa nossa é a que o adapter classifica com `actor: 'autonomia'` (`autonomia-adapters`, `src/core/failure.ts`):
# integração desatualizada, pedido inválido, não suportado e configuração. A senha recusada e as vagas lotadas
# (`broker`) são da corretora, e portal fora ou sessão perdida (`nobody`) passam sozinhos: nenhuma das duas vira
# aviso. Falha sem classificação também não, porque não dá para afirmar de quem é.
#
# UM e-mail por queda: a marca fica em `metadata`, com o `fora_desde` da queda que ela avisou, e o healthcheck de
# 30 em 30 minutos encontra a mesma queda já avisada. Na volta a `ready`, a marca sai e vai um e-mail curto de
# "voltou". Roda no fim de `Sync#call` e não pode levantar: o contrato do Sync é nunca estourar para fora.
class Autonomia::Insurance::Connections::AvisoAoSuporte
  NOSSA = 'autonomia'.freeze

  # O mesmo endereço da equipe que o "Pedir ajuda" da tela de Canais usa (#3407, `dashboard_controller.rb`). Vazio
  # também quando a instalação não manda e-mail de aviso (a mesma régua do `AdministratorNotifications::BaseMailer`):
  # sem isso a marca ficava, a tela diria "a equipe já sabe", e o mailer descartaria o e-mail em silêncio.
  def self.destino
    return '' unless ::ApplicationMailer.new.smtp_config_set_or_development?

    ENV.fetch('WHATSAPP_CONNECTION_HELP_EMAIL', '').strip
  end

  def initialize(connection)
    @connection = connection
  end

  def call
    @connection.ready? ? voltou! : caiu!
  rescue StandardError => e
    Rails.logger.warn("[autonomia][insurance] aviso ao suporte falhou connection=#{@connection.id} #{e.class}")
    recarregar
    nil
  end

  private

  # Leitura sem lock primeiro, como em `Connection#forget_metadata!`: o caso comum, a cada healthcheck, é não ter
  # nada a avisar, e ele não pode custar um lock de linha. Dentro do lock, com a linha relida, a pergunta se repete:
  # duas sincronizações ao mesmo tempo (healthcheck e Conferir) mandariam dois e-mails da mesma queda.
  #
  # A marca e o enfileiramento vão na MESMA transação, própria (`requires_new`, para não se juntar à de quem chamou):
  # se a fila recusar o e-mail, a marca não fica, e a tela não diz "a equipe já sabe" de um aviso que não saiu. O
  # próximo healthcheck tenta de novo.
  def caiu!
    return unless a_avisar?
    return sem_destino('caiu') if destino.blank?

    @connection.with_lock(requires_new: true) do
      next unless a_avisar?

      aviso = { 'fora_desde' => @connection.fora_desde, 'causa' => @connection.last_failure['cause'].to_s,
                'avisado_em' => Time.current.iso8601 }
      @connection.update!(metadata: @connection.metadata.to_h.merge(::Autonomia::Insurance::Connection::SUPORTE_AVISADO => aviso))
      enviar(:caiu, aviso)
    end
  end

  # Sem endereço, a marca sai do mesmo jeito: ela é desta queda, que acabou.
  def voltou!
    return if @connection.suporte_avisado.blank?

    @connection.with_lock(requires_new: true) do
      # Relida dentro do lock: outra sincronização pode ter gravado (e avisado) uma queda nova desde a leitura.
      aviso = @connection.suporte_avisado
      next if aviso.blank? || !@connection.ready?

      @connection.update!(metadata: @connection.metadata.to_h.except(::Autonomia::Insurance::Connection::SUPORTE_AVISADO))
      destino.blank? ? sem_destino('voltou') : enviar(:voltou, aviso)
    end
  end

  # Fora do ar por causa nossa, e esta queda (o `fora_desde` dela) ainda não avisada.
  def a_avisar?
    ::Autonomia::Insurance::Connections::Sync::FORA.include?(@connection.status) && causa_nossa? &&
      @connection.fora_desde.present? && @connection.suporte_avisado.to_h['fora_desde'] != @connection.fora_desde
  end

  def causa_nossa?
    falha = @connection.last_failure
    falha.is_a?(Hash) && falha['actor'] == NOSSA
  end

  # Fora da requisição: `deliver_later` vai para a fila de e-mails. Leva a conta e não a conexão: a corretora pode
  # desconectar (apagar a conexão) antes de o e-mail sair, e ele não pode se perder por isso.
  def enviar(tipo, aviso)
    conta = @connection.account
    ::AdministratorNotifications::CotacaoConexaoMailer.with(account: conta).public_send(tipo, conta, aviso).deliver_later
  end

  # Sem endereço configurado não há a quem mandar. Não é erro da sincronização: fica o rastro no log, e a tela
  # continua com "Pedir ajuda ao suporte" (`equipe_avisada` falso).
  def sem_destino(tipo)
    Rails.logger.warn({ evento: 'insurance.connection.aviso_ao_suporte_sem_destino', tipo: tipo,
                        connection_id: @connection.id, account_id: @connection.account_id }.to_json)
  end

  def destino
    self.class.destino
  end

  # O rollback desfaz a marca no banco, não no objeto: quem chamou (a tela, pelo controller) serializa esta mesma
  # instância, e diria `equipe_avisada: true` de um e-mail que não saiu.
  def recarregar
    @connection.reload
  rescue StandardError
    nil
  end
end
