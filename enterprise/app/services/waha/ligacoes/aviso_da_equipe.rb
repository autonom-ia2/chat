# O aviso à equipe da plataforma quando a gravação das ligações tem um problema que só ela resolve (#3508): o disco do
# motor chegou ao teto (ligação nova não é gravada) ou há gravação esperando há mais de 1 h (o painel não conseguiu
# buscar). Vai por e-mail para a caixa de atendimento da equipe da stack, em WAHA_CALLS_ALERT_EMAIL, gravada no deploy:
# o endereço nunca entra no repositório.
#
# Um e-mail por problema e sessão a cada JANELA, não um por ligação. Sem o endereço, nada sai e a conversa não diz que a
# equipe foi avisada (`avisar` devolve false).
class Waha::Ligacoes::AvisoDaEquipe
  JANELA = 6.hours.to_i

  def self.endereco
    ENV.fetch('WAHA_CALLS_ALERT_EMAIL', '').presence
  end

  def initialize(inbox, evento)
    @inbox = inbox
    @evento = evento.to_h.stringify_keys
  end

  # true quando há um problema e a equipe foi (ou já tinha sido, dentro da JANELA) avisada.
  def avisar
    return false if problema.nil? || self.class.endereco.nil?

    if ::Redis::Alfred.set("waha:ligacao:aviso:#{problema}:#{@inbox.id}", 1, nx: true, ex: JANELA)
      Waha::Ligacoes::AvisoDaEquipeMailer.with(account: @inbox.account).problema(@inbox, problema, saude).deliver_later
    end
    true
  end

  private

  def problema
    @problema ||= if @evento['reason'] == 'disk_full' || saude['accepting'] == false
                    'disco'
                  elsif @evento['overdue'] == true
                    'atrasada'
                  end
  end

  def saude
    @evento['health'].is_a?(Hash) ? @evento['health'] : {}
  end
end
