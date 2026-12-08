# A chave "Atender ligações pelo painel" da caixa WAHA (#3502, aba Ligações). Liga ou desliga `config.c2yCalls.enabled`
# na sessão do motor, mantendo o resto da configuração (como o WhatsappProxy::SessionUpdater): o motor guarda só as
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

  # A conta tem a flag (a Orquestração liga conta a conta) e o motor da caixa anuncia as ligações.
  def disponivel?
    @inbox.account.feature_enabled?(FLAG) && @inbox.channel.try(:waha_provider?) && @motor.atende_ligacoes?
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

  def gravar!(ligar)
    canal = @inbox.channel
    canal.update!(additional_attributes: canal.additional_attributes.to_h.merge(Waha::Ligacoes::Caixa::CHAVE => ligar))
  end

  def client
    @motor.client
  end
end
