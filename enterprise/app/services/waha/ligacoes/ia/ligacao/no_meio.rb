# O que está no meio de uma ligação da agente de voz, gravado no registro dela (#3759, deploy sem perda). A ferramenta que
# roda e a delegação ao backend do GPT-Live vivem na memória da ponte de voz. Se o processo morre no meio (SIGKILL,
# memória, a instância terminada por outro deploy), a ligação cai, e a varredura (SemPonte) usa este registro para o
# turno de depois e a equipe saberem o que ficou pela metade (o_que_ficou_no_meio).
module Waha::Ligacoes::Ia::Ligacao::NoMeio
  # Cada ferramenta que roda: id da chamada → nome e se escreve.
  EM_ANDAMENTO = 'ferramentas_em_andamento'.freeze
  # O que a agente deve ao cliente por causa do backend (EsperaDoApoio#devido_ao_cliente), no formato dos tardios.
  DEVIDO_DO_APOIO = 'devido_do_apoio'.freeze

  # A ferramenta fica no registro enquanto roda (EM_ANDAMENTO). A de encerrar não: ela só desliga. A que escreve e levanta
  # no meio fica: pode ter feito o pedido (a Ponte a guarda como incerta, EsperaDaFerramenta#falhou, mas só na memória).
  def executar(nome, argumentos, call_id)
    return @ferramentas.executar(nome, argumentos, call_id: call_id) if nome == Autonomia::Agents::Voz::Ferramentas::ENCERRAR

    chave, escreve = comecou(nome, call_id)
    @ferramentas.executar(nome, argumentos, call_id: call_id).tap { terminou(chave) }
  rescue StandardError
    terminou(chave) if chave && !escreve
    raise
  end

  # O que a agente deve ao cliente por causa do backend (EsperaDoApoio), gravado a cada mudança.
  def devido_do_apoio!(tardios)
    @call.merge_meta!(DEVIDO_DO_APOIO => tardios)
  end

  # A ponte morreu no meio da ligação (SemPonte): o que estava em andamento vira resultado tardio, como a ponte faria no
  # fim (NoFim), e o turno de depois e a equipe o tratam. A que escreve (a emissão) fica incerta: pode ter entrado, e
  # nunca roda de novo (a equipe confere). A consulta, e o pedido ao backend que não foi feito, ficam como não feitos: o
  # turno de depois faz por escrito (um aviso só, mesmo com mais de um). A ponte que guardou os tardios dela não é refeita.
  def o_que_ficou_no_meio
    meta = @call.reload.meta.to_h
    return if meta.key?(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS)

    tardios = meta[EM_ANDAMENTO].to_h.values.map do |andamento|
      { 'ferramenta' => andamento['ferramenta'], 'estado' => andamento['escreve'] ? 'incerta' : 'nao_feita' }
    end + Array(meta[DEVIDO_DO_APOIO])
    tardios = tardios.uniq { |tardio| tardio['estado'] == 'nao_feita' ? 'nao_feita' : tardio }
    guardar_tardios(tardios) if tardios.any?
  end

  private

  # Uma UPDATE só, na chave do registro: as threads das ferramentas gravam ao mesmo tempo sem apagar uma a outra.
  def comecou(nome, call_id)
    chave = call_id.presence || SecureRandom.hex(6)
    escreve = espera_da_ferramenta(nome)[:escreve]
    andamento = { chave => { 'ferramenta' => nome, 'escreve' => escreve } }
    Call.where(id: @call.id).update_all( # rubocop:disable Rails/SkipsModelValidations
      ["meta = jsonb_set(COALESCE(meta, '{}'::jsonb), '{#{EM_ANDAMENTO}}', " \
       "COALESCE(meta -> '#{EM_ANDAMENTO}', '{}'::jsonb) || ?::jsonb)", andamento.to_json]
    )
    [chave, escreve]
  end

  # A falha aqui não muda o resultado da ferramenta, que já voltou: a entrada que sobra só vale se a ponte morrer depois.
  def terminou(chave)
    Call.where(id: @call.id).update_all(["meta = meta #- ARRAY['#{EM_ANDAMENTO}', ?]", chave]) # rubocop:disable Rails/SkipsModelValidations
  rescue StandardError => e
    Rails.logger.warn("[voz] ferramenta não saiu do registro do andamento call=#{@call.id} #{e.class}")
  end
end
