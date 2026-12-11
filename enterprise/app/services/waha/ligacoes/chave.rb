# A chave "Atender ligações pelo painel" da caixa WAHA (#3502, aba Ligações) e da caixa oficial com o WhatsApp Híbrido
# (#3748, a sessão auxiliar `hybrid-*`: Waha::Ligacoes::Caixa). Liga ou desliga `config.c2yCalls.enabled` na sessão do motor,
# mantendo o resto da configuração (como o WhatsappProxy::SessionUpdater): o motor guarda só as
# chaves que conhece e reinicia a sessão sozinho, sem QR. Só com a sessão conectada (WORKING); confere no motor depois
# de gravar e só então marca a caixa. Falhou: nada muda na caixa, e o WhatsApp dela segue como estava.
class Waha::Ligacoes::Chave
  FLAG = 'ligacoes_no_painel'.freeze
  WORKING = 'WORKING'.freeze
  LEITURA = 8

  Recusada = Class.new(StandardError)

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
    return 'conta_sem_motor_proprio' unless motor_proprio?
    return 'motor_sem_ligacoes' unless @motor.atende_ligacoes?

    nil
  end

  def ligada?
    Waha::Ligacoes::Caixa.ligada?(@inbox)
  end

  def mudar!(ligar)
    raise Recusada, 'engine without calls' unless disponivel?

    sessao = client.get_session(@motor.sessao, timeout: LEITURA)
    raise Recusada, "session #{sessao['status']}" unless sessao['status'] == WORKING

    config = sessao['config'].to_h.deep_dup.merge('c2yCalls' => { 'enabled' => ligar })
    client.update_session(@motor.sessao, config: config)
    conferir!(ligar)
    gravar!(ligar)
  rescue Waha::Client::Error => e
    raise Recusada, e.class.name
  end

  private

  def conferir!(ligar)
    gravado = client.get_session(@motor.sessao, timeout: LEITURA).dig('config', 'c2yCalls', 'enabled') == true
    raise Recusada, 'not saved in the engine' unless gravado == ligar
  end

  def motor_proprio?
    Waha::Ligacoes::Caixa.hibrida?(@inbox) || @inbox.account.feature_enabled?(Waha::RichNative::FLAG)
  end

  def gravar!(ligar)
    Waha::Ligacoes::Caixa.gravar!(@inbox) { |atributos| atributos.merge(Waha::Ligacoes::Caixa::CHAVE => ligar) }
  end

  def client
    @motor.client
  end
end
