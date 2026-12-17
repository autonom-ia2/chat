# A COTAÇÃO NA AKAD (#3967): monta o pedido com o cadastro da empresa, a corretora e quem pede, cota e guarda. Quem chama já
# conferiu a empresa e o valor, e baixa a minuta (`EntregaDaMinuta.garantir`). O erro da Akad, os de `QuemPede` e o da multa sobem.
class Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoDaGarantia
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  # O que fica em texto puro na cotação: nada de CPF, nome nem endereço de pessoa.
  DA_GARANTIA = %w[modalidade numero_do_documento outra_garantia inicio fim].freeze
  TRAVA = 'AUTONOMIA::GARANTIA::COTANDO::'.freeze
  # Cobre o cadastro de quem pede, a corretora e a cotação na Akad, cada um com a repetição do login.
  PRAZO_DA_TRAVA = 240

  # O contrato entre empresas pede cobertura de multas, que esta modalidade não traz sozinha (a de órgão público traz), e a cotação da
  # Akad não tem onde pedir: sem a equipe, a apólice sairia sem o que o contrato exige.
  class MultaEntreEmpresas < StandardError; end

  def initialize(cliente:, agent:, conversa:, pedido:)
    @cliente = cliente
    @agent = agent
    @conversa = conversa
    @pedido = pedido
  end

  # A cotação deste mesmo pedido nesta conversa, ainda na validade. Só serve a mais nova desta garantia: quem mudou um dado e
  # voltou atrás precisa de outra, porque a emissão só aceita a última.
  def repetida
    ultima = Cotacao.where(conversation_id: @conversa.id, autonomia_agent_id: @agent.id, chave_da_garantia: chave_da_garantia).order(:id).last
    ultima if ultima && ultima.chave_do_pedido == chave && !ultima.vencida?
  end

  # -> a cotação guardada, ou nil quando outra chamada está cotando este mesmo pedido agora.
  def nova(empresa)
    feita = nil
    Redis::LockManager.new.with_lock("#{TRAVA}#{chave}", PRAZO_DA_TRAVA) { feita = repetida || cotar(empresa) }
    feita
  end

  private

  def cotar(empresa)
    quem_pede = SeguroGarantia::QuemPede.new(agent: @agent, garantia: @pedido.garantia).buscar(pessoa: @pedido.pessoa?)
    multa_entre_empresas if @pedido.garantia['cobertura_de_multas'] && !quem_pede['publico']

    corpo = Autonomia::Seguradoras::Akad::PedidoDeCotacao.montar(garantia: @pedido.garantia.merge('objeto' => @pedido.objeto), empresa: empresa.dados,
                                                                 corretora: @cliente.corretora, quem_pede: quem_pede)
    guardar(*@cliente.cotar(corpo), quem_pede['nome'], empresa.contragarantia?(@pedido.valor_segurado))
  end

  # A minuta de antes, sem a multa, não serve mais: se ela ficasse valendo, a emissão a aceitaria.
  def multa_entre_empresas
    aposentar(chave_da_garantia)
    raise MultaEntreEmpresas
  end

  # A emissão recusa a cotação vencida.
  def aposentar(chave)
    Cotacao.where(conversation_id: @conversa.id, autonomia_agent_id: @agent.id, chave_da_garantia: chave)
           .where('expira_em > ?', Time.current).find_each { |cotacao| cotacao.update!(expira_em: Time.current) }
  end

  def guardar(recorte, para_emitir, quem_pede, contragarantia)
    garantia = @pedido.garantia.slice(*DA_GARANTIA).transform_values(&:to_s)
                      .merge('contragarantia' => contragarantia, 'pessoa' => @pedido.pessoa?, 'estendida' => @pedido.estendida?,
                             'exigencia' => @pedido.garantia['exigencia_a_conferir'].present?)
    Cotacao.create!(account_id: @conversa.account_id, conversation: @conversa, agent: @agent, chave_do_pedido: chave,
                    chave_da_garantia: chave_da_garantia,
                    cotacao: recorte.merge('garantia' => garantia), expira_em: vencimento(recorte['vale_ate']),
                    dados_pessoais: { 'para_emitir' => para_emitir, 'quem_pede' => quem_pede }).tap { aposentar_a_anterior }
  end

  def aposentar_a_anterior
    anterior = @pedido.identidade_anterior
    aposentar(SeguroGarantia::ChavesDaGarantia.da_garantia(anterior)) if anterior && anterior != @pedido.identidade
  end

  def vencimento(texto)
    Time.zone.parse(texto.to_s)
  rescue ArgumentError
    nil
  end

  def chave_da_garantia
    @chave_da_garantia ||= SeguroGarantia::ChavesDaGarantia.da_garantia(@pedido.identidade)
  end

  def chave
    @chave ||= SeguroGarantia::ChavesDaGarantia.do_pedido(@conversa.id, @pedido)
  end
end
