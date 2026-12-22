# O Instagram de uma caixa, para as perguntas prontas (#4012): lê, publica e apaga pelo Instagram::PerguntasClient, guarda a
# última leitura por um minuto (a tela aberta várias vezes não gasta o limite de chamadas da Meta) e, quando a Meta diz que
# o login não vale mais, marca a caixa para entrar de novo.
class Instagram::Portas::NoInstagram
  LEITURA_VALE = 1.minute

  def initialize(channel)
    @channel = channel
    @cliente = Instagram::PerguntasClient.new(channel)
  end

  def precisa_entrar?
    @channel.reauthorization_required? || @channel.access_token.blank?
  end

  # Os grupos (Instagram::Portas::Grupos) que estão no Instagram; nil quando não deu para ler.
  def ler
    resultado = conferir_login(@cliente.ler)
    @lidos = resultado.ok ? Instagram::Portas::Grupos.da_leitura(resultado.data) : nil
    Rails.cache.write(chave, @lidos, expires_in: LEITURA_VALE) if @lidos
    @lidos
  end

  # A leitura de agora há pouco; nil sem nenhuma.
  def lidos
    @lidos ||= Rails.cache.read(chave)
  end

  def publicar(grupos)
    escrever { @cliente.publicar(grupos) }
  end

  def apagar
    escrever { @cliente.apagar }
  end

  private

  def escrever
    @lidos = nil
    conferir_login(yield).tap { Rails.cache.delete(chave) }
  end

  def conferir_login(resultado)
    @channel.authorization_error! if resultado.token_invalid?
    resultado
  end

  def chave
    "instagram_portas:perguntas:#{@channel.id}"
  end
end
