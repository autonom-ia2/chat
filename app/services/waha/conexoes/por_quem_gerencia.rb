# A reconexão de quem gerencia caixas e de quem recebeu a caixa por convite (#3326). Nada muda para eles, com dois cuidados:
# se um membro estava reconectando, o pedido dele para aqui; se o conector ficou desligado, ele volta antes do QR Code.
# Número diferente do da caixa não desconecta: só avisa. Configuração que não confere: recusa antes de mexer (#3349).
class Waha::Conexoes::PorQuemGerencia
  Pedido = Waha::Conexoes::Pedido
  DE_PE = [Waha::Conexoes::Reconexao::CONECTADA, Waha::Conexoes::Reconexao::LIGANDO].freeze

  def initialize(inbox, client: Waha::Client.new)
    @inbox = inbox
    @client = client
    @pedido = Pedido.new(inbox.id)
    @sessao = inbox.channel.additional_attributes.to_h['session']
  end

  # `sem_ver`: a tela não conseguia ver o estado da caixa (#3390), e ela pode estar boa. De pé, nada é pedido. Fora, só reinicia: logo
  # depois de o motor voltar, a caixa boa ainda aparece parada, e reiniciar mantém o login. Sem login, ela volta com o QR Code.
  # Sem resposta do motor, nada é pedido a ele. A conferência vem antes de tudo, e a recusa não mexe no pedido do membro em andamento.
  def reconectar!(user, sem_ver: false)
    Waha::Conexoes::SemResposta.esquecer(@sessao)
    Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: @client).conferir!
    return if sem_ver && DE_PE.include?(@client.get_session(@sessao, **Waha::Client::LIMITE_DA_SESSAO).to_h['status'])

    assumir!(user, manter_login: sem_ver)
  end

  # O que a tela mostra com a caixa conectada, e o registro da volta sem esperar a rotina.
  def conectou!(remota)
    @pedido.encerrar!
    Waha::Conexao.aberta_da(@inbox).conectada!
    { wrong_phone: Waha::Conexoes::NumeroTrocado.registrar!(@inbox.id, remota['me'], @sessao), inbox_phone: @sessao }
  end

  private

  # Com o conector desligado, o login que houver é o que um membro estava trocando: não foi conferido, e não fica.
  def assumir!(user, manter_login:)
    @pedido.abrir!(Pedido::GESTOR)
    conexao = Waha::Conexao.aberta_da(@inbox)
    manter_login &&= conexao.conector_desligado_em.nil?
    Waha::Conexoes::Conector.new(conexao, client: @client).ligar! if conexao.conector_desligado_em
    manter_login ? @client.restart_session(@sessao) : Waha::Conexoes::NovoQr.gerar!(@client, @sessao)
    conexao.pedida!(user)
  rescue StandardError
    @pedido.encerrar!
    raise
  end
end
