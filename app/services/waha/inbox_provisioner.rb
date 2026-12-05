module Waha
  # Orquestra, em poucas chamadas, tudo o que hoje é feito na mão: cria a caixa
  # (canal API igual ao padrão), cria a sessão no motor externo e liga o conector
  # de mensagens — deixando só o passo humano de ler o QR.
  #
  # Idempotente por conta e número (#2478): a conta que já tem caixa com o número recebe a mesma caixa de volta, e a
  # sessão sem caixa que é provadamente nossa e desta conta é reaproveitada em vez de travar a criação.
  class InboxProvisioner
    class Error < StandardError; end

    # `existing`: o número já tinha caixa pronta nesta conta (#3407 frente D); a tela leva a ela em vez de dizer que criou.
    Result = Struct.new(:inbox, :session, :app_id, :phone_numbers_app_id, :existing, keyword_init: true)

    # Celular ou fixo, do Brasil ou de outro país (#3407), conferido pela biblioteca de telefone do sistema. Fica de fora o que não é
    # número de uma pessoa ou empresa (0800, número de serviço) e o celular brasileiro antigo, sem o nono dígito.
    PHONE_TYPES = %i[mobile fixed_line fixed_or_mobile].freeze

    # Sessão parada no motor: depois de trocar os apps, precisa ligar para mostrar o QR.
    START_AGAIN_STATUSES = %w[STOPPED FAILED].freeze
    # Resposta do gateway na frente do motor: o motor não respondeu.
    NO_ANSWER_STATUSES = [502, 503, 504].freeze
    # Caixa gravada cujo lado remoto ainda não terminou. Sobra quando o desfazer não conseguiu apagá-la; o próximo
    # pedido termina o lado remoto dela em vez de responder com uma caixa sem sessão.
    PENDING_KEY = 'provisioning_pending'.freeze

    # Só os dígitos, com o código do país (o "+" da tela sai aqui).
    def self.valid_phone?(digits)
      digits = digits.to_s
      digits.present? && digits.delete('0-9').empty? && TelephoneNumber.valid?("+#{digits}", nil, PHONE_TYPES)
    end

    # `session_name`: refazer o lado remoto de uma caixa que já existe (#3407 E5) usa o nome de sessão gravado nela, como está, mesmo
    # que não seja um número (caixas migradas de antes).
    def initialize(account:, api_access_token:, phone: nil, session_name: nil, display_name: nil, ai_agent: false,
                   client: Waha::Client.new, config: Waha::Config, proxy_assigner: WhatsappProxy::Assigner.new)
      @account = account
      @rebuilding = session_name.present?
      @phone = @rebuilding ? session_name.to_s : normalize_phone(phone)
      @api_access_token = api_access_token.to_s
      @client = client
      @config = config
      @local = LocalInbox.new(account: account, phone: @phone, display_name: display_name.to_s.strip,
                              ai_agent: ActiveModel::Type::Boolean.new.cast(ai_agent), config: config)
      @proxy = ProxyReservation.new(proxy_assigner, @phone)
    end

    def perform
      validate_request!
      with_phone_lock do
        inbox = find_or_create_local_inbox
        existing = !pending?(inbox)
        if !existing
          provision_remote(inbox)
          finish!(inbox)
        elsif session_missing?
          # Caixa pronta (inclusive de antes de PENDING_KEY) cuja sessão não está no motor: refaz o lado remoto. Se falhar,
          # a caixa fica, porque já existia antes deste pedido.
          rebuild_remote(inbox)
        end
        result_for(inbox, existing: existing)
      end
    end

    # A tela de conexão (#3390): o lado remoto desta caixa, e só dela, quando a sessão não existe mais no motor. Com a sessão lá,
    # nada muda. Diz se refez.
    def rebuild!(inbox)
      refazer_sob_a_trava(inbox) do
        next false unless session_missing?

        rebuild_remote(inbox)
        true
      end
    end

    # A sessão sobrou de uma caixa que não existe mais (#3407 frente D): o lado remoto desta caixa toma o lugar dela. Quem confere
    # que é sobra é Waha::Conexoes::SessaoDaCaixa#sobra?; aqui, de novo sob a trava, `provision_remote` só aceita a sessão livre de
    # caixa viva.
    def reaproveitar!(inbox)
      refazer_sob_a_trava(inbox) { rebuild_remote(inbox) }
    end

    private

    # Vem de um toque na tela (#3407): quem chega com a caixa já sendo refeita não espera, porque cada espera prende uma das poucas
    # linhas do servidor web. O primeiro toque traz o QR Code para todos.
    def refazer_sob_a_trava(inbox)
      validate_request!
      raise Error, 'invalid_phone' unless inbox.channel.additional_attributes.to_h['session'] == @phone

      with_phone_lock(esperar: false) do
        raise Error, 'phone_in_another_account' if in_another_account?

        yield
      end
    end

    def validate_request!
      raise Error, 'integration_not_configured' unless @config.enabled?
      raise Error, 'invalid_phone' unless @rebuilding || self.class.valid_phone?(@phone)
      raise Error, 'account_token_missing' if @api_access_token.blank?
    end

    # Trava pelo número do começo ao fim, lado remoto incluído: o segundo clique (ou outra conta com o mesmo número)
    # espera o primeiro terminar e recebe a caixa pronta, ou cria do zero se o primeiro desfez tudo. Trava de sessão do
    # Postgres, na mesma conexão do pedido, para não segurar transação aberta durante as chamadas ao motor.
    def with_phone_lock(esperar: true)
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        key = connection.quote("waha_inbox:#{@phone}")
        if esperar
          connection.execute("SELECT pg_advisory_lock(hashtextextended(#{key}, 0))")
        else
          raise Error, 'rebuild_in_progress' unless connection.select_value("SELECT pg_try_advisory_lock(hashtextextended(#{key}, 0))")
        end
        begin
          yield
        ensure
          connection.select_value("SELECT pg_advisory_unlock(hashtextextended(#{key}, 0))")
        end
      end
    end

    def find_or_create_local_inbox
      existing = waha_channels.find_by(account_id: @account.id)&.inbox
      return existing if existing
      raise Error, 'phone_in_another_account' if in_another_account?

      ActiveRecord::Base.transaction { @local.create! }
    end

    def in_another_account?
      waha_channels.where.not(account_id: @account.id).exists?
    end

    # Só canais com caixa: canal solto não é dono do número.
    def waha_channels
      Channel::Api.joins(:inbox)
                  .where("channel_api.additional_attributes ->> 'provider' = 'waha'")
                  .where("channel_api.additional_attributes ->> 'session' = ?", @phone)
    end

    def pending?(inbox)
      inbox.channel.additional_attributes.to_h[PENDING_KEY].present?
    end

    def finish!(inbox)
      inbox.channel.update!(additional_attributes: inbox.channel.additional_attributes.to_h.except(PENDING_KEY))
    end

    def result_for(inbox, existing:)
      attrs = inbox.channel.additional_attributes.to_h
      Result.new(inbox: inbox, session: @phone, app_id: attrs['app_id'], phone_numbers_app_id: attrs['phone_numbers_app_id'],
                 existing: existing)
    end

    def rebuild_remote(inbox)
      @local.relinking(inbox.channel, @api_access_token) { provision_remote(inbox, keep_inbox: true) }
    end

    # A sessão já nasce com o IP próprio da Webshare (#1516). Sem IP disponível, nasce sem proxy em vez de travar.
    def provision_remote(inbox, keep_inbox: false)
      app_ids = inbox.channel.additional_attributes.to_h.values_at('app_id', 'phone_numbers_app_id')
      remote = existing_session
      NumeroEmUso.conferir!(@client.list_apps(@phone), phone: @phone, account: @account, inbox: inbox, config: @config) if remote

      @proxy.take
      setup_session(remote, SessionApps.for(inbox: inbox, account: @account, token: @api_access_token, config: @config))
      @proxy.confirm!
    rescue Error
      rollback(inbox, app_ids, keep_inbox)
      raise
    rescue StandardError => e
      rollback(inbox, app_ids, keep_inbox)
      log_failure(e)
      raise Error, error_code_for(e)
    end

    # O motor é compartilhado e tem sessões sem caixa de propósito (número pessoal, outro sistema). Só se reaproveita a
    # sessão provadamente nossa e desta conta, em qualquer estado; o resto é número em uso fora daqui.

    # Sessão nossa e desta conta que sobrou no motor sem caixa (nenhuma conta tem caixa com ela, conferido sob a trava).
    # `update_session` troca a config inteira e o conjunto de apps da sessão pelo informado (o mesmo contrato que
    # Waha::ExistingInboxMigrationExecutor confere depois da troca), então o conector antigo, que apontava para uma
    # caixa que não existe mais, sai junto. Sem IP novo, a sessão fica com o proxy que já tinha.
    def setup_session(remote, apps)
      ignore = GruposDaConta.ignore_da_sessao(@account, @config.session_ignore)
      config = { ignore: ignore, proxy: @proxy.proxy&.to_session_config || remote&.dig('config', 'proxy') }.compact
      return create_session(config, apps) unless remote

      @remote_state = :reused
      @client.update_session(@phone, config: config, apps: apps)
      @client.start_session(@phone) if START_AGAIN_STATUSES.include?(remote['status'])
    end

    # Um 500 também pode vir depois de criar a sessão, se a instalação do conector falhar. Nesse caso ela precisa
    # sair no rollback, assim como quando o motor não responde. Recusa com status 4xx não criou nada.
    def create_session(config, apps)
      @client.create_session(@phone, start: true, config: config, apps: apps)
      @remote_state = :created
    rescue Waha::Client::Error => e
      @remote_state = :created if no_answer?(e) || e.status == 500
      raise
    end

    def existing_session
      @client.get_session(@phone)
    rescue Waha::Client::NotFound
      nil
    end

    # Motor sem resposta aqui não vira 200 com uma caixa que pode estar sem sessão: a pessoa tenta de novo depois.
    def session_missing?
      existing_session.nil?
    rescue Waha::Client::Error => e
      log_failure(e)
      raise Error, error_code_for(e)
    end

    # Só apaga a sessão se esta tentativa a criou. Sessão reaproveitada fica; saem só os apps postos agora.
    def rollback(inbox, app_ids, keep_inbox)
      cleanup_inbox(inbox) unless keep_inbox
      app_ids.compact.each { |id| quietly { @client.delete_app(id) } } if @remote_state
      quietly { @client.delete_session(@phone) } if @remote_state == :created
      @proxy.undo!(session_removed: @remote_state == :created)
    end

    def error_code_for(error)
      engine_unreachable?(error) ? 'engine_unavailable' : 'remote_setup_failed'
    end

    # Resposta ilegível (InvalidResponse) não é motor fora do ar: o motor respondeu.
    def engine_unreachable?(error)
      Waha::Conexoes::Falha.motor_fora?(error)
    end

    def no_answer?(error)
      error.status.nil? || NO_ANSWER_STATUSES.include?(error.status)
    end

    # A mensagem do cliente traz método, rota, status e o começo da resposta do motor (o cliente já tira a credencial do
    # proxy enviado). O token da conta vai no corpo do pedido; se o motor o devolver, não chega a esta linha. O número
    # vai mascarado só nesta linha: o Assigner de proxy tem log próprio, com o número inteiro.
    def log_failure(error)
      masked = "***#{@phone.last(4)}"
      message = error.message.to_s.gsub(@api_access_token, '[FILTERED]').gsub(@phone, masked)
      Rails.logger.error("[Waha] provisioning failed account=#{@account.id} session=#{masked}: #{error.class}: #{message}")
    end

    def normalize_phone(phone)
      phone.to_s.gsub(/\D/, '')
    end

    # O lado remoto é desfeito em `rollback`, não no destroy do canal: ele apagaria a sessão mesmo quando ela foi
    # reaproveitada. A flag vai no objeto do canal que `inbox.destroy!` destrói (belongs_to dependent: :destroy).
    # Se a caixa não sai, ela fica com PENDING_KEY e o próximo pedido termina o lado remoto dela.
    def cleanup_inbox(inbox)
      inbox.channel.skip_waha_remote_cleanup = true
      inbox.destroy!
    rescue StandardError => e
      Rails.logger.error("[Waha] rollback kept inbox=#{inbox.id} account=#{@account.id}: #{e.class}")
    end

    # Desfazer é melhor esforço: uma limpeza que falha não impede as outras nem esconde o erro original.
    def quietly
      yield
    rescue StandardError
      nil
    end
  end
end
