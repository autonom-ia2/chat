require 'async'

# Enquanto a saudação gravada é buscada (#3673; a 1ª gravação leva ~8 s, com o telefone tocando), a conexão com o
# GPT-Live segue sendo lida. O relógio da sessão anda (TempoDaSessao), e a sessão que cai nesse intervalo (crédito ou
# chave recusados, sessão fechada, conexão perdida) vira recusa antes de atender: a ligação segue tocando para a equipe,
# em vez de atender numa sessão morta. O aviso de uso não conta aqui (o seguinte acumula este) e a fala do modelo não
# passa: quem vai tocar é a saudação.
#
# Terminada a busca, o leitor sai no pedaço seguinte (o Live manda um a cada 100 ms); sem nada em PRAZO, é parado.
class Waha::Ligacoes::Ia::MotorDeVoz::BuscaDaSaudacao
  PRAZO = 1

  def initialize(conexao, uso, tempo)
    @conexao = conexao
    @uso = uso
    @tempo = tempo
  end

  # O bloco busca o clipe. Devolve { fala:, audio: } (sem `audio` se não há gravação) ou { recusa: }, com o `custo` da
  # sessão que o Live fechou durante a busca.
  def saudacao(texto, &)
    audio = lendo(&)
    @recusa || { fala: texto, audio: audio }.compact
  end

  private

  # Só dentro do laço da Ponte; fora dele (nos testes do contrato), só busca.
  def lendo
    tarefa = Async::Task.current?
    return yield if tarefa.nil?

    @buscando = true
    leitor = tarefa.async { ler }
    yield
  ensure
    @buscando = false
    parar(leitor) if leitor
  end

  def ler
    while @buscando && @recusa.nil?
      evento = @conexao.ler
      return caiu('conexao_fechada') if evento.nil?

      tratar(evento) if evento.is_a?(Hash)
    end
  rescue Waha::Ligacoes::Ia::Conexao::Fechada, IOError, SystemCallError
    caiu('conexao_fechada')
  rescue StandardError => e
    # O resto (um evento que não se lê, por exemplo) não é sessão caída: a leitura para aqui e o laço da Ponte segue.
    Rails.logger.warn("[voz] leitura na saudação parou #{e.class}")
  end

  def tratar(evento)
    case evento['type']
    when 'session.output_audio.delta' then @tempo.saida(evento)
    when 'error' then errou(evento['error'])
    when 'session.closed' then caiu('session_closed', custo: @uso.fechou(evento.dig('usage', 'seconds')).first)
    end
  end

  # Só o erro que para a agente (crédito, chave) é recusa; o outro vai ao log, como na conversa.
  def errou(erro)
    motivo = Autonomia::Agents::Voz::Parada.motivo_do_erro(erro)
    return Rails.logger.warn("[voz] OpenAI na saudação code=#{erro.to_h['code']}") if motivo.nil?

    @recusa = { recusa: { codigo: erro.to_h['code'], motivo: motivo } }
  end

  # A sessão caiu antes de atender, sem ser crédito nem chave: a agente não fica parada.
  def caiu(codigo, custo: nil)
    return if @recusa

    @recusa = { recusa: { codigo: codigo, motivo: nil }, custo: custo&.drop(1) }.compact
  end

  def parar(leitor)
    Async::Task.current.with_timeout(PRAZO) { leitor.wait }
  rescue Async::TimeoutError
    leitor.stop
  end
end
