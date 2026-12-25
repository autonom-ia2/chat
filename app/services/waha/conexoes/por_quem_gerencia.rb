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
  # `do_zero`: reiniciar não trouxe nem o login nem o QR Code (#4253). Se ela continua fora, o login que houver é descartado.
  # `refazer`: a sessão que não existe mais no motor é feita de novo (#3390); para o convidado também, desde a #3407.
  # A sobra de uma caixa que não existe mais é reaproveitada antes de tudo (#3407 frente D): de pé, ela parece conectada sem levar
  # mensagem a lugar nenhum.
  def reconectar!(user, sem_ver: false, refazer: false, do_zero: false)
    sessao = Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: @client)
    sessao.conferir!
    return reaproveitar!(user) if sessao.sobra?
    return Waha::Conexao.esquecer_estado(@inbox.id) if sem_ver && de_pe?

    assumir!(user) { |conexao| religar!(conexao, sem_ver: sem_ver, do_zero: do_zero) }
  rescue Waha::Client::NotFound
    raise Waha::Conexoes::SessaoDaCaixa::NaoConfere, 'a sessão não existe no motor' unless refazer

    assumir!(user) do |conexao|
      refeita = Waha::Conexoes::SessaoPerdida.new(@inbox, client: @client).refazer!(user)
      # O conector desligado era o da sessão que sumiu, e o novo nasce ligado. Se a sessão ainda está lá, a marca fica: é ela que faz
      # o conector ser ligado de novo.
      conexao.update!(conector_desligado_em: nil) if refeita
    end
  end

  # A sobra vista ao abrir a tela (Waha::Conexoes::ReaproveitarSobraJob): só a sobra é reaproveitada. Qualquer outro caso fica
  # como está: abrir a tela não gera QR Code novo nem tira o login de ninguém.
  def reaproveitar_sobra!(user)
    sessao = Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: @client)
    sessao.conferir!
    reaproveitar!(user) if sessao.sobra?
  end

  # O que a tela mostra com a caixa conectada, e o registro da volta sem esperar a rotina.
  def conectou!(remota)
    @pedido.encerrar!
    Waha::Conexao.aberta_da(@inbox).conectada!
    { wrong_phone: Waha::Conexoes::NumeroTrocado.registrar!(@inbox.id, remota['me'], @sessao), inbox_phone: @sessao }
  end

  private

  def reaproveitar!(user)
    assumir!(user) do |conexao|
      Waha::Conexoes::SessaoPerdida.new(@inbox, client: @client).reaproveitar!(user)
      conexao.update!(conector_desligado_em: nil)
    end
  end

  def de_pe?
    status = @client.get_session(@sessao, **Waha::Client::LIMITE_DA_SESSAO).to_h['status']
    DE_PE.include?(status) && !presa?(status)
  end

  # Não sai disso sozinha (#4253): com o conector desligado, nada chega; a sessão que perdeu a internet fica ligando sem fim, numa
  # queda confirmada ou depois de um pedido que já teve tempo (Pedido#demorando?). O pedido novo e o de um membro seguem o curso deles.
  def presa?(status)
    pedido = @pedido.atual.to_h
    return false if pedido['papel'] == Pedido::MEMBRO || !@pedido.demorando?

    conexao = Waha::Conexao.abertas.find_by(inbox_id: @inbox.id)
    return false if conexao.nil?

    conexao.conector_desligado_em.present? || (status == Waha::Conexoes::Reconexao::LIGANDO && (pedido.present? || conexao.queda?))
  end

  def assumir!(user)
    @pedido.abrir!(Pedido::GESTOR, nome: user&.available_name)
    conexao = Waha::Conexao.aberta_da(@inbox)
    yield conexao
    conexao.pedida!(user)
  rescue StandardError
    @pedido.encerrar!
    raise
  end

  # Com o conector desligado, o login que houver é o que um membro estava trocando: não foi conferido, e não fica.
  def religar!(conexao, sem_ver:, do_zero:)
    manter_login = sem_ver && !do_zero && conexao.conector_desligado_em.nil?
    Waha::Conexoes::Conector.new(conexao, client: @client).ligar! if conexao.conector_desligado_em
    manter_login ? @client.restart_session(@sessao) : Waha::Conexoes::NovoQr.gerar!(@client, @sessao)
  end
end
