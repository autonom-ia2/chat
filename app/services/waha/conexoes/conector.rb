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

  # A marca vem antes: se o processo cair no meio, a rotina de 10 minutos sabe que o conector pode estar desligado.
  def desligar!
    @conexao.update!(conector_desligado_em: @conexao.conector_desligado_em || Time.current)
    gravar!(false)
  end

  # A marca sai por último, só com o conector confirmado ligado. Falhou: fica como está, e a rotina tenta de novo.
  def ligar!
    gravar!(true)
    @conexao.update!(conector_desligado_em: nil)
  end

  private

  def gravar!(ligado)
    app = @client.get_app(app_id)
    @client.update_app(app_id, app.merge('enabled' => ligado)) unless ligado?(app) == ligado
    raise NaoConfirmado, "conector não confirmado ligado=#{ligado}" unless ligado?(@client.get_app(app_id)) == ligado
  end

  # Sem a chave, o motor trata como ligado.
  def ligado?(app)
    app['enabled'] != false
  end

  def app_id
    @conexao.inbox.channel.additional_attributes.to_h['app_id'].presence || raise(NaoConfirmado, 'caixa sem app_id')
  end
end
