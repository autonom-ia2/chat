# O CASO PRONTO PARA A EQUIPE (#3991, PR 3): o que o agente não cota (aditivo, adiantamento, Justiça, consórcio e as outras fora das
# quatro) chegava à equipe com cinco dados, e ela recomeçava lendo os documentos. Aqui se junta o caso: o que cada documento é, os
# números, as duas partes com CNPJ, os valores, os prazos, as coberturas e o que ainda falta. O texto da nota é da `NotaDoCaso`.
#
# Usa a leitura que já está guardada (`LerEditalGarantia.guardado`): nada é lido de novo nem pago. O que o cliente contou vem do
# modelo, que entende a conversa; a conta do que falta e a ordem de pedir são daqui, para o agente pedir uma coisa por vez.
class Autonomia::Agents::Tools::Native::SeguroGarantia::CasoParaAEquipe
  Edital = Autonomia::Agents::Tools::Native::SeguroGarantia::Edital

  # `contrato_em_andamento` (#3998): a garantia que o agente cotaria, mas de um contrato que começou há mais de dois meses
  # (`PedidoDeGarantia::DIAS_DE_CONTRATO_COMECADO`). A seguradora confere antes, e a equipe precisa do caso inteiro, não só da data.
  CASOS = %w[aditivo adiantamento manutencao adicional_por_preco_baixo judicial_civel judicial_fiscal execucao_trabalhista consorcio
             imovel_na_planta contrato_em_andamento outra].freeze
  # Um PDF que a leitura chamou de `outro` não conta: pode ser a procuração. A decisão lida como outro vem em `documentos_vistos`.
  JUDICIAL = %w[decisao processo_trabalhista processo certidao_de_divida_ativa auto_de_infracao].freeze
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
    'contrato_em_andamento' => { 'contrato' => %w[contrato pedido_de_compra] },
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
                     'apolice' => 'apolice_anterior', 'processo_trabalhista' => 'processo', 'processo' => 'processo', 'decisao' => 'processo',
                     'certidao_de_divida_ativa' => 'outro', 'auto_de_infracao' => 'outro',
                     'pedido_de_compra' => 'pedido_de_compra', 'oficio' => 'oficio' }.freeze
  NUMEROS = (Edital::Formato::NUMEROS + %w[apolice_anterior pedido_de_compra oficio]).freeze
  # As partes (#3998): [nome, documento] do que o cliente disse e [nome, documento] do que a leitura trouxe.
  PARTES = { empresa: [%w[empresa cnpj_da_empresa], %w[contratada documento_da_contratada]],
             quem_pede: [%w[quem_pede cnpj_de_quem_pede], %w[quem_pede documento_de_quem_pede]] }.freeze
  CasoGuardado = Autonomia::Agents::Tools::Native::SeguroGarantia::CasoGuardado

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

  # Cada versão da parte uma vez (#3998), com de onde veio: { nome:, documento:, origens: }, na ordem em que vieram: a que o
  # cliente disse, a que ele trocou, a de cada documento. Mesmo CNPJ é a mesma parte, escrita de dois jeitos, e o nome sem CNPJ
  # vai com a que tem o mesmo nome. A origem é :cliente, :antes (o que ele disse e depois trocou) ou o nome do arquivo.
  def versoes(qual)
    (@versoes ||= {})[qual] ||= begin
      do_cliente, da_leitura = PARTES.fetch(qual)
      ditas = [[*@dados.values_at(*do_cliente), :cliente]] + ditas_antes(do_cliente.first)
      lidas = lidos.map { |anexo, lido| [*lido.values_at(*da_leitura), Edital::AnexosDoCliente.nome(anexo)] }
      agrupar(ditas + lidas).map { |grupo| versao(grupo) }
    end
  end

  # [de, número], cada um uma vez, primeiro os que o cliente disse. O mesmo número escrito de outro jeito ("Contrato 15/2025" e
  # "15/2025") é um só, com o nome mais certo que veio; o de outra coisa com os mesmos dígitos (o processo 45/2026 e o contrato
  # 45/2026) fica.
  def numeros
    do_cliente = Array(@dados['numeros']).map { |numero| numero.values_at('de', 'numero') }
    todos = (do_cliente + leituras.flat_map { |lido| numeros_do_documento(lido) }).select { |_, numero| numero.present? }
    todos.each_with_object([]) { |(de, numero), unicos| juntar_numero(unicos, de, numero) }
  end

  def inicio = prazo('inicio')
  def fim = prazo('fim')
  def garantia_ate = prazo('garantia_ate')
  def entregar_ate = prazo('entregar_ate')

  # O que o cliente disse vale; o documento completa.
  def prazo(campo)
    @dados[campo].presence || prazo_lido(campo)&.first
  end

  # [data, anexo] do documento, sem o que o cliente disse. O aditivo prorroga: entre os documentos, vale o começo mais cedo e o fim
  # mais longe; a entrega, a primeira que veio. AAAA-MM-DD se compara como texto.
  def prazo_lido(campo)
    return garantias_com('entregar').first if campo == 'entregar_ate'

    pares = campo == 'garantia_ate' ? garantias_com(campo) : datas_lidas(campo)
    campo == 'inicio' ? pares.min_by(&:first) : pares.max_by(&:first)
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
    when 'cnpj_da_empresa' then versoes(:empresa).any? { |versao| versao[:documento].present? }
    when 'quem_pede' then versoes(:quem_pede).any?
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

  # O que o cliente disse e trocou depois, guardado pelo `CasoGuardado`: o [nome, CNPJ] de cada versão antiga da parte.
  def ditas_antes(parte)
    Array(@dados[CasoGuardado::DITOS_ANTES].to_h[parte]).map { |nome, documento| [nome, documento, :antes] }
  end

  # Primeiro pelo CNPJ; depois o que não tem CNPJ entra no grupo com o mesmo nome. Os grupos ficam na ordem da primeira versão.
  def agrupar(entradas)
    com_cnpj, sem_cnpj = numeradas(entradas).partition { |versao| versao[:documento] }
    grupos = com_cnpj.group_by { |versao| versao[:documento].to_s.delete('^0-9A-Za-z').upcase }.values
    sem_cnpj.each { |versao| (grupos.find { |grupo| mesmo_nome?(grupo, versao[:nome]) } || (grupos << []).last) << versao }
    grupos.sort_by { |grupo| grupo.pluck(:ordem).min }
  end

  # Cada versão com a ordem em que veio; a vazia fica de fora.
  def numeradas(entradas)
    entradas.each_with_index.filter_map do |(nome, documento, origem), ordem|
      { nome: nome.presence, documento: documento.presence, origem: origem, ordem: ordem } if nome.present? || documento.present?
    end
  end

  def mesmo_nome?(grupo, nome)
    grupo.any? { |versao| versao[:nome].to_s.squish.downcase == nome.to_s.squish.downcase }
  end

  # O nome e o CNPJ que vieram primeiro, com todas as origens.
  def versao(grupo)
    em_ordem = grupo.sort_by { |versao| versao[:ordem] }
    { nome: em_ordem.pluck(:nome).compact.first, documento: em_ordem.pluck(:documento).compact.first, origens: em_ordem.pluck(:origem).uniq }
  end

  # Os mesmos dígitos são o mesmo número quando um dos dois não diz de quê, ou os dois dizem o mesmo. O que diz de quê dá o nome.
  def juntar_numero(unicos, de_que, numero)
    igual = unicos.find do |de_dele, dele|
      chave_do_numero(dele) == chave_do_numero(numero) && (vago?(de_que) || vago?(de_dele) || de_que == de_dele)
    end
    return unicos << [de_que, numero] if igual.nil?

    igual[0] = de_que if vago?(igual.first)
    unicos
  end

  def vago?(de_que)
    de_que.blank? || de_que == 'outro'
  end

  def chave_do_numero(numero)
    texto = numero.to_s.squish
    texto.delete('^0-9').presence || texto.downcase
  end

  def numeros_do_documento(lido)
    [[NUMERO_DO_TIPO.fetch(lido['tipo'], 'outro'), lido['numero_do_documento']],
     *lido['outros_numeros'].to_a.map { |numero| numero.values_at('de', 'numero') }]
  end

  def valor_nos_documentos?
    leituras.any? { |lido| lido['valor_do_documento'] } || garantias.any? { |garantia| garantia['valor_da_garantia'] || garantia['valor'] }
  end

  def garantias
    garantias_por_anexo.map(&:last)
  end

  def datas_lidas(campo)
    lidos.filter_map { |anexo, lido| [lido[campo], anexo] if lido[campo].present? }
  end

  def garantias_com(chave)
    garantias_por_anexo.filter_map { |anexo, garantia| [garantia[chave], anexo] if garantia[chave].present? }
  end
end
