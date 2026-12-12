# A chave "Atender ligações pelo painel" da caixa WAHA (#3502, aba Ligações) e da caixa oficial com o WhatsApp Híbrido
# (#3748, a sessão auxiliar `hybrid-*`: Waha::Ligacoes::Caixa). Liga ou desliga `config.c2yCalls.enabled` na sessão do motor,
# mantendo o resto da configuração (como o WhatsappProxy::SessionUpdater): o motor guarda só as
# chaves que conhece e reinicia a sessão sozinho, sem QR. Só com a sessão conectada (WORKING); confere no motor depois
# de gravar e só então marca a caixa. Falhou: nada muda na caixa, e o WhatsApp dela segue como estava.
class Waha::Ligacoes::Chave
  FLAG = 'ligacoes_no_painel'.freeze
  WORKING = 'WORKING'.freeze
  LEITURA = 8
  # Cobre as duas leituras e a gravação no motor (até ~30 s com o motor lento).
  PRAZO_DA_TRAVA = 60
  TRAVA_DO_NUMERO = 'waha:ligacoes:dono_do_numero:%<conta>s:%<numero>s'.freeze

  Recusada = Class.new(StandardError)

  # O número desta caixa já atende ligações por outra caixa da conta (D3, Waha::Ligacoes::DonoDoNumero).
  class NumeroJaAtendido < StandardError
    attr_reader :caixa

    def initialize(caixa)
      @caixa = caixa
      super("number already answered by inbox #{caixa.id}")
    end
  end

  def initialize(inbox, motor: nil)
    @inbox = inbox
    @motor = motor || Waha::Ligacoes::Motor.new(inbox)
  end

  # A aba Ligações aparece na caixa WAHA (ou híbrida) da conta com a flag (a Orquestração liga conta a conta).
  def na_conta?
    @inbox.account.feature_enabled?(FLAG) && Waha::Ligacoes::Caixa.de_ligacao?(@inbox)
  end

  # Dá para ligar: além da flag, a conta fala com o motor da própria caixa (whatsapp_rich_native; sem ela, o painel usa
  # o motor padrão e o navegador não alcança o áudio) e esse motor anuncia as ligações. A sessão do Híbrido já vive no
  # motor padrão: lá a flag do motor próprio não se aplica.
  def disponivel?
    motivo.nil?
  end

  # Por que ainda não dá, para a aba dizer o quê e quem resolve: nil quando dá.
  def motivo
    return 'sem_flag' unless na_conta?

    do_hibrido = motivo_do_hibrido
    return do_hibrido if do_hibrido
    return 'conta_sem_motor_proprio' unless motor_proprio?
    return 'motor_sem_ligacoes' unless @motor.atende_ligacoes?

    nil
  end

  def ligada?
    Waha::Ligacoes::Caixa.ligada?(@inbox)
  end

  # `trocar` decide, com a outra caixa do mesmo número na mão, se ela larga as ligações para esta (D3: a tela avisa e
  # oferece a troca; quem não pode mudar a outra caixa não troca). Sem ele, o número de outra caixa é recusado.
  def mudar!(ligar, trocar: nil)
    raise Recusada, 'engine without calls' unless disponivel?

    sessao = client.get_session(@motor.sessao, timeout: LEITURA)
    raise Recusada, "session #{sessao['status']}" unless sessao['status'] == WORKING

    return desligar!(sessao) unless ligar

    numero = Waha::Ligacoes::DonoDoNumero.da_sessao(@inbox, sessao)
    com_o_numero(numero) do
      outra = dona_do_numero(numero, trocar)
      gravar_no_motor!(sessao, true)
      gravar!(true, numero)
      # Só depois de esta ligar: se o motor desta recusar, a outra segue atendendo.
      self.class.new(outra).largar! if outra
    end
  rescue Waha::Client::Error => e
    raise Recusada, e.class.name
  end

  # A troca de dono do número (D3): desliga no motor e, com o motor fora, desliga só no painel, que deixa de atender as
  # ligações desta caixa já (Status#tocou confere a chave). A sessão volta a ler a chave ao nascer de novo.
  def largar!
    mudar!(false)
  rescue Recusada => e
    Rails.logger.warn("[waha calls] caixa #{@inbox.id} largou as ligações sem o motor: #{e.message}")
    gravar!(false, nil)
  end

  private

  def gravar_no_motor!(sessao, ligar)
    config = sessao['config'].to_h.deep_dup.merge('c2yCalls' => { 'enabled' => ligar })
    # O motor reinicia a sessão para aplicar: a marca evita que a parada de 2 s vire "desconectado" e aviso de queda.
    Waha::ReinicioNosso.marcar!(@motor.sessao)
    client.update_session(@motor.sessao, config: config)
    conferir!(ligar)
  end

  def conferir!(ligar)
    gravado = client.get_session(@motor.sessao, timeout: LEITURA).dig('config', 'c2yCalls', 'enabled') == true
    raise Recusada, 'not saved in the engine' unless gravado == ligar
  end

  # Na caixa oficial, a sessão do Híbrido precisa estar conectada: o único passo que falta é dela.
  def motivo_do_hibrido
    conexao = Waha::Ligacoes::Caixa.conexao(@inbox)
    return if conexao.nil?
    return 'hibrido_pausado' if conexao.paused?

    'hibrido_desconectado' unless conexao.status == 'connected'
  end

  def desligar!(sessao)
    gravar_no_motor!(sessao, false)
    gravar!(false, nil)
  end

  # Duas caixas do mesmo número ligando ao mesmo tempo: uma de cada vez, para a segunda ver a primeira (D3).
  def com_o_numero(numero)
    return yield if numero.nil?

    trava = Redis::LockManager.new
    chave = format(TRAVA_DO_NUMERO, conta: @inbox.account_id, numero: numero)
    raise Recusada, 'number busy' unless trava.lock(chave, PRAZO_DA_TRAVA)

    begin
      yield
    ensure
      trava.unlock(chave)
    end
  end

  # A outra caixa que larga o número para esta, ou nil quando o número é só desta.
  def dona_do_numero(numero, trocar)
    outra = Waha::Ligacoes::DonoDoNumero.outra(@inbox, numero)
    return if outra.nil?
    raise NumeroJaAtendido, outra unless trocar&.call(outra)

    outra
  end

  def motor_proprio?
    Waha::Ligacoes::Caixa.hibrida?(@inbox) || @inbox.account.feature_enabled?(Waha::RichNative::FLAG)
  end

  def gravar!(ligar, numero)
    Waha::Ligacoes::Caixa.gravar!(@inbox) do |atributos|
      atributos = atributos.merge(Waha::Ligacoes::Caixa::CHAVE => ligar)
      ligar && numero ? atributos.merge(Waha::Ligacoes::DonoDoNumero::CHAVE => numero) : atributos.except(Waha::Ligacoes::DonoDoNumero::CHAVE)
    end
  end

  def client
    @motor.client
  end
end
