# A reconexão de quem gerencia caixas e de quem recebeu a caixa por convite (#3326). Nada muda para eles, com dois cuidados:
# se um membro estava reconectando, o pedido dele para aqui; se o conector ficou desligado, ele volta antes do QR Code.
# Número diferente do da caixa não desconecta: só avisa. Configuração que não confere: recusa antes de mexer (#3349).
class Waha::Conexoes::PorQuemGerencia
  Pedido = Waha::Conexoes::Pedido

  def initialize(inbox, client: Waha::Client.new)
    @inbox = inbox
    @client = client
    @pedido = Pedido.new(inbox.id)
    @sessao = inbox.channel.additional_attributes.to_h['session']
  end

  # A recusa não mexe no pedido do membro que estiver em andamento.
  def reconectar!(user)
    Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: @client).conferir!
    assumir!(user)
  end

  # O que a tela mostra com a caixa conectada, e o registro da volta sem esperar a rotina.
  def conectou!(remota)
    @pedido.encerrar!
    Waha::Conexao.aberta_da(@inbox).conectada!
    { wrong_phone: Waha::Conexoes::NumeroTrocado.registrar!(@inbox.id, remota['me'], @sessao), inbox_phone: @sessao }
  end

  private

  def assumir!(user)
    @pedido.abrir!(Pedido::GESTOR)
    conexao = Waha::Conexao.aberta_da(@inbox)
    Waha::Conexoes::Conector.new(conexao, client: @client).ligar! if conexao.conector_desligado_em
    Waha::Conexoes::NovoQr.gerar!(@client, @sessao)
    conexao.pedida!(user)
  rescue StandardError
    @pedido.encerrar!
    raise
  end
end
