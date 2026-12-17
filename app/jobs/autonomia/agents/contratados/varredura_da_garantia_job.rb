# A VARREDURA DAS GARANTIAS EMITIDAS (#3967), a cada 5 minutos (config/schedule.yml): acha as que ainda têm o que conferir ou
# entregar, reserva cada uma gravando `conferida_em` e enfileira uma passada por garantia. Na primeira hora confere a cada rodada, que
# é quando a apólice sai; depois, a cada meia hora. Passada a `JANELA`, para: a equipe já tem a nota.
#
# A reserva (`FOR UPDATE SKIP LOCKED … RETURNING`) impede duas varreduras de pegarem a mesma linha, como na do pagamento.
class Autonomia::Agents::Contratados::VarreduraDaGarantiaJob < ApplicationJob
  queue_as :scheduled_jobs

  LOTE = 200
  JANELA = 5.days
  DEPOIS_DE_EMITIR = 3.minutes
  PRIMEIRA_HORA = 1.hour
  ESPACO_CURTO = 4.minutes
  ESPACO_LONGO = 29.minutes
  Emissao = ::Autonomia::Agents::EmissaoDeGarantia

  def perform
    reservadas.each { |id| ::Autonomia::Agents::Contratados::AcompanharGarantiaJob.perform_later(id) }
  end

  private

  def reservadas
    agora = Time.current
    sql = Emissao.sanitize_sql_array([<<~SQL.squish, parametros(agora)])
      UPDATE autonomia_emissoes_de_garantia SET conferida_em = :agora
      WHERE id IN (SELECT id FROM autonomia_emissoes_de_garantia
                   WHERE concluida_em IS NULL AND conversation_id IS NOT NULL AND estado <> :preparando
                     AND tentada_em BETWEEN :desde AND :ate
                     AND (conferida_em IS NULL
                          OR conferida_em < CASE WHEN tentada_em > :primeira_hora THEN CAST(:curto AS timestamp) ELSE CAST(:longo AS timestamp) END)
                   ORDER BY id LIMIT :lote FOR UPDATE SKIP LOCKED)
      RETURNING id
    SQL
    Emissao.connection.select_values(sql).map(&:to_i)
  end

  def parametros(agora)
    { agora: agora, preparando: Emissao::PREPARANDO, desde: agora - JANELA, ate: agora - DEPOIS_DE_EMITIR,
      primeira_hora: agora - PRIMEIRA_HORA, curto: agora - ESPACO_CURTO, longo: agora - ESPACO_LONGO, lote: LOTE }
  end
end
