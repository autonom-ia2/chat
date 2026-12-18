# O CASO PRONTO PARA A EQUIPE (#3991, PR 3): o que o agente não cota (aditivo, adiantamento, Justiça, consórcio e as outras fora das
# quatro) chegava à equipe com cinco dados, e ela recomeçava lendo os documentos. Aqui se junta o caso: o que cada documento é, os
# números, as duas partes com CNPJ, os valores, os prazos, as coberturas e o que ainda falta. O texto da nota é da `NotaDoCaso`.
#
# Usa a leitura que já está guardada (`LerEditalGarantia.guardado`): nada é lido de novo nem pago. O que o cliente contou vem do
# modelo, que entende a conversa; a conta do que falta e a ordem de pedir são daqui, para o agente pedir uma coisa por vez.
class Autonomia::Agents::Tools::Native::SeguroGarantia::CasoParaAEquipe
  Edital = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital

  CASOS = %w[aditivo adiantamento manutencao adicional_por_preco_baixo judicial_civel judicial_fiscal execucao_trabalhista consorcio
             imovel_na_planta outra].freeze
  # Um PDF que a leitura chamou de `outro` não conta: pode ser a procuração. A decisão lida como outro vem em `documentos_vistos`.
  JUDICIAL = %w[decisao processo_trabalhista].freeze
  # Os papéis de cada caso, na ordem em que o agente pede: o nome do que falta e os tipos de documento que o resolvem. No aditivo, o
  # aditivo sozinho não basta: a apólice refeita sem o número do contrato original volta (estudo das conversas, camada 5).
  PAPEIS = {
    'aditivo' => { 'aditivo' => %w[aditivo], 'contrato_original' => %w[contrato], 'apolice_atual' => %w[apolice] },
    'adiantamento' => { 'pedido_ou_contrato' => %w[pedido_de_compra contrato oficio] },
    'manutencao' => { 'contrato' => %w[contrato] },
    'adicional_por_preco_baixo' => { 'edital_ou_contrato' => %w[edital contrato oficio homologacao] },
    'judicial_civel' => { 'decisao' => JUDICIAL },
    'judicial_fiscal' => { 'decisao' => JUDICIAL },
    'execucao_trabalhista' => { 'decisao' => JUDICIAL },
    'consorcio' => { 'edital_ou_contrato' => %w[edital termo_de_referencia contrato] },
    'imovel_na_planta' => { 'contrato' => %w[contrato] },
    'outra' => {}
  }.freeze
  # Os dados de todo caso, pedidos depois dos papéis, que costumam trazê-los.
  DADOS = %w[cnpj_da_empresa quem_pede valor entregar_ate].freeze
  FALTAS = (PAPEIS.values.flat_map(&:keys) + DADOS).uniq.freeze
  # O que o modelo viu numa foto ou soube pelo cliente: os tipos da leitura, mais a decisão da Justiça.
  TIPOS = (Edital::Formato::TIPOS + %w[decisao]).freeze
  QUEM_FALA = %w[empresa corretor contador advogado outro].freeze
  # O número que cada tipo de documento traz, quando a leitura não disse de quê.
  NUMERO_DO_TIPO = { 'edital' => 'licitacao', 'termo_de_referencia' => 'licitacao', 'contrato' => 'contrato', 'aditivo' => 'aditivo',
                     'apolice' => 'apolice_anterior', 'processo_trabalhista' => 'processo', 'decisao' => 'processo',
                     'pedido_de_compra' => 'pedido_de_compra', 'oficio' => 'oficio' }.freeze
  NUMEROS = (Edital::Formato::NUMEROS + %w[apolice_anterior pedido_de_compra oficio]).freeze

  attr_reader :dados

  # `dados`: os parâmetros de `montar_caso_garantia`, com chave em texto.
  def initialize(conversa:, dados:)
    @conversa = conversa
    @dados = dados.to_h
  end

  def caso
    @dados['caso']
  end

  # O que ainda falta, na ordem de pedir, menos o que o cliente disse que não tem.
  def a_pedir
    faltas - nao_tem
  end

  def faltas
    @faltas ||= papeis_que_faltam + DADOS.reject { |dado| dado?(dado) }
  end

  def nao_tem
    Array(@dados['nao_tem']) & FALTAS
  end

  # A mesma nota não sai duas vezes; o caso que ganhou um dado sai de novo, inteiro.
  def assunto
    corpo = [@dados.except('entregar_agora'), lidos.map { |anexo, lido| [anexo.id, lido] }]
    "caso:#{Digest::SHA256.hexdigest(corpo.to_json).first(16)}"
  end

  # --- os documentos

  # Com arquivos de outra garantia na conversa, o modelo diz quais são deste caso. Nome que não bate com nenhum arquivo não apaga
  # o que chegou: sem nenhum que bata, entram todos, e o agente não pede de novo o que o cliente já mandou.
  def anexos
    @anexos ||= begin
      todos = Edital::AnexosDoCliente.documentos(@conversa)
      nomes = Array(@dados['arquivos_do_caso']).map { |nome| nome.to_s.strip.downcase }
      deste_caso = todos.select { |anexo| nomes.include?(Edital::AnexosDoCliente.nome(anexo).downcase) }
      deste_caso.presence || todos
    end
  end

  # [anexo, leitura] dos PDFs e Words já lidos, com a data final da garantia refeita como na leitura. O que não foi lido fica de fora.
  def lidos
    @lidos ||= anexos.filter_map do |anexo|
      guardado = Edital::AnexosDoCliente.legivel?(anexo) && Autonomia::Agents::Tools::Native::LerEditalGarantia.guardado(anexo)
      [anexo, Edital::Prazo.new(guardado).dados] if guardado
    end
  end

  def leituras
    lidos.map(&:last)
  end

  def vistos
    Array(@dados['documentos_vistos']).select { |visto| TIPOS.include?(visto['tipo']) }
  end

  # --- os dados, do que o cliente disse ou do que o documento traz

  def empresa
    @empresa ||= parte(@dados['empresa'], @dados['cnpj_da_empresa'], %w[contratada documento_da_contratada])
  end

  def quem_pede
    @quem_pede ||= parte(@dados['quem_pede'], @dados['cnpj_de_quem_pede'], %w[quem_pede documento_de_quem_pede])
  end

  # [de, número], sem repetir, primeiro os que o cliente disse.
  def numeros
    do_cliente = Array(@dados['numeros']).map { |numero| numero.values_at('de', 'numero') }
    todos = do_cliente + leituras.flat_map { |lido| numeros_do_documento(lido) }
    todos.select { |_, numero| numero.present? }.uniq { |_, numero| numero.to_s.strip }
  end

  # O aditivo prorroga: entre os documentos, vale o começo mais cedo e o fim mais longe. AAAA-MM-DD se compara como texto.
  def inicio
    @dados['inicio'].presence || datas('inicio').min
  end

  def fim
    @dados['fim'].presence || datas('fim').max
  end

  def garantia_ate
    @dados['garantia_ate'].presence || garantias.filter_map { |garantia| garantia['garantia_ate'].presence }.max
  end

  def entregar_ate
    @dados['entregar_ate'].presence || garantias.filter_map { |garantia| garantia['entregar'].presence }.first
  end

  # [anexo, garantia] de cada garantia que os documentos trazem.
  def garantias_por_anexo
    lidos.flat_map { |anexo, lido| lido['garantias'].to_a.map { |garantia| [anexo, garantia] } }
  end

  private

  def papeis_que_faltam
    chegaram = leituras.pluck('tipo') + vistos.pluck('tipo')
    PAPEIS.fetch(caso, {}).reject { |_, tipos| chegaram.intersect?(tipos) }.keys
  end

  def dado?(dado)
    case dado
    when 'cnpj_da_empresa' then empresa[:documento].present?
    when 'quem_pede' then quem_pede.values_at(:nome, :documento).any?(&:present?)
    when 'valor' then @dados['valor'].present? || valor_nos_documentos?
    when 'entregar_ate' then data_de_entrega?
    end
  end

  # "Em até 10 dias da assinatura" vai na nota, mas não diz o dia: o agente pergunta.
  def data_de_entrega?
    return true if @dados['entregar_ate'].present?

    Date.iso8601(entregar_ate.to_s.first(10)).present?
  rescue Date::Error
    false
  end

  # O que o cliente disse vale mais; o documento completa. Se os dois CNPJs não batem, `outro` traz o do documento.
  def parte(nome, documento, (campo_nome, campo_documento))
    lido = leituras.find { |leitura| leitura.values_at(campo_nome, campo_documento).any?(&:present?) }.to_h
    { nome: nome.presence || lido[campo_nome], documento: documento.presence || lido[campo_documento],
      outro: (lido[campo_documento] if diferentes?(documento, lido[campo_documento])) }
  end

  def diferentes?(do_cliente, do_documento)
    do_cliente.present? && do_documento.present? && do_cliente.to_s.delete('^0-9') != do_documento.to_s.delete('^0-9')
  end

  def numeros_do_documento(lido)
    [[NUMERO_DO_TIPO.fetch(lido['tipo'], 'outro'), lido['numero_do_documento']],
     *lido['outros_numeros'].to_a.map { |numero| numero.values_at('de', 'numero') }]
  end

  def valor_nos_documentos?
    leituras.any? { |lido| lido['valor_do_documento'] } || garantias.any? { |garantia| garantia['valor_da_garantia'] || garantia['valor'] }
  end

  def datas(campo)
    leituras.filter_map { |lido| lido[campo].presence }
  end

  def garantias
    garantias_por_anexo.map(&:last)
  end
end
