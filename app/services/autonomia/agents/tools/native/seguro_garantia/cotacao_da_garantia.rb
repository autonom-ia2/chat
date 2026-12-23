# A COTAÇÃO NA AKAD (#3967): monta o pedido com o cadastro da empresa, a corretora e quem pede, cota e guarda. Quem chama já
# conferiu a empresa e o valor, e baixa a minuta (`EntregaDaMinuta.garantir`). O erro da Akad, os de `QuemPede` e o da multa sobem.
class Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoDaGarantia
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  # O que fica em texto puro na cotação: nada de CPF, nome nem endereço de pessoa.
  DA_GARANTIA = %w[modalidade acao numero_do_documento outra_garantia inicio fim].freeze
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
  # Aposenta a minuta do número de antes também aqui: se o processo caiu entre gravar a nova e aposentar a antiga, a repetição termina.
  def repetida
    ultima = Cotacao.where(conversation_id: @conversa.id, autonomia_agent_id: @agent.id, chave_da_garantia: chave_da_garantia).order(:id).last
    return unless ultima && ultima.chave_do_pedido == chave && !ultima.vencida?

    aposentar_a_anterior
    ultima
  end

  # -> a cotação guardada, ou nil quando outra chamada está cotando este mesmo pedido agora.
  def nova(empresa)
    feita = nil
    Redis::LockManager.new.with_lock("#{TRAVA}#{chave}", PRAZO_DA_TRAVA) { feita = repetida || cotar(empresa) }
    aposentar_a_anterior if feita
    feita
  end

  # A garantia com este número já foi cotada ou emitida na conta? A emissão pergunta de novo: o número de antes pode ter sido cotado
  # depois desta cotação, noutra conversa.
  def self.na_conta?(account_id, chave, judicial:)
    chave.present? && [Cotacao, Autonomia::Agents::EmissaoDeGarantia].any? do |registros|
      SeguroGarantia::UmaPorProcesso.do_alcance(registros.where(account_id: account_id), chave, judicial: judicial).exists?
    end
  end

  # O número desta garantia trocou na conta, nos dois sentidos? A emissão confere de novo: a troca pode ter sido registrada depois
  # desta cotação, noutra conversa. Com ela, a emissão fica com a equipe.
  def self.trocada?(cotacao)
    judicial = SeguroGarantia::UmaPorProcesso.judicial?(cotacao)
    chave = cotacao.chave_da_garantia
    outras = Cotacao.where(account_id: cotacao.account_id).where.not(id: cotacao.id)
    na_conta?(cotacao.account_id, cotacao.cotacao['chave_anterior'], judicial: judicial) ||
      SeguroGarantia::UmaPorProcesso.do_alcance(outras, chave, judicial: judicial)
                                    .exists?(["cotacao -> 'garantia' ->> 'numero_trocado' = 'true'"]) ||
      outras.exists?(["cotacao ->> 'chave_anterior' = ?", judicial ? SeguroGarantia::ChavesDaGarantia.do_documento(chave) : chave])
  end

  private

  def cotar(empresa)
    quem_pede = SeguroGarantia::QuemPede.new(agent: @agent, garantia: @pedido.garantia).buscar(pessoa: @pedido.pessoa?)
    multa_entre_empresas if @pedido.garantia['cobertura_de_multas'] && !quem_pede['publico']

    corpo = Autonomia::Seguradoras::Akad::PedidoDeCotacao.montar(garantia: @pedido.garantia.merge('objeto' => @pedido.objeto), empresa: empresa.dados,
                                                                 corretora: @cliente.corretora, quem_pede: quem_pede)
    guardar(*@cliente.cotar(corpo), quem_pede['nome'], empresa.contragarantia?(@pedido.valor_segurado))
  end

  # A minuta de antes, sem a multa, não serve mais: se ela ficasse valendo, a emissão a aceitaria. A do número provisório também não.
  def multa_entre_empresas
    aposentar(chave_da_garantia)
    aposentar_a_anterior
    raise MultaEntreEmpresas
  end

  # A emissão recusa a cotação vencida.
  def aposentar(chave)
    do_alcance(da_conversa, chave).where('expira_em > ?', Time.current).find_each { |cotacao| cotacao.update!(expira_em: Time.current) }
  end

  def da_conversa
    Cotacao.where(conversation_id: @conversa.id, autonomia_agent_id: @agent.id)
  end

  def do_alcance(registros, chave)
    SeguroGarantia::UmaPorProcesso.do_alcance(registros, chave, judicial: @pedido.judicial?)
  end

  def guardar(recorte, para_emitir, quem_pede, contragarantia)
    garantia = @pedido.garantia.slice(*DA_GARANTIA).transform_values(&:to_s)
                      .merge('contragarantia' => contragarantia, 'pessoa' => @pedido.pessoa?, 'estendida' => @pedido.estendida?,
                             'exigencia' => herdada?('exigencia') || @pedido.garantia['exigencia_a_conferir'].present?,
                             'sem_a_vara' => (true if @pedido.modalidade == 'civel'), 'supostos' => supostos.presence, **do_numero).compact
    Cotacao.create!(account_id: @conversa.account_id, conversation: @conversa, agent: @agent, chave_do_pedido: chave,
                    chave_da_garantia: chave_da_garantia,
                    cotacao: recorte.merge('garantia' => garantia, 'chave_anterior' => chave_anterior).compact,
                    expira_em: vencimento(recorte['vale_ate']), dados_pessoais: { 'para_emitir' => para_emitir, 'quem_pede' => quem_pede })
  end

  # O que liga esta garantia à mesma com outro número. A CDA dita antes não some na cotação refeita sem ela.
  def do_numero
    dividas = @pedido.dividas | de_antes.flat_map { |cotacao| cotacao.cotacao.dig('garantia', 'dividas').to_a }
    { 'numero_trocado' => (true if numero_anterior), 'numero_anterior' => numero_anterior, 'dividas' => dividas.presence }
  end

  # As cotações de antes desta garantia nesta conversa, com o número de agora ou o de antes. O que elas marcaram não some na cotação
  # refeita com outro valor: a exigência só a equipe resolve, e o suposto só o cliente confirma, ao emitir.
  def de_antes
    @de_antes ||= [chave_da_garantia, chave_anterior].compact.flat_map { |chave| do_alcance(da_conversa, chave).to_a }
  end

  def herdada?(marca)
    de_antes.any? { |cotacao| cotacao.cotacao.dig('garantia', marca) == true }
  end

  # O campo suposto antes continua a confirmar, mesmo que o modelo não o repita, enquanto o valor for o mesmo: outro valor veio do
  # cliente, ou o modelo o marca de novo.
  def supostos
    antes = de_antes.flat_map { |cotacao| cotacao.cotacao.dig('garantia', 'supostos').to_h.to_a }
    antes.select { |campo, valor| @pedido.valor_suposto(campo) == valor }.to_h.merge(@pedido.supostos)
  end

  # Roda de novo a cada chamada: se o processo cair entre gravar a nova e aposentar a de antes, a repetição termina o serviço.
  def aposentar_a_anterior
    aposentar(chave_anterior) if chave_anterior
  end

  # O número de antes, quando a garantia trocou de número depois de cotada nesta conta: agora, ou numa cotação de antes deste
  # número, até noutra conversa. A garantia com o número de antes pode ter saído, e só a equipe confere no portal: a emissão desta
  # fica com ela (`numero_trocado`). Sem cotação do número de antes, o modelo só repetiu o número: nada trocou.
  def numero_anterior
    return @numero_anterior if defined?(@numero_anterior)

    @numero_anterior = (@pedido.numero_anterior if chave_anterior && na_conta?(chave_anterior)) || anterior_de_antes
  end

  def na_conta?(chave)
    self.class.na_conta?(@conversa.account_id, chave, judicial: @pedido.judicial?)
  end

  def anterior_de_antes
    trocadas = do_alcance(Cotacao.where(account_id: @conversa.account_id), chave_da_garantia)
               .where("cotacao -> 'garantia' ->> 'numero_trocado' = 'true'")
    trocadas.order(:id).last&.cotacao&.dig('garantia', 'numero_anterior')
  end

  def chave_anterior
    return @chave_anterior if defined?(@chave_anterior)

    anterior = @pedido.identidade_anterior
    @chave_anterior = (SeguroGarantia::ChavesDaGarantia.da_garantia(anterior) if anterior && anterior['numero'] != @pedido.identidade['numero'])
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
