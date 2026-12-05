# A reconexão do WhatsApp por um membro da caixa (#3326). A ordem importa, porque qualquer celular pode ler um QR Code:
#
# 1. Só religar. Sessão parada ou com falha volta, muitas vezes, com o login que já tinha: sem QR Code e sem mexer no
#    conector.
# 2. Só se o login não vale mais: desliga o conector, confirma, e aí o QR Code pode aparecer. Com o conector desligado,
#    nada do celular errado entra no painel e nada do painel sai por ele.
# 3. Conectou: o servidor compara o número. O certo liga o conector de volta. O errado é desconectado na hora, o conector
#    continua desligado e a tela diz qual é o número da caixa.
#
# `pedir!` começa, Waha::Conexoes::AcompanharReconexaoJob avança a cada poucos segundos, e a rotina de 10 minutos
# (Waha::Conexoes::Conferencia) resolve o que sobrar. A tela lê em Waha::Conexoes::Situacao. Um passo por caixa por vez.
class Waha::Conexoes::Reconexao
  # O código vai para a tela.
  Recusa = Class.new(StandardError)
  Pedido = Waha::Conexoes::Pedido

  CONECTADA = 'WORKING'.freeze
  ESPERANDO_LEITURA = 'SCAN_QR_CODE'.freeze
  PARADA = 'STOPPED'.freeze
  FALHOU = 'FAILED'.freeze
  LIGANDO = 'STARTING'.freeze
  # O login não volta sozinho destes: só com um QR Code novo.
  SEM_LOGIN = [ESPERANDO_LEITURA, PARADA, FALHOU].freeze
  # Cobre a soma das chamadas ao motor de um passo, cada uma com o prazo dela.
  TRAVA = 3.minutes

  # O motor esgotou os códigos sem ninguém ler.
  def self.qr_vencido?(pedido, status)
    pedido['etapa'] == Pedido::VENCIDO || (pedido['etapa'] == Pedido::QR && [FALHOU, PARADA].include?(status))
  end

  def initialize(inbox, client: Waha::Client.new)
    @inbox = inbox
    @client = client
    @pedido = Pedido.new(inbox.id)
    @sessao = inbox.channel.additional_attributes.to_h['session'].to_s
  end

  # O segundo membro que pede enquanto o primeiro reconecta acompanha o mesmo pedido.
  def pedir!(user)
    remota = ler_ou_refazer!(user)
    Waha::Conexao.esquecer_estado(@inbox.id)
    recusar!('already_connected') if conectada?(remota) && !Waha::Conexao.conector_desligado?(@inbox.id)
    com_trava { comecar!(user, remota['status']) if pode_comecar?(remota['status']) }
  rescue Waha::Conexoes::SessaoDaCaixa::NaoConfere
    recusar!('connector_mismatch')
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    Rails.logger.error("[waha][reconexao] falhou inbox=#{@inbox.id}: #{e.class}")
    recusar!(Waha::Conexoes::Falha.codigo(e, 'reconnect_failed'))
  end

  # Um passo do pedido. Verdadeiro enquanto há o que esperar.
  def avancar!(pedido_id)
    com_trava { passo!(ler_sessao) if andando?(pedido_id) }
    andando?(pedido_id)
  rescue Waha::Conexoes::SessaoDaCaixa::NaoConfere
    # Tentar de novo não muda nada: o pedido para, e o próximo toque diz o motivo. O de quem gerencia, aberto no meio, continua.
    @pedido.encerrar! if andando?(pedido_id)
    false
  end

  # A linha com o conector desligado, com ou sem pedido em andamento. Ninguém leu o QR Code: fica como está.
  def resolver!
    com_trava do
      remota = ler_sessao
      conferir_numero!(remota) if conexao.reload.conector_desligado_em && conectada?(remota)
    end
  end

  private

  # A sessão que não existe mais no motor é feita de novo antes (#3407), como na reconexão de quem gerencia: mesma caixa, conector com
  # o token de um administrador. O conector novo nasce ligado e é desligado na hora: um pedido de membro já na etapa do QR Code não
  # passa de novo por `mostrar_qr!`, e o código novo apareceria com ele ligado.
  def ler_ou_refazer!(user)
    ler_sessao(**Waha::Client::LIMITE_DA_SESSAO)
  rescue Waha::Client::NotFound
    conector.desligar! if Waha::Conexoes::SessaoPerdida.new(@inbox, client: @client).refazer!(user)
    ler_sessao(**Waha::Client::LIMITE_DA_SESSAO)
  end

  def pode_comecar?(status)
    atual = @pedido.atual
    return true if atual.nil?

    recusar!('reconnect_in_progress') if atual['papel'] == Pedido::GESTOR
    self.class.qr_vencido?(atual, status) || (status == LIGANDO && @pedido.demorando?)
  end

  # A configuração é conferida antes de qualquer mudança: religar a sessão também mexe nela.
  def comecar!(user, status)
    Waha::Conexoes::SessaoDaCaixa.new(@inbox.channel, client: @client).conector_do_membro!
    conexao.pedida!(user)
    pedido = @pedido.abrir!(Pedido::MEMBRO, nome: user&.available_name)
    religar!(status)
    Waha::Conexoes::AcompanharReconexaoJob.daqui_a_pouco(@inbox.id, pedido['id'])
  rescue StandardError
    @pedido.encerrar!
    raise
  end

  # Com o conector já desligado, o login antigo não vale mais: é outro QR Code.
  def religar!(status)
    return if status == CONECTADA
    return mostrar_qr! if conexao.conector_desligado_em || status == ESPERANDO_LEITURA

    @client.start_session(@sessao) if status == PARADA
    # A sessão que perdeu a internet fica em `STARTING` sem sair dele. Reiniciar mantém o login.
    @client.restart_session(@sessao) if [FALHOU, LIGANDO].include?(status)
  end

  def mostrar_qr!
    conector.desligar!
    Waha::Conexoes::NovoQr.gerar!(@client, @sessao)
    @pedido.etapa!(Pedido::QR)
  end

  def passo!(remota)
    return passo_sem_conector!(remota) if conexao.reload.conector_desligado_em
    return terminar! if conectada?(remota)

    # Depois de conferido, a sessão só está reiniciando: o login é bom.
    mostrar_qr! if SEM_LOGIN.include?(remota['status']) && @pedido.atual['etapa'] != Pedido::CONFERIDO
  end

  def passo_sem_conector!(remota)
    return conferir_numero!(remota) if conectada?(remota)
    # O conector não confirmou desligado da outra vez: o QR Code ainda não foi gerado.
    return mostrar_qr! if @pedido.atual['etapa'] == Pedido::RELIGANDO

    @pedido.etapa!(Pedido::VENCIDO) if self.class.qr_vencido?(@pedido.atual, remota['status'])
  end

  def terminar!
    conexao.conectada!
    @pedido.encerrar!
  end

  def conferir_numero!(remota)
    mesmo = Waha::Conexoes::Numero.mesmo?(remota['me'], @sessao)
    return if mesmo.nil?
    return desconectar_o_errado! unless mesmo

    conector.ligar!
    @pedido.etapa!(Pedido::CONFERIDO)
  end

  # Só o id da caixa no log: o número é de uma pessoa.
  def desconectar_o_errado!
    Rails.logger.warn("[waha][reconexao] celular de outro número desconectado inbox=#{@inbox.id}")
    @client.logout_session(@sessao)
    @pedido.numero_errado!
  end

  def ler_sessao(**limite)
    @client.get_session(@sessao, **limite).to_h
  end

  def conectada?(remota)
    remota['status'] == CONECTADA
  end

  def andando?(pedido_id)
    pedido = @pedido.atual.to_h
    pedido['id'] == pedido_id && pedido['etapa'] != Pedido::VENCIDO
  end

  def conexao
    @conexao ||= Waha::Conexao.aberta_da(@inbox)
  end

  def conector
    Waha::Conexoes::Conector.new(conexao, client: @client)
  end

  def com_trava(&)
    Redis::LockManager.new.with_lock("waha:conexoes:trava:#{@inbox.id}", TRAVA, &)
  end

  def recusar!(codigo)
    raise Recusa, codigo
  end
end
