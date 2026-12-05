# Conectar com um código em vez do QR Code (#3407 E13). Serve quando o QR Code não chega à tela, ou quando o WhatsApp está no mesmo
# celular da tela e não consegue ler a própria câmera. O motor gera o código só para o número da caixa: outro celular não conecta com
# ele, então a conferência do número já vem feita.
#
# Só quando a tela da pessoa mostraria o QR Code (Waha::Conexoes::Situacao e a tela de quem gerencia): o código nunca atravessa a
# reconexão de outra pessoa.
class Waha::Conexoes::CodigoDePareamento
  # O código vai para a tela.
  Recusa = Class.new(StandardError)
  Pedido = Waha::Conexoes::Pedido
  ESPERANDO_LEITURA = Waha::Conexoes::Reconexao::ESPERANDO_LEITURA

  # `membro`: a tela do membro que reconecta. Ela só tem QR Code com o pedido dele na etapa do QR e o conector desligado.
  def initialize(inbox, membro: false, client: Waha::Client.new)
    @inbox = inbox
    @membro = membro
    @client = client
    @sessao = inbox.channel.additional_attributes.to_h['session'].to_s
  end

  def pedir!
    raise Recusa, 'no_phone' unless numero?
    raise Recusa, 'not_awaiting_scan' unless na_vez? && esperando_leitura?

    @client.request_pairing_code(@sessao, phone: @sessao).to_h['code'].presence || raise(Recusa, 'code_failed')
  end

  private

  def numero?
    @sessao.present? && @sessao.delete('0-9').empty?
  end

  def na_vez?
    desligado = Waha::Conexao.conector_desligado?(@inbox.id)
    return !desligado unless @membro

    pedido = Pedido.new(@inbox.id).atual.to_h
    desligado && pedido['papel'] == Pedido::MEMBRO && pedido['etapa'] == Pedido::QR
  end

  def esperando_leitura?
    Waha::Conexoes::SemResposta.estado(@client, @sessao)['status'] == ESPERANDO_LEITURA
  end
end
