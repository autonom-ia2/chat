# Uma pergunta ao Guia enquanto ele trabalha (issue #572).
#
# O Guia respondia DENTRO da requisição, e o `rack-timeout` de produção mata
# qualquer requisição aos 15 segundos. Medido em 21/09/2026, logo depois do
# deploy da #571:
#
#   "quantas conversas abertas eu tenho?"  1 leitura    9.399 ms -> 200
#   "me fala sobre minhas conversas"        2 leituras  15.255 ms -> 500
#
# Agora a requisição só abre o pedido e devolve na hora. Quem responde é um job,
# e a tela busca o resultado por aqui. O teto de 15s deixa de existir para o
# Guia, e ele pode ler quantas vezes precisar.
#
# Mora no Redis, com validade, e não no banco: é estado de minutos, que ninguém
# consulta depois. Uma tabela para isto seria migration em produção para
# guardar lixo.
#
# O pedido é de QUEM perguntou. Outra pessoa — mesmo da mesma conta — não lê a
# resposta de ninguém: ela pode conter dado que só quem perguntou tem permissão
# de ver, porque a leitura saiu com a permissão dele.
class Autonomia::Guide::Pedido
  class TravaOcupada < StandardError; end

  PREFIXO = 'autonomia:guide:pedido:'.freeze
  # Cabem o prazo de recomeçar depois de uma queda (`Retomada::PRAZO`, 20 min) e, contado dele, um trabalho inteiro
  # (`Chat::MAX_SEGUNDOS`, 15 min) com a resposta final. A tela espera o mesmo tempo (`JANELA_DE_BUSCA_MS`).
  VALIDADE = 1.hour

  PENDENTE = 'pending'.freeze
  PRONTO = 'done'.freeze
  FALHOU = 'failed'.freeze

  # O nome de uma ferramenta ou de um recurso cabe com folga; o teto só impede gravar lixo grande no Redis.
  MAX_ETAPA = 60
  FOLGA_DA_RODADA = 100
  # A trava entre a mensagem que chega e o fim do turno dura o tempo de mexer em duas chaves do Redis.
  TEMPO_DA_TRAVA = 10
  TENTATIVAS_DA_TRAVA = 20
  # Cada uma é de cerca de um segundo: juntas, passam da validade da trava e cabem na requisição.
  ESPERAS_ATE_ABRIR = 12
  ESPERA_DA_TRAVA = 0.05

  class << self
    # -> id do pedido, que a tela usa para buscar a resposta.
    def abrir(account:, user:, id: SecureRandom.uuid)
      gravar(id, { 'status' => PENDENTE, 'account_id' => account.id, 'user_id' => user.id })
      id
    end

    # A pessoa escreveu de novo enquanto o Guia ainda trabalha neste pedido. A mensagem não vira pergunta separada:
    # entra na fila deste pedido, e o Guia a lê na próxima rodada de ferramentas (`Contexto#mensagens_novas`) e decide
    # o que fazer — parar, mudar o caminho ou seguir. Se ela chegar depois da última rodada, o fim do turno a manda
    # adiante como a pergunta seguinte (`ChatJob#encerrar`).
    #
    # `nova` é o pedido da mensagem nova, que a tela acompanha para saber o que aconteceu com ela; o turno dela já
    # existe antes daqui, para o Guia poder juntá-lo assim que ler. -> false quando este pedido já terminou (ou é de
    # outra pessoa): aí a mensagem é uma pergunta comum.
    #
    # `arquivos`: os da conversa, com os que foram junto dela (#4083). Quem lê separa os novos.
    # `onde`: a tela e a seleção de quando ela escreveu (`OndeEscreveu`): "mova esses" é sobre elas.
    #
    # O bloco roda dentro da trava, só quando a mensagem entrou: é onde o turno dela fica junto deste pedido, antes
    # que o fim do turno possa mandá-la adiante.
    def acrescentar(id, account:, user:, nova:, mensagem:, arquivos: [], onde: {}) # rubocop:disable Metrics/ParameterLists
      com_trava(id) do
        pedido = carregar(id)
        next false unless pedido && pedido['status'] == PENDENTE
        next false unless pedido['account_id'] == account.id && pedido['user_id'] == user.id

        junta = { 'id' => nova, 'texto' => mensagem.to_s, 'arquivos' => arquivos.presence, 'onde' => onde.presence }.compact
        por_na_fila(id, junta, account, user) unless na_fila?(id, nova)
        yield if block_given?
        true
      end
    end

    # A mensagem já entrou neste pedido? A conexão pode cair depois de o Redis gravar e antes de ele responder: quem
    # tenta outra vez não a põe de novo.
    def na_fila?(id, nova) = (juntas(id) + lidas(id)).any? { |junta| junta['id'] == nova }

    # O Guia lê as mensagens que esperam, na ordem em que chegaram. Elas passam para a fila das lidas, de onde o fim
    # do turno decide: se o Guia respondeu, foram respondidas junto; se não (falha, resposta retida), seguem adiante
    # como a pergunta seguinte, para não se perderem.
    # -> [{ 'id' => pedido da mensagem, 'texto' => o que ela escreveu, 'arquivos' => os da conversa e
    # 'onde' => a tela dela, se houver }]
    def ler_juntas(id)
      lidas = esvaziar { Redis::Alfred.rpoplpush(chave_das_juntas(id), chave_das_lidas(id)) }
      Redis::Alfred.expire(chave_das_lidas(id), VALIDADE.to_i) if lidas.any?
      lidas
    end

    # As que chegaram e o Guia não leu, na ordem em que chegaram. Continuam na fila: quem fecha o pedido a limpa
    # (`limpar_filas`), e o processo que cair antes disso não leva a mensagem junto.
    def juntas(id) = na_ordem(chave_das_juntas(id))

    # As que o Guia leu neste turno, na ordem em que chegaram.
    def lidas(id) = na_ordem(chave_das_lidas(id))

    def limpar_filas(id)
      [chave_das_juntas(id), chave_das_lidas(id)].each { |fila| Redis::Alfred.delete(fila) }
    end

    # O pedido foi retomado (`Retomada`): o que o Guia tinha lido na tentativa que caiu volta para a frente da fila, na
    # ordem, para ele ler de novo. Tudo de uma vez: no meio do caminho, a mensagem não estaria em fila nenhuma.
    def devolver_lidas(id)
      brutas = Redis::Alfred.lrange(chave_das_lidas(id))
      return if brutas.empty?

      Redis::Alfred.with do |redis|
        redis.multi do |transacao|
          transacao.rpush(chave_das_juntas(id), brutas)
          transacao.expire(chave_das_juntas(id), VALIDADE.to_i)
          transacao.del(chave_das_lidas(id))
        end
      end
    end

    # Há mensagem que o fim do turno ainda vai resolver (`ChatJob#encerrar`).
    def tem_fila?(id) = [chave_das_juntas(id), chave_das_lidas(id)].any? { |fila| Redis::Alfred.llen(fila).positive? }

    # O fim do turno e a mensagem que chega disputam a mesma fila: sem a trava, uma mensagem gravada entre a última
    # leitura do Guia e o "pronto" do pedido ficaria esquecida. Quem chega com a trava ocupada espera um instante.
    def com_trava(id)
      trava = Redis::LockManager.new
      chave = "#{chave(id)}:trava"
      TENTATIVAS_DA_TRAVA.times do
        resultado = nil
        return resultado if trava.with_lock(chave, TEMPO_DA_TRAVA) { resultado = yield }

        sleep(ESPERA_DA_TRAVA)
      end
      raise TravaOcupada, chave
    end

    # Insiste além da validade da trava: a de um processo que caiu ou parou vence antes de as esperas acabarem. Quem a
    # segura de verdade leva milésimos.
    def com_trava_ate_abrir(id, &)
      esperas ||= 0
      com_trava(id, &)
    rescue TravaOcupada
      esperas += 1
      retry if esperas < ESPERAS_ATE_ABRIR
      raise
    end

    # O que o Guia está fazendo agora (`etapa`, e `sobre` o quê) ou o que já escreveu (`texto`), com a `rodada`
    # (`AoVivo`, #4083). É a reserva de quem está sem o cabo: a tela lê aqui enquanto espera. Chave separada: o fim do
    # turno reescreve o pedido inteiro. Best-effort: o que falhar aqui só atrasa a tela.
    def anotar_andamento(id, andamento)
      return if id.blank?

      Redis::Alfred.set(chave_do_andamento(id), andamento.to_json, ex: VALIDADE.to_i)
    rescue Redis::BaseError => e
      Rails.logger.warn("[autonomia][guide][pedido] andamento pedido=#{id} #{e.class}")
    end

    # A rodada em que o andamento parou. A tela ignora rodada menor que a que já viu, então o pedido retomado continua
    # dela, com folga para as que saíram pelo cabo sem ficar guardadas. Pedido novo começa do zero.
    def rodada_de_partida(id)
      guardada = JSON.parse(Redis::Alfred.get(chave_do_andamento(id)).presence || '{}')['rodada']
      guardada ? guardada + FOLGA_DA_RODADA : 0
    rescue Redis::BaseError
      0
    end

    def encerrado?(id)
      pedido = carregar(id)
      pedido.present? && pedido['status'] != PENDENTE
    end

    def concluir(id, resultado)
      atualizar(id) { |pedido| pedido.merge('status' => PRONTO, 'resultado' => resultado) }
    end

    # `extra`: a pergunta seguinte, quando a pessoa escreveu de novo durante o turno que falhou (`ChatJob#encerrar`).
    def falhar(id, extra = {})
      atualizar(id) { |pedido| pedido.merge('status' => FALHOU, 'resultado' => extra.presence).compact }
    end

    # O que a tela recebe: o estado e, quando pronto, a resposta. Nunca o dono —
    # a conferência de dono é aqui, e o número da conta não serve à tela.
    #
    # Pedido de outra pessoa se comporta EXATAMENTE como pedido que não existe:
    # dizer "existe, mas não é seu" confirmaria a quem tenta adivinhar que acertou.
    def ler(id, account:, user:)
      pedido = carregar(id)
      return nil if pedido.nil?
      return nil unless pedido['account_id'] == account.id && pedido['user_id'] == user.id

      { 'status' => pedido['status'] }.merge(pedido['resultado'].to_h).merge(andamento(id, pedido))
    end

    private

    def chave(id)
      "#{PREFIXO}#{id}"
    end

    # Juntos: a mensagem não pode entrar na fila e a validade falhar depois, com a tela achando que deu erro.
    def por_na_fila(id, junta, account, user)
      abrir(account: account, user: user, id: junta['id'])
      Redis::Alfred.pipelined do |redis|
        redis.lpush(chave_das_juntas(id), junta.to_json)
        redis.expire(chave_das_juntas(id), VALIDADE.to_i)
      end
    end

    def chave_das_juntas(id) = "#{chave(id)}:juntas"

    def chave_das_lidas(id) = "#{chave(id)}:lidas"

    # A mais nova entra pela esquerda. -> as mensagens, da mais velha para a mais nova.
    def na_ordem(fila) = Redis::Alfred.lrange(fila).reverse.filter_map { |bruto| ler_junta(bruto) }

    # Tira item a item até a fila acabar. -> as mensagens, na ordem em que saíram.
    def esvaziar
      juntas = []
      while (bruto = yield)
        junta = ler_junta(bruto)
        juntas << junta if junta
      end
      juntas
    end

    def chave_do_andamento(id) = "#{chave(id)}:andamento"

    # O andamento só interessa enquanto o Guia trabalha. `etapa` também sai solta: é o que a aba aberta antes do
    # deploy lê.
    def andamento(id, pedido)
      return {} unless pedido['status'] == PENDENTE

      atual = JSON.parse(Redis::Alfred.get(chave_do_andamento(id)).presence || '{}')
      atual.present? ? { 'etapa' => atual['etapa'], 'andamento' => atual }.compact : {}
    rescue Redis::BaseError => e
      Rails.logger.warn("[autonomia][guide][pedido] andamento pedido=#{id} #{e.class}")
      {}
    end

    # Ele traz o que o Guia leu na conta: não fica guardado depois da resposta. Se não der para apagar agora, ele vence
    # sozinho, e o fim do pedido segue.
    def apagar_andamento(id)
      Redis::Alfred.delete(chave_do_andamento(id))
    rescue Redis::BaseError => e
      Rails.logger.warn("[autonomia][guide][pedido] andamento pedido=#{id} #{e.class}")
    end

    def ler_junta(bruto)
      junta = JSON.parse(bruto)
      junta.is_a?(Hash) ? junta : nil
    rescue JSON::ParserError
      nil
    end

    def carregar(id)
      bruto = Redis::Alfred.get(chave(id.to_s))
      bruto.present? ? JSON.parse(bruto) : nil
    rescue JSON::ParserError
      nil
    end

    def gravar(id, pedido)
      Redis::Alfred.set(chave(id), pedido.to_json, ex: VALIDADE.to_i)
    end

    # O desfecho do pedido, e o aviso para a tela vir buscar. Só atualiza o que existe: um job que terminou depois do
    # pedido vencer não ressuscita a chave — a tela já desistiu dela.
    def atualizar(id)
      pedido = carregar(id)
      ::Autonomia::Guide::Retomada.esquecer(id) if pedido.nil?
      return if pedido.nil?

      gravar(id, yield(pedido))
      ::Autonomia::Guide::Retomada.esquecer(id)
      apagar_andamento(id)
      ::Autonomia::Guide::AoVivo.avisar_fim(id, pedido)
    end
  end
end
