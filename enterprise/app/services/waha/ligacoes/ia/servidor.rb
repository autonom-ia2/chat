require 'async'

# O processo da ponte de voz (#3530, contrato v1 §1), que o bin/ponte_de_voz sobe: tira os pedidos da Fila e roda cada
# ligação numa tarefa do mesmo laço de eventos, dezenas por processo. A fila é lida numa thread própria (o BRPOP
# bloqueia), e o laço só espera a próxima entrega dela.
#
# No deploy (SIGTERM ou SIGINT), para de pegar ligação nova (a cor nova pega: o pedido já tirado volta para a fila) e
# espera as que estão em curso terminarem, até DRENAGEM. Passado o prazo, as que sobraram fecham como "caiu" e a equipe é
# avisada (Ponte#encerrar). A unit do systemd precisa dar ao processo pelo menos esse tempo para parar.
class Waha::Ligacoes::Ia::Servidor
  DRENAGEM = 30.minutes.to_i
  ESPERA_DA_FILA = 2

  def rodar
    @parando = false
    %w[TERM INT].each { |sinal| Signal.trap(sinal) { @parando = true } }
    pedidos = Thread::Queue.new
    @leitor = Thread.new { ler_a_fila(pedidos) }
    Rails.logger.info('[voz] ponte de voz no ar')
    Sync { |tarefa| atender_pedidos(tarefa, pedidos) }
  end

  private

  # Uma tarefa por ligação; a que termina sai da lista.
  def atender_pedidos(tarefa, pedidos)
    ligacoes = {}
    until @parando
      pedido = pedidos.pop(timeout: 1)
      next if pedido.nil? || ligacoes.key?(pedido['call_id'])

      ligacao = atender(tarefa, pedido, ligacoes)
      ligacoes[pedido['call_id']] = ligacao if ligacao.alive?
    end
    devolver_o_que_sobrou(pedidos)
    drenar(tarefa, ligacoes.values)
  end

  def atender(tarefa, pedido, ligacoes)
    tarefa.async do
      Waha::Ligacoes::Ia::Ponte.new(pedido).rodar
    ensure
      ligacoes.delete(pedido['call_id'])
    end
  end

  # A leitura da fila termina a volta em que está (até ESPERA_DA_FILA) e o que ela entregou sem ser atendido volta.
  def devolver_o_que_sobrou(pedidos)
    @leitor.join(ESPERA_DA_FILA + 2)
    Waha::Ligacoes::Ia::Fila.devolver(pedidos.pop) until pedidos.empty?
  end

  def drenar(tarefa, em_curso)
    Rails.logger.info("[voz] parando: #{em_curso.size} ligações em curso")
    tarefa.with_timeout(DRENAGEM) { em_curso.each(&:wait) }
  rescue Async::TimeoutError
    em_curso.each(&:stop)
  end

  def ler_a_fila(pedidos)
    until @parando
      begin
        pedido = Rails.application.executor.wrap { Waha::Ligacoes::Ia::Fila.proximo(espera: ESPERA_DA_FILA) }
        pedidos << pedido if pedido
      rescue StandardError => e
        Rails.logger.error("[voz] leitura da fila #{e.class}")
        sleep 1
      end
    end
  end
end
