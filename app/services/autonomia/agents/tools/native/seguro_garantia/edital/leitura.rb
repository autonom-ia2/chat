# A LEITURA DO EDITAL PELO MODELO (#3967): o documento inteiro, em partes quando passa de PARTE caracteres, com a saída num esquema
# fechado (`Formato`), e depois a conferência que não depende da IA (`Conferencia`). Paga com a chave da conta e contada no teto de
# leituras de mídia do dia (`Crm::Ai::TetoDaMidia`). O log leva só o tipo e o status do erro: a mensagem pode ecoar o documento.
class Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Leitura
  Edital = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital

  # A conta sem chave de IA própria, ou no teto de leituras do dia; ou a leitura de arquivos desligada no agente.
  class SemLeitura < StandardError; end

  MODELO = Autonomia::Agents::Config::DOCUMENT_CLASSIFIER_MODEL
  ESFORCO = 'low'.freeze
  # ~75 mil tokens por parte: um edital com os anexos costuma caber em uma.
  PARTE = 300_000
  MAX_PARTES = 3
  # Segundos para todas as partes. Na ligação, o que passa da espera da Ponte chega depois, na conversa.
  PRAZO = 60
  MINIMO = 5
  # Teto da resposta, com o raciocínio junto.
  MAX_SAIDA = 16_000

  # `oficial`: o que o portal das licitações já informa (`Pncp#dados`); vale mais que a leitura. `incompleta`: algum arquivo da
  # licitação não veio.
  def initialize(account:, arquivos:, oficial: {}, incompleta: false)
    @account = account
    @arquivos = arquivos
    @oficial = oficial
    @incompleta = incompleta
  end

  # Depois de `ler`: ficou alguma parte sem leitura?
  def incompleta?
    @incompleta
  end

  # -> o Hash conferido, com os nomes dos parâmetros da cotação.
  def ler
    raise SemLeitura, 'sem_chave' if credencial.blank?

    ate_em = PRAZO.seconds.from_now
    lidas = perguntas.first(MAX_PARTES).filter_map { |conteudo| ler_parte(conteudo, ate_em) }
    @incompleta ||= lidas.size < perguntas.size || @arquivos.any?(&:incompleto?)
    Edital::Conferencia.new(lidas, arquivos: @arquivos, oficial: @oficial, incompleta: @incompleta).dados
  end

  private

  # Na ordem dos arquivos, que é a do que vale mais: a retificação escaneada vem antes do edital em texto que ela corrige.
  def perguntas
    @perguntas ||= @arquivos.each_with_index.slice_when { |(um, _), (outro, _)| um.escaneado? || outro.escaneado? }.flat_map do |grupo|
      next [da_imagem(*grupo.first)] if grupo.first.first.escaneado?

      partes(grupo).map { |texto| [{ type: 'input_text', text: "#{Edital::Formato::PEDIDO}\n\n#{texto}" }] }
    end
  end

  def partes(grupo)
    blocos(grupo).each_with_object([]) do |bloco, partes|
      partes << +'' if partes.empty? || partes.last.length + bloco.length > PARTE
      partes.last << bloco
    end
  end

  def blocos(grupo)
    grupo.flat_map do |arquivo, indice|
      arquivo.paginas.each_with_index.map { |texto, pagina| "[[arquivo #{indice + 1}, página #{pagina + 1}]]\n#{texto}\n" }
    end
  end

  def da_imagem(arquivo, indice)
    [{ type: 'input_text', text: "#{Edital::Formato::PEDIDO}\n\nEste é o arquivo #{indice + 1}, escaneado: conte as páginas a partir de 1." },
     { type: 'input_file', filename: "arquivo-#{indice + 1}.pdf", file_data: arquivo.data_url }]
  end

  # A primeira parte é obrigatória: sem ela não há leitura. As outras, só com prazo e cabendo no teto do dia, e a falha delas não joga
  # fora o que já foi lido.
  def ler_parte(conteudo, ate_em)
    return perguntar(conteudo, ate_em) if conteudo.equal?(perguntas.first)

    perguntar(conteudo, ate_em) if ate_em - Time.current >= MINIMO
  rescue SemLeitura, Crm::Ai::ResponsesClient::Error, JSON::ParserError
    raise if conteudo.equal?(perguntas.first)
  end

  def perguntar(conteudo, ate_em)
    raise SemLeitura, 'teto_do_dia' unless cabe_no_dia?

    resta = (ate_em - Time.current).floor
    resposta = cliente.create(model: MODELO, instructions: Edital::Formato::INSTRUCOES, input: [{ role: 'user', content: conteudo }],
                              schema: Edital::Formato::SCHEMA, reasoning_effort: ESFORCO, max_output_tokens: MAX_SAIDA,
                              timeout: resta, total_timeout: resta)
    JSON.parse(resposta[:text].to_s)
  end

  def cabe_no_dia?
    Crm::Ai::TetoDaMidia.new(@account).somar <= Crm::Ai::LeitorDeMidia::MAX_LEITURAS_POR_DIA
  end

  # Só a chave da própria conta: a da instalação nunca paga a leitura de um contratado.
  def credencial
    @credencial ||= Autonomia::Agents::Contratados::Base.chave_da_conta(@account)
  end

  def cliente
    @cliente ||= Crm::Ai::ResponsesClient.new(credential: credencial, feature: 'documento', account: @account, max_retries: 1,
                                              log_so_tipo_e_status: true)
  end
end
