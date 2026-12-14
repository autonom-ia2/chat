# A LEITURA DO RESULTADO QUE A COTAÇÃO MAIS NOVA DE UMA CONVERSA GUARDOU (fatia 2 do #420), por produto quando a
# conversa cota mais de um (a faixa da execução, teste em produção de 23/09/2026).
#
# Quem usa é a ferramenta da Lia (`Native::InsuranceQuoteResult`). Tudo aqui lê o banco: o handle da
# execução de `cotar_seguro`, gravado por `InsuranceQuote::Resultado` em toda consulta ao portal.
class Autonomia::Insurance::ResultadoDaCotacao
  Guardado = ::Autonomia::Insurance::ResultadoPorSeguradora
  Ofertas = ::Autonomia::Insurance::QuoteOffers

  # As execuções de `cotar_seguro` que não contam como a cotação da conversa: trocadas por um pedido novo,
  # descartadas com o turno, barradas pelo operador, ou aceitas e ainda não despachadas.
  FORA = %w[superseded discarded blocked pending].freeze
  NENHUMA_AINDA = 'nenhuma até agora'.freeze
  # A COTAÇÃO DE OUTRO DIA (chat#3294), ao modelo: o fato, e o que fazer, que muda com a ferramenta que leu. Quem lê o
  # resultado é o especialista, que tem `cotar_seguro` e a entrada daquela cotação nas ÚLTIMAS COTAÇÕES; o cliente não
  # precisa dizer nada de novo. A proposta não manda nada.
  VENCIDA = 'A última cotação desta conversa é de %<data>s e venceu: preço de cotação só vale no dia em que saiu.'.freeze
  COTE_DE_NOVO = 'Não use nenhum valor nem seguradora dela. Para dar preço, cote de novo agora com cotar_seguro, ' \
                 'partindo da entrada dela e mudando só o que o cliente pediu, sem pedir de novo o que já está na ' \
                 'conversa.'.freeze
  SEM_PROPOSTA_VENCIDA = 'Nada foi enviado ao cliente. Para mandar a proposta com o preço de hoje, a cotação precisa ' \
                         'ser feita de novo.'.freeze
  # O parâmetro das ferramentas que leem a cotação (`ver_resultado_da_cotacao`, `enviar_proposta_da_seguradora`): com
  # mais de um bem cotado na conversa (chat#612), é ele que diz de qual o cliente fala (`escolha`).
  PARAM_PRODUTO = { 'name' => 'produto', 'type' => 'string', 'required' => false,
                    'description' => 'De qual cotação o cliente fala: o ramo (auto, residencial) quando só há um bem ' \
                                     'daquele ramo, ou o nome exato da lista que a ferramenta devolveu. null quando ' \
                                     'a conversa só tem uma cotação.' }.freeze

  def self.cotacao
    ::Autonomia::Agents::Tools::Native::InsuranceQuote
  end

  # -> as execuções de `cotar_seguro` da conversa; só as da `faixa` (o produto) quando ela vem. Sem faixa, todas:
  # quem lê sem saber o produto fica com a mais nova, como antes de residencial correr ao lado de auto.
  def self.execucoes(conversation_id, faixa: nil)
    # #1430: só as nativas — uma ferramenta HTTP cadastrada com o mesmo slug não é cotação.
    runs = ::Autonomia::Agents::ToolRun.nativas.for_conversation(conversation_id).where(slug: cotacao.slug)
    faixa.present? ? runs.where(faixa: faixa.to_s) : runs
  end

  # -> a execução de `cotar_seguro` mais nova da conversa (da `faixa`, quando vem), fora de `FORA`, ou nil.
  def self.execucao_mais_nova(conversation_id, faixa: nil)
    return nil if conversation_id.blank?

    execucoes(conversation_id, faixa: faixa).where.not(status: FORA).order(created_at: :desc, id: :desc).first
  end

  # -> as execuções mais novas que chegaram ao portal (`#cotou?`) ou ainda estão abertas (aceitas ou correndo), UMA POR
  # BEM do `ramo` (chat#612), da mais nova à mais antiga, no máximo `limite`. A aberta entra porque o cliente corrige
  # um dado enquanto ela corre, e o especialista precisa ver o nome que deu ao bem (revisão da chat#615). São as BASES
  # de recotação que o especialista do ramo lê (`Specialists::Materia`). Sem ramo (especialista que a Autonom.ia não
  # mantém), todos os bens.
  def self.ultimas_cotadas(conversation_id, ramo:, limite: 5)
    return [] if conversation_id.blank?

    execucoes(conversation_id).where("status IN ('pending', 'running') OR COALESCE(handle ->> 'quote_id', '') <> ''")
                              .order(created_at: :desc, id: :desc)
                              .select { |run| ramo.blank? || ::Autonomia::Insurance::Faixa.do_ramo?(run.faixa, ramo) }
                              .uniq(&:faixa).first(limite)
  end

  # -> a leitura da cotação mais nova da conversa (da `faixa`, quando vem), ou nil quando não há.
  def self.da_conversa(conversation_id, faixa: nil)
    run = execucao_mais_nova(conversation_id, faixa: faixa)
    run && new(run)
  end

  # -> a leitura da cotação mais nova que ainda corre na conversa, de qualquer produto, ou nil. Com auto e
  # residencial juntos, a mais nova pode já ter fechado enquanto a outra ainda recebe resposta.
  def self.correndo_na_conversa(conversation_id)
    return nil if conversation_id.blank?

    execucoes(conversation_id).where(status: 'running').order(created_at: :desc, id: :desc)
                              .map { |run| new(run) }.find(&:correndo?)
  end

  # -> as faixas (produto e bem) com cotação na conversa, fora de `FORA`, do mais novo ao mais antigo. Só as que chegaram
  # ao portal ou ainda correm (revisão da chat#615): a recusada antes do portal não é cotação a ler, e na lista faria o
  # modelo escolher um bem sem preço nenhum.
  def self.produtos(conversation_id)
    return [] if conversation_id.blank?

    execucoes(conversation_id).where.not(status: FORA)
                              .where("status = 'running' OR COALESCE(handle ->> 'quote_id', '') <> ''")
                              .order(created_at: :desc, id: :desc)
                              .pluck(:faixa).compact_blank.uniq
  end

  # O QUE A FERRAMENTA LÊ (chat#612): a faixa da cotação de que o modelo fala, ou a pergunta "de qual?" com a lista.
  Escolha = Struct.new(:faixa, :pergunta)

  # -> a `Escolha` da leitura, a partir do que o modelo pediu em `produto`:
  #   - o nome exato de um bem da lista ("auto:nivus fvu2f42") lê aquele bem;
  #   - só o ramo ("auto") lê o bem do ramo quando ele é o único; com mais de um, pergunta qual;
  #   - nada dito: o ramo do especialista que chama, pela mesma regra; sem especialista, a mais nova da conversa,
  #     menos quando a leitura `exigir` o bem (a proposta: a mais nova pode ser de outro bem, e o PDF sairia trocado).
  # Pedido que não casa com nada da lista vira a pergunta, e não "não há cotação", que seria falso.
  def self.escolha(conversation_id, params, especialista, exigir: false)
    lista = produtos(conversation_id)
    dito = params.to_h['produto'].to_s.squish.downcase.presence
    return escolher(lista, dito) if dito

    ramo = ::Autonomia::Insurance::QuoteAgent::Builder.ramo_do_especialista(especialista)
    return escolher(lista, ramo, sem_bem: ramo) if ramo
    return Escolha.new(nil, pergunta(lista)) if exigir && lista.size > 1

    Escolha.new(nil, nil)
  end

  # `sem_bem`: a faixa a ler quando o ramo não tem bem nenhum na lista (a leitura então diz que não há cotação).
  #
  # O RAMO SOZINHO NUNCA CASA EXATO (revisão da chat#615): "auto" é também a faixa das cotações de antes dos nomes, e
  # casá-la exato leria a cotação velha ao lado da nova do mesmo carro. A velha só é candidata quando o ramo não tem
  # nenhuma com nome.
  def self.escolher(lista, pedido, sem_bem: nil)
    return Escolha.new(pedido, nil) if ::Autonomia::Insurance::Faixa.com_bem?(pedido) && lista.include?(pedido)

    do_ramo = candidatas_do_ramo(lista, pedido)
    return Escolha.new(do_ramo.first, nil) if do_ramo.one?

    sem_um_bem(do_ramo.presence || (sem_bem ? [] : lista), sem_bem || pedido)
  end

  def self.candidatas_do_ramo(lista, ramo)
    todas = lista.select { |faixa| ::Autonomia::Insurance::Faixa.do_ramo?(faixa, ramo) }
    todas.select { |faixa| ::Autonomia::Insurance::Faixa.com_bem?(faixa) }.presence || todas
  end

  # Mais de um candidato: pergunta qual. Nenhum: lê `faixa` (o ramo sem bem, e a leitura diz que não há cotação).
  def self.sem_um_bem(candidatos, faixa)
    candidatos.empty? ? Escolha.new(faixa, nil) : Escolha.new(nil, pergunta(candidatos))
  end

  def self.pergunta(lista)
    "Esta conversa tem cotação de: #{lista.join('; ')}. Chame de novo com produto igual a um desses; se não ficou " \
      'claro de qual o cliente fala, pergunte a ele.'
  end
  private_class_method :escolher, :candidatas_do_ramo, :sem_um_bem, :pergunta

  attr_reader :run

  def initialize(run)
    @run = run
  end

  # -> a execução gravou o resultado por seguradora? A que só consultou o portal antes desta versão, não.
  def guardado?
    run.handle.to_h[cotacao::Resultado::RESULTADO_KEY].is_a?(Hash)
  end

  # -> a cotação ainda recebe resposta de seguradora: a execução está viva e o portal não fechou.
  def correndo?
    run.running? && run.handle.to_h[cotacao::FECHADO_KEY].blank?
  end

  # -> a execução recebeu o número da cotação no portal? A recusada no `start` (faltou dado, ramo desconhecido)
  # não recebeu.
  def cotou?
    run.handle.to_h['quote_id'].present?
  end

  # PREÇO DE COTAÇÃO SÓ VALE NO DIA EM QUE SAIU (decisão do Rodrigo, 01/12/2026, chat#3294). No teste real da moto,
  # a pessoa repetiu na mesma conversa o pedido de 27 dias antes, e a Lia respondeu com os preços daquela cotação
  # como se fossem de hoje, sem cotar e sem comparativo. De outro dia (`ToolRun#do_dia?`, a mesma régua que deixa o
  # mesmo pedido ser cotado de novo), ela não é lida como preço, e quem pediu cota de novo.
  # A que ainda corre nunca vence, nem quando passa da meia-noite: o preço dela ainda está chegando. "Corre" aqui é a
  # execução viva (`running?`), e não `correndo?`: a viva com o portal já fechado ainda conta como pedido feito
  # (`ToolRun#conta_como_pedido?`), e se a leitura a desse como vencida, o especialista cotaria de novo e a cotação
  # voltaria "este pedido já foi feito" até o `finish!` (revisão da chat#3294).
  # -> a cotação encerrada é de outro dia, no fuso da conta?
  def vencida?(agora = Time.current)
    !run.running? && !run.do_dia?(agora)
  end

  # -> o aviso ao modelo de que a cotação venceu, com o dia dela no fuso da conta e o que fazer (`COTE_DE_NOVO`,
  # `SEM_PROPOSTA_VENCIDA`).
  def aviso_de_vencida(o_que_fazer)
    "#{format(VENCIDA, data: run.dia_da_abertura.strftime('%d/%m/%Y'))} #{o_que_fazer}"
  end

  # -> os nomes que a fala pode citar: os da cotação, menos quando ela venceu (o aviso manda não usar nenhum).
  def nomes_que_valem
    vencida? ? [] : nomes
  end

  # -> a execução decidiu submeter e o número nunca chegou (`ToolRun#envio_incerto?`): a cotação pode existir
  # no portal.
  def envio_incerto?
    run.envio_incerto?
  end

  # -> a cotação foi feita sem a classe de bônus da apólice atual (`InsuranceQuote::SEM_BONUS_KEY`)?
  def sem_bonus?
    run.handle.to_h[cotacao::SEM_BONUS_KEY].present?
  end

  # -> os códigos de toda seguradora guardada.
  def codigos
    entradas.keys
  end

  # -> os códigos com preço entre `codigos` (todos, quando omitido), na ordem da lista de preços.
  def com_preco(codigos = entradas.keys)
    ofertas(codigos).map { |oferta| Ofertas.code(oferta) }
  end

  # -> alguma seguradora desta cotação ficou sem proposta?
  def sem_proposta?
    entradas.keys.any? { |codigo| desfecho(codigo) == Guardado::SEM_PROPOSTA }
  end

  # -> o preço desta seguradora como a Lia o recebe (fatia 3 do #420): o valor com o período
  # (`PremiumText#resumo`) e o parcelamento ou a ressalva de período não informado (`PremiumText#detalhe`).
  # nil sem preço.
  def preco(codigo)
    guardada = oferta(codigo.to_s)
    return nil if guardada.nil?

    premio = ::Autonomia::Insurance::PremiumText.new(guardada['premium'])
    [premio.resumo, premio.detalhe].compact.join(', ')
  end

  # -> o que esta seguradora cotou, em português para o modelo (`CoberturaDevolvida#texto`), ou nil (chat#585).
  def cobertura(codigo)
    ::Autonomia::Insurance::CoberturaDevolvida.texto(entrada(codigo)['cobertura'])
  end

  # -> o nome de toda seguradora desta cotação, como o item o escreve.
  def nomes
    entradas.keys.map { |codigo| nome(codigo) }.compact_blank
  end

  # -> a lista fechada das seguradoras desta cotação (chat#718): o nome de cada uma, em ordem alfabética, sem valor.
  # Sem nenhuma ainda (a cotação correndo antes da primeira resposta), diz isso, e não uma lista vazia.
  def lista_fechada
    nomes.sort.join('; ').presence || NENHUMA_AINDA
  end

  # -> o comparativo em PDF desta cotação foi aceito pelo publicador? A identidade dele na lista do aceite
  # (`InsuranceQuote::COMPARATIVO_KEY`), a sentinela das execuções anteriores (`PDF_SENT_KEY`) ou um comparativo
  # pedido depois do fecho (`COMPARATIVOS_TARDIOS_KEY`, #3478) que o publicador aceitou.
  def comparativo_enviado?
    handle = run.handle.to_h
    tokens = [handle[cotacao::COMPARATIVO_KEY], *Array(handle[cotacao::COMPARATIVOS_TARDIOS_KEY])]
    handle[cotacao::PDF_SENT_KEY].present? || tokens.any? { |token| ::Autonomia::Agents::Tools::EntregaAceita.aceita?(run, token) }
  end

  # -> o nome da seguradora, limpo como o item o escreve (`QuoteOffers.nome`).
  def nome(codigo)
    Ofertas.nome('insurer' => { 'name' => entrada(codigo)['nome'] })
  end

  # -> o desfecho guardado; `aguardando` responde `sem_proposta` quando a cotação não corre mais.
  def desfecho(codigo)
    nao_respondeu_a_tempo?(codigo) ? Guardado::SEM_PROPOSTA : entrada(codigo)['desfecho']
  end

  # QUEM ESCOLHE A SEGURADORA É O MODELO (decisão do Rodrigo, 25/09/2026, chat#718). Até aqui o nome que o cliente
  # disse era quebrado em palavras e casado com os nomes da cotação, e era esse casamento que decidia de qual seguradora
  # ele falava. Agora o modelo escolhe na lista fechada das seguradoras desta cotação (`#nomes`, que as ferramentas
  # devolvem quando o nome não está nela), e aqui só se confere a identidade: o nome inteiro, sem diferença de caixa
  # nem de espaço. -> os códigos das seguradoras com exatamente esse nome, vazio quando nenhuma tem.
  #
  # MAIS DE UM CÓDIGO COM O MESMO NOME volta inteiro, como o casamento antigo fazia (revisão da chat#718): devolver
  # nada ali mandava o modelo de volta à lista, onde o nome é o mesmo, e ele chamava de novo até acabar as rodadas.
  def codigos_do_nome(escolhido)
    alvo = escolhido.to_s.squish
    return [] if alvo.empty?

    entradas.keys.select { |codigo| nome(codigo).to_s.squish.casecmp?(alvo) }
  end

  private

  def cotacao
    self.class.cotacao
  end

  def nao_respondeu_a_tempo?(codigo)
    entrada(codigo)['desfecho'] == Guardado::AGUARDANDO && !correndo?
  end

  def entradas
    @entradas ||= guardado? ? run.handle.to_h[cotacao::Resultado::RESULTADO_KEY] : {}
  end

  def entrada(codigo)
    valor = entradas[codigo.to_s]
    valor.is_a?(Hash) ? valor : {}
  end

  # As ofertas com preço destes códigos, na forma que `QuoteOffers` lê, na ordem de `QuoteOffers#quoted`.
  def ofertas(codigos)
    lista = Array(codigos).map(&:to_s).uniq.filter_map { |codigo| oferta(codigo) }
    Ofertas.new('offers' => lista).quoted
  end

  def oferta(codigo)
    guardada = entrada(codigo)
    return nil unless guardada['desfecho'] == Guardado::COM_PRECO && guardada['premio'].is_a?(Hash)

    { 'insurer' => { 'code' => codigo, 'name' => guardada['nome'] }, 'status' => 'quoted', 'premium' => guardada['premio'] }
  end
end
