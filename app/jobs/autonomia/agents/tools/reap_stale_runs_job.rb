# VARREDOR das execuções assíncronas que ficaram penduradas (#313).
#
# Uma execução avança porque um job se re-agenda. Se essa corrente se rompe — o worker morreu entre
# o aceite e o despacho (um deploy basta: o Sidekiq desta instalação tem `:timeout: 25`), ou o
# `perform_later` falhou porque o Redis estava fora — a linha fica viva para sempre: nunca
# finalizada, nunca recolhida, e o cliente esperando uma cotação que ninguém vai fazer.
#
# Este job é o único ponto que enxerga isso. Ele NÃO retoma a execução: retomar significaria cotar
# de novo no portal, e não há como saber o que já aconteceu lá. Ele fecha a linha e dispara o evento de
# desfecho uma vez (`Tools::Evento`): quem fala com o cliente é a Lia — melhor uma resposta honesta do que
# silêncio.
#
# E é também o único ponto periódico que existe para duas pontas soltas da entrega de arquivo
# (entrega 11): o blob que ficou sem dono (`recolher_blobs_sem_dono`, rodada 7) e a mensagem publicada
# cujo envio ao canal nunca entrou na fila (`retomar_envios_pendentes`, rodada 9).
class Autonomia::Agents::Tools::ReapStaleRunsJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_LIMIT = 500
  # Folga sobre o prazo da execução: só recolhe o que já passou do `expires_at` com margem, para
  # nunca competir com um poll legítimo que está prestes a rodar.
  GRACE = 5.minutes
  # Uma execução `pending` que nunca foi promovida não tem `expires_at`. Cai por idade.
  PENDING_MAX_AGE = 1.hour
  # O blob da entrega de arquivo (entrega 11) é gravado ANTES da mensagem; a idade é a margem que
  # protege um upload em andamento (a linha existe antes do anexo) — a transferência inteira cabe em
  # segundos, e uma hora é folga, não medida.
  BLOB_SEM_DONO_IDADE = 1.hour
  # O VOUCHER DO SEGURO VIAGEM SEM MENSAGEM (#3246): o PDF leva CPF, endereço e nascimento, e é gravado antes da
  # mensagem, fora de uma execução (`EntregaDoVoucher::FINALIDADE`). A Universal e o download somam até ~35 s; meia hora
  # é folga para nunca apagar um voucher que ainda vai ser anexado.
  VOUCHER_SEM_MENSAGEM_IDADE = 30.minutes
  # O PDF DA COTAÇÃO DE AUTO SEM MENSAGEM (#3273, T11): leva o nome achado pelo CPF e é gravado na ferramenta, antes da
  # resposta (`SeguroAuto::EntregaDaCotacao::FINALIDADE`); o turno descartado o deixa sem mensagem. O turno inteiro cabe
  # em poucos minutos: meia hora é folga para nunca apagar um PDF que ainda vai sair.
  COTACAO_AUTO_SEM_MENSAGEM_IDADE = 30.minutes
  # A MINUTA DO SEGURO GARANTIA SEM MENSAGEM (#3967): o mesmo caso, com o nome e o documento de quem pede a garantia.
  MINUTA_SEM_MENSAGEM_IDADE = 30.minutes
  # A pendência de envio (rodada 9) é procurada nas mensagens dos últimos dois dias: a marca nasce
  # segundos depois da mensagem, e o varredor passa a cada 10 min — dois dias é folga para um Redis
  # que ficou fora um fim de semana, e é o que mantém a leitura pelo índice de `created_at` curta.
  ENVIO_PENDENTE_JANELA = 2.days
  ENVIO_PENDENTE_LIMITE = 200

  def perform
    reap_running
    reap_pending
    recolher_blobs_sem_dono
    recolher_vouchers_sem_mensagem
    recolher_cotacoes_de_auto_sem_mensagem
    recolher_minutas_sem_mensagem
    retomar_envios_pendentes
  end

  private

  # A MENSAGEM COM ENVIO PENDENTE (rodada 9 da entrega 11, P2 do Codex): o publicador a deixou no banco
  # com a marca porque o `SendReplyJob` não entrou na fila, e ninguém a reemite — o `AsyncRunJob`
  # encerra, a cotação não pede outro PDF para a mensagem que já está no banco
  # (`InsuranceQuote::Comparativo#comparativo_assumido?`), o Redis voltar não dispara nada. Este é
  # o recuperador DURÁVEL: para cada marcada, a `RetomadaDeEnvio` da execução que a publicou trava a
  # conversa, relê a mensagem, reconfere a autorização e reenfileira (ou abandona, com motivo). A marca
  # sem execução (ou de execução apagada) é abandonada aqui: não há autorização que a valide.
  def retomar_envios_pendentes
    ::Autonomia::Agents::Tools::PendenciaDeEnvio
      .marcadas(desde: ENVIO_PENDENTE_JANELA.ago, limite: ENVIO_PENDENTE_LIMITE)
      .each { |mensagem| retomar_envio(mensagem) }
  end

  def retomar_envio(mensagem)
    pendencia = ::Autonomia::Agents::Tools::PendenciaDeEnvio
    run = ::Autonomia::Agents::ToolRun.find_by(id: pendencia.execucao_id(mensagem))
    return pendencia.abandonar(mensagem, motivo: 'sem_execucao', contexto: 'varredor') if run.nil?

    ::Autonomia::Agents::Tools::RetomadaDeEnvio.new(run: run).recuperar(mensagem)
  rescue StandardError => e
    # Uma mensagem não derruba as outras: registrada, e o varredor segue; a marca fica para a próxima.
    Rails.logger.warn("[autonomia][tool][async] retomada de envio falhou varredor message=#{mensagem.id} #{e.class}")
  end

  # O BLOB QUE FICOU SEM DONO (rodada 7 da entrega 11): o publicador grava o blob, e só depois cria a
  # mensagem que o anexa; se o processo morre entre uma coisa e a outra, nem o `ensure` do publicador
  # roda, e a linha (com o arquivo já no armazenamento, ou sem ele) fica para sempre. Este é o único
  # ponto periódico que existe para reconhecê-la — pela MARCA que a entrega põe no `metadata` — e
  # apagá-la em segundo plano, como qualquer blob sem dono do publicador. Nada sem a marca é tocado.
  def recolher_blobs_sem_dono
    ::Autonomia::Agents::Tools::EntregaDeArquivo
      .blobs_sem_dono(antes_de: BLOB_SEM_DONO_IDADE.ago, limite: BATCH_LIMIT)
      .each { |blob| ::Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'varredor') }
  end

  # Só os blobs com a finalidade do voucher (`EntregaDoVoucher.blobs_sem_mensagem`); os de execução seguem por
  # `recolher_blobs_sem_dono`, e nada sem marca é tocado.
  def recolher_vouchers_sem_mensagem
    ::Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoVoucher
      .blobs_sem_mensagem(antes_de: VOUCHER_SEM_MENSAGEM_IDADE.ago, limite: BATCH_LIMIT)
      .each { |blob| ::Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'varredor_voucher') }
  end

  # Só os blobs com a finalidade do PDF da cotação de auto (`EntregaDaCotacao.blobs_sem_mensagem`).
  def recolher_cotacoes_de_auto_sem_mensagem
    ::Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
      .blobs_sem_mensagem(antes_de: COTACAO_AUTO_SEM_MENSAGEM_IDADE.ago, limite: BATCH_LIMIT)
      .each { |blob| ::Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'varredor_cotacao_auto') }
  end

  # Só os blobs com a finalidade da minuta do seguro garantia (`EntregaDaMinuta.blobs_sem_mensagem`).
  def recolher_minutas_sem_mensagem
    ::Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta
      .blobs_sem_mensagem(antes_de: MINUTA_SEM_MENSAGEM_IDADE.ago, limite: BATCH_LIMIT)
      .each { |blob| ::Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'varredor_minuta') }
  end

  def reap_running
    ::Autonomia::Agents::ToolRun.where(status: 'running')
                                .where(expires_at: ...GRACE.ago)
                                .limit(BATCH_LIMIT).each { |run| close(run) }
  end

  # `pending` nunca falou com o portal e nunca prometeu nada ao cliente: descarta em silêncio.
  def reap_pending
    ::Autonomia::Agents::ToolRun.where(status: 'pending')
                                .where(created_at: ...PENDING_MAX_AGE.ago)
                                .limit(BATCH_LIMIT).each(&:discard!)
  end

  # Se a execução morreu com a INTENÇÃO anotada e sem o número (entrega 5), a cotação pode existir
  # no portal sem registro nosso: o `finish!` a marca como possivelmente duplicada, para o corretor
  # achar, e o cliente lê que não há confirmação — não que "não consegui".
  #
  # RECARREGA antes de decidir: o lote tem até 500 linhas processadas em sequência, e a que chega
  # aqui pode ter recebido preço (ou número) desde a consulta. Decidir pela leitura velha dispararia a
  # falha ao lado do preço, ou a incerteza de uma cotação já registrada.
  #
  # A CONSULTA HTTP (#1430) não passa pelo catálogo (o slug pode ser o de uma nativa): `fechar_consulta`.
  def close(run)
    return fechar_consulta(run.reload) if run.consulta_http?

    native = ::Autonomia::Agents::Tools::Registry.find(run.slug)
    run.reload
    encerrar(run, native) if native.present?
    run.finish!('failed', failure_code: 'execucao_abandonada')
  rescue StandardError => e
    Rails.logger.warn("[autonomia][tool][async] reap failed run=#{run.id} #{e.class}")
    nil
  end

  # A CONSULTA HTTP VENCIDA (#1430). O job dela não tem retry: o desligamento do Sidekiq o devolve à fila (e ele mesmo
  # decide, `HttpAssincronaJob#reentrada`), mas um SIGKILL o perde, e a linha fica aqui. O varredor decide pelo que a
  # linha mostra, e cada escrita confere o prazo vencido no mesmo comando (o job que começou depois da seleção ganha):
  #   - resultado gravado e linha aberta (morreu entre gravar e fechar): só fecha;
  #   - chamada feita sem resultado: incerta. NÃO chama de novo: o pedido pode estar registrado lá;
  #   - o job nunca começou (sem `FILA_MS`; perdido na fila): de volta à fila, sem gastar a segunda chance — não houve
  #     chamada. A idade conta da abertura (`ABERTA_EM`), que vai no log;
  #   - começou e morreu antes de chamar: de volta à fila uma vez; na segunda, abandonada (o agente diz que não
  #     conseguiu).
  def fechar_consulta(run)
    return unless run.running?

    http = ::Autonomia::Agents::Tools::HttpAssincronaJob
    limite = GRACE.ago
    return http.fechar(run) if run.resultado_gravado?
    return http.incerta(run, vencida_antes_de: limite) if run.chamada_feita?
    return sem_comecar(run, limite) unless run.comecou?

    http.reenfileirar(run, vencida_antes_de: limite) || http.abandonar(run, vencida_antes_de: limite)
  end

  def sem_comecar(run, limite)
    return unless ::Autonomia::Agents::Tools::HttpAssincronaJob.reenfileirar_sem_comecar(run, vencida_antes_de: limite)

    aberta_em = Time.zone.parse(run.handle.to_h[::Autonomia::Agents::ToolRun::ABERTA_EM].to_s)
    idade = aberta_em ? (Time.current - aberta_em).round : '-'
    Rails.logger.warn("[autonomia][tool][http_assincrona] run=#{run.id} job_nunca_comecou idade_s=#{idade} reenfileirada")
  end

  # O MESMO ENCERRAMENTO DO MOTOR (`Tools::Encerramento`, entrega 8): as entregas que a ferramenta tem PRONTAS e
  # o evento de desfecho, escolhido pelo que o cliente tem em mãos. A cotação não tem nada pronto neste caminho:
  # com `trabalho_novo: false` o `closing_deliveries` dela devolve `[]`, sempre, porque o comparativo só existe
  # depois de uma chamada ao portal.
  #
  # A publicação é FORÇADA (`publish!`): a cadeia de entrega humanizada daquele turno já morreu há
  # muito, e esperar por ela deixaria o cliente sem desfecho para sempre.
  #
  # AQUI NÃO SE COMEÇA TRABALHO NOVO NO PORTAL (`trabalho_novo: false`). Este
  # caminho não é um job por execução: é um lote de até `BATCH_LIMIT` linhas processadas EM SEQUÊNCIA
  # dentro de um cron, e a cotação abandonada com preço pediria ao portal a geração do comparativo —
  # login mais uma chamada de até 60 s, mais o download — uma vez por linha. Com os 25 s de shutdown
  # do Sidekiq, um deploy no meio do lote mata a passada e joga o resto das linhas para a varredura
  # seguinte, 10 min depois — com o cliente esperando desde o começo. Então sai só o que já está
  # pronto, e o desfecho diz a verdade sobre o que o cliente tem. O turno do evento espera, ele mesmo, o
  # arquivo aceito virar mensagem (`Operate::EventoJob`).
  def encerrar(run, native)
    ::Autonomia::Agents::Tools::Encerramento
      .new(run: run, native: native, trabalho_novo: false) { |entrega| publicar_forcado(run, entrega) }.encerrar
  end

  def publicar_forcado(run, entrega)
    config = ::Autonomia::Agents::Tools::AsyncConfig
    result = ::Autonomia::Agents::Tools::AsyncPublisher.new(run: run).publish!(entrega)
    if result.deferred?
      ::Autonomia::Agents::Tools::AsyncPublishJob.set(wait: config::PUBLISH_DEFER_SECONDS.seconds)
                                                 .perform_later(run.id, result.adiada || entrega, config::MAX_PUBLISH_DEFERRALS)
    end
    result
  end
end
