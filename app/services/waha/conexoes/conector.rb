# O conector da caixa no motor (o App que leva as mensagens entre o WhatsApp e o painel), desligado enquanto um membro
# reconecta (#3326): nada entra nem sai até o número do celular ser conferido.
#
# Só o `enabled` muda; o resto da configuração volta como veio. Cada gravação é conferida lendo o App de volta. Gravar um
# App faz o motor reiniciar a sessão em execução, então não é preciso pedir outro reinício.
class Waha::Conexoes::Conector
  NaoConfirmado = Class.new(StandardError)

  def initialize(conexao, client:)
    @conexao = conexao
    @client = client
  end

  # A marca vem antes de desligar: se o processo cair no meio, a rotina de 10 minutos sabe que ele pode estar desligado. E só
  # depois de conferir o App: caixa sem conector, ou com o de outra, não fica marcada.
  def desligar!
    app = sessao_da_caixa.conector_do_membro!
    @conexao.update!(conector_desligado_em: @conexao.conector_desligado_em || Time.current)
    gravar!(app, false)
  end

  # A marca sai por último, só com o conector confirmado ligado. Falhou: fica como está, e a rotina tenta de novo. O App foi
  # apagado no motor: não há o que ligar, e a marca não pode prender a caixa.
  def ligar!
    app = @client.get_app(app_id)
    sessao_da_caixa.conferir_conector!(app)
    gravar!(app, true)
    @conexao.update!(conector_desligado_em: nil)
  rescue Waha::Client::NotFound
    Rails.logger.error("[waha][conector] caixa sem conector no motor inbox=#{@conexao.inbox_id}")
    @conexao.update!(conector_desligado_em: nil)
  end

  private

  def gravar!(app, ligado)
    @client.update_app(app_id, app.merge('enabled' => ligado)) unless ligado?(app) == ligado
    raise NaoConfirmado, "conector não confirmado ligado=#{ligado}" unless ligado?(@client.get_app(app_id)) == ligado
  end

  # Sem a chave, o motor trata como ligado.
  def ligado?(app)
    app['enabled'] != false
  end

  def sessao_da_caixa
    Waha::Conexoes::SessaoDaCaixa.new(@conexao.inbox.channel, client: @client)
  end

  def app_id
    @conexao.inbox.channel.additional_attributes.to_h['app_id'].presence || raise(Waha::Client::NotFound, 'caixa sem app_id')
  end
end
