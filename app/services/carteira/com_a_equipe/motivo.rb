# Por que o agente não conseguiu falar do seguro (#4148), anotado a cada consulta dele (Native::SegurosDoCliente). A que dá certo apaga o
# motivo que estava aberto. Nunca levanta: a resposta ao cliente não depende disto.
class Carteira::ComAEquipe::Motivo
  EQUIPE = Carteira::ComAEquipe
  DA_CONSULTA = {
    precisa_confirmar: EQUIPE::QUEM, falta_cpf: EQUIPE::QUEM, empresa: EQUIPE::QUEM, cpf_invalido: EQUIPE::QUEM, cpf_nao_escrito: EQUIPE::QUEM,
    falta_dado: EQUIPE::QUEM, dado_invalido: EQUIPE::QUEM, nao_bateu: EQUIPE::QUEM, muitas_tentativas: EQUIPE::QUEM,
    a_conferir: EQUIPE::CONFERIR, sem_seguro: EQUIPE::SEM_SEGURO
  }.freeze
  DEU_CERTO = %i[seguros lendo].freeze
  A_CAMINHO = [EQUIPE::APLICANDO, EQUIPE::ESPERANDO].freeze
  # A consulta só chega aqui com o CPF que veio deste número (Carteira::ClienteDoNumero). O do histórico pode ser de outra pessoa.
  DISSE_O_CPF = %i[falta_dado dado_invalido nao_bateu].freeze

  # da_consulta: `pedido`, o que o modelo mandou; `assuntos`, o que o cliente quer saber (Carteira::Coberturas::ASSUNTOS); e `consulta`,
  # a Carteira::SegurosParaOAgente que respondeu, ou nil.
  def self.anotar(delivery, agente, situacao, **da_consulta)
    new(delivery.conversation, agente, delivery: delivery, situacao: situacao.to_sym, **da_consulta).anotar
  rescue StandardError => e
    nao_anotado(delivery&.conversation, e)
  end

  # A apólice acabou de ser lida e o agente não pode responder por ela (Operate::CoberturaLidaJob). mensagem: a pergunta do cliente.
  def self.da_leitura(conversa, agente, apolice, assunto:, mensagem:)
    new(conversa, agente, assuntos: [assunto], mensagem: mensagem).da_leitura(apolice)
  rescue StandardError => e
    nao_anotado(conversa, e)
  end

  def self.nao_anotado(conversa, erro)
    Rails.logger.warn("[carteira][com_a_equipe] motivo_nao_anotado conv=#{conversa&.id} #{erro.class}")
    nil
  end
  private_class_method :nao_anotado

  def initialize(conversa, agente, delivery: nil, situacao: nil, pedido: {}, assuntos: [], consulta: nil, mensagem: nil) # rubocop:disable Metrics/ParameterLists
    @conversa = conversa
    @agente = agente
    @delivery = delivery
    @situacao = situacao
    @pedido = pedido.to_h
    @assuntos = assuntos
    @consulta = consulta
    @mensagem = mensagem
  end

  def anotar
    EQUIPE::Documento.lembrar_o_do_cliente(@conversa, cpf_dito) if cpf_dito
    motivo, apolice = o_motivo
    return guardar_na_volta(motivo, apolice) if @delivery&.evento == EQUIPE::Evento::TIPO

    com_o_ultimo { |ultimo| motivo ? registrar(ultimo, motivo, apolice) : deu_certo(ultimo) }
  end

  def da_leitura(apolice)
    motivo = apolice && EQUIPE.motivo_do_pdf(apolice, @assuntos)
    com_o_ultimo { |ultimo| registrar(ultimo, motivo, apolice) } if motivo
  end

  private

  # A volta ainda está em curso, e a pendência é dela: quem anota o que ficou faltando é o `Andar`, depois da fala.
  def guardar_na_volta(motivo, apolice)
    return unless motivo || DEU_CERTO.include?(@situacao)

    @delivery.falta_no_seguro = (dados_do(motivo, apolice, @assuntos) if motivo)
  end

  # Na mesma trava do toque da equipe (Carteira::ComAEquipe::Resolver), numa cópia da conversa: a do turno pode ter mudança por gravar.
  def com_o_ultimo
    Conversation.transaction do
      Conversation.lock.find(@conversa.id)
      yield EQUIPE.ultimo(@conversa)
    end
  end

  def cpf_dito = (@pedido['cpf'].presence if DISSE_O_CPF.include?(@situacao))

  # Com a volta a caminho, a resposta dela seria a segunda se este turno do cliente responder a mesma pergunta (Evento#entregue!).
  def deu_certo(ultimo)
    return unless ultimo && DEU_CERTO.include?(@situacao)

    dados = ultimo.metadata.to_h
    return (EQUIPE.seguir(ultimo, EQUIPE::PASSOU) unless ainda_devida?(dados)) if dados['passo'] == EQUIPE::PEDINDO

    EQUIPE::Evento.new(ultimo).entregue!(@conversa, @delivery.quem_respondeu) if A_CAMINHO.include?(dados['passo']) && mesma_pergunta?(dados)
  end

  # A pergunta que esperava o PDF, quando a consulta foi de outro assunto ou de outro seguro dele.
  def ainda_devida?(dados) = EQUIPE::DO_PDF.include?(dados['motivo']) && !mesmo_assunto?(dados)

  def mesmo_assunto?(dados)
    assuntos = Array(dados['assuntos'])
    (assuntos - @assuntos).empty? && (EQUIPE::DO_PDF.exclude?(dados['motivo']) || assuntos.all? { |assunto| do_mesmo_seguro?(dados, assunto) })
  end

  def do_mesmo_seguro?(dados, assunto) = @consulta.present? && @consulta.de_qual(assunto)&.id == dados['apolice']

  # A de um assunto, ou de um seguro, não fica respondida por outro. E a consulta da própria volta não a responde: quem responde é a fala.
  def mesma_pergunta?(dados)
    !@delivery.turno_de_evento? && mesmo_assunto?(dados)
  end

  # O cliente escreveu enquanto o que a equipe tocou está a caminho: vale o toque dela.
  def a_equipe_resolve?(ultimo)
    return false if ultimo.nil? || @delivery&.turno_de_evento? || ultimo.created_at < EQUIPE::TETO.ago

    EQUIPE::EM_ANDAMENTO.include?(ultimo.metadata.to_h['passo'])
  end

  def o_motivo
    return [DA_CONSULTA[@situacao], (a_conferir if @situacao == :a_conferir)] if DA_CONSULTA.key?(@situacao)

    do_pdf if @situacao == :seguros && @consulta
  end

  # O cliente perguntou de um assunto que só o PDF responde, e o do seguro dele não serve.
  def do_pdf
    @assuntos.each do |assunto|
      apolice = @consulta.de_qual(assunto)
      motivo = apolice && EQUIPE.motivo_do_pdf(apolice, [assunto])
      return [motivo, apolice] if motivo
    end
    nil
  end

  def a_conferir = Carteira::ComAEquipe::Reconhecido.new(@conversa).a_conferir.first

  # O que já está anotado desta mensagem, com o mesmo motivo e o mesmo seguro: um toque resolve todos. -> [assunto], ou nil.
  def ja_anotados(ultimo, motivo, apolice)
    return if ultimo.nil? || ultimo.message_id != mensagem

    dados = ultimo.metadata.to_h
    Array(dados['assuntos']) if dados['passo'] == EQUIPE::PEDINDO && dados['motivo'] == motivo && dados['apolice'] == apolice&.id
  end

  def mensagem = @mensagem || @delivery&.origin_message_id || @delivery&.janela&.max || @conversa.messages.incoming.maximum(:id)

  def registrar(ultimo, motivo, apolice)
    return if a_equipe_resolve?(ultimo)

    anotados = ja_anotados(ultimo, motivo, apolice)
    return if anotados && (@assuntos - anotados).empty?

    Autonomia::Agents::AgentEvent.create!(
      agent: @agente, account_id: @conversa.account_id, conversation_id: @conversa.id, message_id: mensagem, event_type: :seguro_com_a_equipe,
      metadata: { 'passo' => EQUIPE::PEDINDO, **dados_do(motivo, apolice, Array(anotados) | @assuntos) }.compact
    )
  end

  def dados_do(motivo, apolice, assuntos)
    { 'motivo' => motivo, 'apolice' => apolice&.id, 'assuntos' => assuntos.presence, 'parecidos' => parecidos(motivo) }
  end

  # De quem são os seguros com o CPF ou com a placa que ele mandou: a tela os mostra primeiro.
  def parecidos(motivo)
    return unless motivo == EQUIPE::QUEM

    da_conta = Carteira::Apolice.where(account_id: @conversa.account_id)
    documento = Carteira::DonoDoSeguro.canonico(cpf_dito)
    placa = Carteira::ClienteDoNumero.placa(@pedido['placa'])
    achadas = da_conta.none
    achadas = achadas.or(da_conta.where(dono_documento: documento)) if documento
    achadas = achadas.or(da_conta.where(placa: placa)) if Carteira::DadosDoSegurado.placa?(placa)
    achadas.order(id: :desc).limit(EQUIPE::Clientes::MAXIMO).map { |apolice| EQUIPE::Clientes.ref_da(apolice) }.uniq.presence
  end
end
