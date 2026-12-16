# A COTAÇÃO NA AKAD (#3967): monta o pedido com o cadastro da empresa, a corretora e quem pede, cota e guarda. Quem chama já
# conferiu a empresa e o valor, e baixa a minuta (`EntregaDaMinuta.garantir`). O erro da Akad e os de `QuemPede` sobem.
class Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoDaGarantia
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  # O que fica em texto puro na cotação: nada de CPF, nome nem endereço de pessoa.
  DA_GARANTIA = %w[modalidade numero_do_documento inicio fim].freeze

  def initialize(cliente:, agent:, conversa:, pedido:)
    @cliente = cliente
    @agent = agent
    @conversa = conversa
    @pedido = pedido
  end

  # A cotação deste mesmo pedido nesta conversa, ainda na validade.
  def repetida
    Cotacao.where(conversation_id: @conversa.id, autonomia_agent_id: @agent.id, chave_do_pedido: chave)
           .where('expira_em > ?', Time.current).order(:id).last
  end

  # -> a cotação guardada.
  def nova(empresa)
    quem_pede = SeguroGarantia::QuemPede.new(agent: @agent, garantia: @pedido.garantia).buscar(pessoa: @pedido.pessoa?)
    corpo = Autonomia::Seguradoras::Akad::PedidoDeCotacao.montar(garantia: @pedido.garantia, empresa: empresa.dados,
                                                                 corretora: @cliente.corretora, quem_pede: quem_pede)
    guardar(*@cliente.cotar(corpo), quem_pede['nome'], empresa.contragarantia?(@pedido.valor_segurado))
  end

  private

  def guardar(recorte, para_emitir, quem_pede, contragarantia)
    garantia = @pedido.garantia.slice(*DA_GARANTIA).transform_values(&:to_s)
                      .merge('contragarantia' => contragarantia, 'pessoa' => @pedido.pessoa?, 'estendida' => @pedido.estendida?)
    Cotacao.create!(account_id: @conversa.account_id, conversation: @conversa, agent: @agent, chave_do_pedido: chave,
                    chave_da_garantia: SeguroGarantia::ChavesDaGarantia.da_garantia(@pedido),
                    cotacao: recorte.merge('garantia' => garantia), expira_em: vencimento(recorte['vale_ate']),
                    dados_pessoais: { 'para_emitir' => para_emitir, 'quem_pede' => quem_pede })
  end

  def vencimento(texto)
    Time.zone.parse(texto.to_s)
  rescue ArgumentError
    nil
  end

  def chave
    @chave ||= SeguroGarantia::ChavesDaGarantia.do_pedido(@conversa.id, @pedido)
  end
end
