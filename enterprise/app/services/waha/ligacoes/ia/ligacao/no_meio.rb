# A escrita no meio de uma ligação da agente de voz, gravada no registro dela (#3759, deploy sem perda). A ferramenta que
# escreve (a emissão, a proposta, chamar a equipe) roda numa thread da ponte de voz, e a Ponte só sabe que ela ficou
# "incerta" na memória. Se o processo morre no meio (SIGKILL, memória, a instância terminada por outro deploy), a ligação
# cai e a varredura (SemPonte) usa este registro: a escrita fica incerta, nunca roda de novo, e a equipe confere
# (o_que_ficou_no_meio). A consulta não entra: o resumo (`ficou_por_fazer`) e o turno de depois já cobrem.
module Waha::Ligacoes::Ia::Ligacao::NoMeio
  # Cada escrita que roda: id da chamada → nome da ferramenta.
  EM_ANDAMENTO = 'escritas_em_andamento'.freeze

  # A que escreve fica no registro enquanto roda e sai quando volta. A que levanta no meio fica: pode ter feito o pedido.
  def executar(nome, argumentos, call_id)
    chave = comecou(nome, call_id) if espera_da_ferramenta(nome)[:escreve]
    @ferramentas.executar(nome, argumentos, call_id: call_id).tap { terminou(chave) if chave }
  end

  # A ponte morreu no meio da ligação (SemPonte): a escrita que rodava vira resultado tardio incerto, como a Ponte faria no
  # fim (NoFim), e o turno de depois chama a equipe para conferir, sem repetir. A ponte que guardou os tardios dela não é
  # refeita.
  def o_que_ficou_no_meio
    meta = @call.reload.meta.to_h
    return if meta.key?(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS)

    incertas = meta[EM_ANDAMENTO].to_h.values.uniq.map { |nome| { 'ferramenta' => nome, 'estado' => 'incerta' } }
    guardar_tardios(incertas) if incertas.any?
  end

  private

  # Uma UPDATE só, na chave do registro: as threads das ferramentas gravam ao mesmo tempo sem apagar uma a outra.
  def comecou(nome, call_id)
    chave = call_id.presence || SecureRandom.hex(6)
    Call.where(id: @call.id).update_all( # rubocop:disable Rails/SkipsModelValidations
      ["meta = jsonb_set(COALESCE(meta, '{}'::jsonb), '{#{EM_ANDAMENTO}}', " \
       "COALESCE(meta -> '#{EM_ANDAMENTO}', '{}'::jsonb) || ?::jsonb)", { chave => nome }.to_json]
    )
    chave
  end

  # A escrita já voltou: a falha aqui não muda o resultado dela. A entrada que sobra só vale se a ponte morrer depois.
  def terminou(chave)
    Call.where(id: @call.id).update_all(["meta = meta #- ARRAY['#{EM_ANDAMENTO}', ?]", chave]) # rubocop:disable Rails/SkipsModelValidations
  rescue StandardError => e
    Rails.logger.warn("[voz] escrita não saiu do registro do andamento call=#{@call.id} #{e.class}")
  end
end
