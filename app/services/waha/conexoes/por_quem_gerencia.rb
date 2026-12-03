# A reconexão de quem gerencia caixas e de quem recebeu a caixa por convite (#3326). Nada muda para eles, com dois cuidados:
# se um membro estava reconectando, o pedido dele para aqui; se o conector ficou desligado, ele volta antes do QR Code.
# Número diferente do da caixa não desconecta: só avisa.
class Waha::Conexoes::PorQuemGerencia
  Pedido = Waha::Conexoes::Pedido
  # Segundos. A consulta é feita dentro do pedido da tela, e prende uma linha do servidor web enquanto o motor não responde.
  LIMITE_DA_TELA = 3

  def initialize(inbox, client: Waha::Client.new)
    @inbox = inbox
    @client = client
    @pedido = Pedido.new(inbox.id)
    @sessao = inbox.channel.additional_attributes.to_h['session']
  end

  # `so_se_fora`: a tela não conseguia ver o estado da caixa (#3390). Se ela estiver conectada, ou voltando sozinha com o login que
  # tem, nada é desfeito, e a próxima consulta mostra isso. Sem resposta do motor, nada é pedido a ele.
  def reconectar!(user, so_se_fora: false)
    return if so_se_fora && de_pe?

    assumir!(user)
  end

  # O que a tela mostra com a caixa conectada, e o registro da volta sem esperar a rotina.
  def conectou!(remota)
    @pedido.encerrar!
    Waha::Conexao.aberta_da(@inbox).conectada!
    { wrong_phone: Waha::Conexoes::NumeroTrocado.registrar!(@inbox.id, remota['me'], @sessao), inbox_phone: @sessao }
  end

  private

  def de_pe?
    status = @client.get_session(@sessao, timeout: LIMITE_DA_TELA).to_h['status']
    [Waha::Conexoes::Reconexao::CONECTADA, Waha::Conexoes::Reconexao::LIGANDO].include?(status) &&
      !Waha::Conexao.conector_desligado?(@inbox.id)
  end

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
