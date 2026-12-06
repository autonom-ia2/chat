# A reconexão em andamento de uma caixa (#3326), no Redis: uma por caixa por vez, de um membro ou de quem gerencia. Some
# sozinha; o que precisa durar fica na Waha::Conexao.
class Waha::Conexoes::Pedido
  MEMBRO = 'membro'.freeze
  GESTOR = 'gestor'.freeze
  # As etapas do pedido do membro. `religando`: só ligar a sessão, com o login que ela já tinha. `qr`: o conector está
  # desligado e o QR Code pode aparecer. `vencido`: ninguém leu a tempo. `conferido`: era o celular da caixa, e o conector
  # voltou; falta a sessão terminar de reiniciar.
  RELIGANDO = 'religando'.freeze
  QR = 'qr'.freeze
  VENCIDO = 'vencido'.freeze
  CONFERIDO = 'conferido'.freeze

  VALIDADE = 10.minutes
  # O QR Code de quem gerencia vence em menos de 3 minutos.
  VALIDADE_DO_GESTOR = 4.minutes
  VALIDADE_DO_REINICIO = 2.minutes
  AVISO_DO_NUMERO = 15.minutes
  # Na mesma etapa por mais tempo que isto, outro toque recomeça. A tela só mostra o botão depois de 90 segundos.
  DEMORA = 1.minute

  def initialize(inbox_id)
    @inbox_id = inbox_id
  end

  def atual
    texto = ::Redis::Alfred.get(chave)
    JSON.parse(texto) if texto.present?
  end

  # `nome`: quem pediu. A tela do membro diz quem já está conectando (#3407 E14).
  def abrir!(papel, nome: nil)
    ::Redis::Alfred.delete(chave_do_numero)
    pedido = { 'id' => SecureRandom.hex(8), 'papel' => papel, 'etapa' => RELIGANDO, 'nome' => nome.presence }.compact
    gravar(pedido, papel == GESTOR ? VALIDADE_DO_GESTOR : VALIDADE)
  end

  def etapa!(etapa)
    pedido = atual
    gravar(pedido.merge('etapa' => etapa), etapa == CONFERIDO ? VALIDADE_DO_REINICIO : VALIDADE) if pedido
  end

  def demorando?
    atual.to_h['desde'].to_i <= DEMORA.ago.to_i
  end

  def encerrar!
    ::Redis::Alfred.delete(chave)
  end

  # O celular que leu o QR Code não era o da caixa: a tela diz qual é o certo, até o próximo pedido.
  def numero_errado!
    ::Redis::Alfred.setex(chave_do_numero, '1', AVISO_DO_NUMERO.to_i)
    encerrar!
  end

  def numero_errado?
    ::Redis::Alfred.get(chave_do_numero).present?
  end

  private

  def gravar(pedido, validade)
    pedido = pedido.merge('desde' => Time.current.to_i)
    ::Redis::Alfred.setex(chave, pedido.to_json, validade.to_i)
    pedido
  end

  def chave
    "waha:conexoes:pedido:#{@inbox_id}"
  end

  def chave_do_numero
    "waha:conexoes:numero_errado:#{@inbox_id}"
  end
end
