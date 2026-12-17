# A EMPRESA QUE CONTRATA (#3967): está liberada na seguradora, e o valor cabe? Lê o cadastro da corretora na Akad e, quando a
# empresa não está lá, o cadastro venceu ou estava recusado, pede a análise (que também a cadastra).
#
# O LIMITE FICA AQUI DENTRO: a ferramenta e o modelo só recebem se cabe ou não. Quem digita um CNPJ pode não ser da empresa.
class Autonomia::Agents::Tools::Native::SeguroGarantia::EmpresaDaGarantia
  APROVADA = 'APPROVED'.freeze
  RECUSADA = 'DENIED'.freeze
  EM_ANALISE = 'ANALYSIS'.freeze
  CACHE = 'autonomia:garantia:empresa:v1:'.freeze
  VALIDADE = 10.minutes
  # Acima disto, somado o que o grupo já usa, a Akad exige a assinatura da contragarantia antes de emitir.
  SEM_CONTRAGARANTIA_ATE = 500_000
  # O único motivo da recusa que o balanço pode mudar.
  FATURAMENTO = 'estimatedInvoicing'.freeze
  EMPRESAS_POR_CONVERSA = 3
  VISTAS = 'autonomia:garantia:empresas_da_conversa:'.freeze
  LEMBRA_POR = 30.days

  # Passou de três empresas diferentes nesta conversa? Cada consulta nova cadastra a empresa na seguradora. Sob o lock da
  # conversa: duas chamadas ao mesmo tempo não contam a mesma vaga. Numa cópia, porque a do turno pode ter mudança não gravada.
  def self.demais?(conversa, cnpj)
    chave = "#{VISTAS}#{conversa.id}"
    Conversation.find(conversa.id).with_lock do
      vistas = Rails.cache.read(chave).to_a | [cnpj]
      Rails.cache.write(chave, vistas, expires_in: LEMBRA_POR) if vistas.size <= EMPRESAS_POR_CONVERSA
      vistas.size > EMPRESAS_POR_CONVERSA
    end
  end

  def initialize(cliente:, acesso:, cnpj:)
    @cliente = cliente
    @acesso = acesso
    @cnpj = cnpj
  end

  # `:pode_cotar`, `:em_analise` ou `:precisa_da_equipe`.
  def situacao
    situacao_de(dados)
  end

  # O cadastro recortado (`Akad::Recortes.empresa`), com o CNPJ e os motivos da recusa.
  def dados
    @dados ||= guardados || consultar.merge('cnpj' => @cnpj).tap { |lidos| guardar(lidos) }
  end

  def cabe?(valor)
    dados['limite_livre'].is_a?(Numeric) && valor <= dados['limite_livre']
  end

  def contragarantia?(valor)
    !dados['contragarantia_assinada'] && valor + dados['limite_usado'].to_d > SEM_CONTRAGARANTIA_ATE
  end

  def balanco_ajuda?
    dados['motivos'].to_a.uniq == [FATURAMENTO]
  end

  private

  # Aprovada e ainda sem o grupo econômico, a Akad não cota: vale como em análise.
  def situacao_de(lidos)
    case lidos['situacao']
    when APROVADA then lidos['grupo_id'] ? :pode_cotar : :em_analise
    when EM_ANALISE then :em_analise
    else :precisa_da_equipe
    end
  end

  def consultar
    achada = @cliente.empresa(@cnpj)
    return achada if achada && achada['situacao'] != RECUSADA && em_dia?(achada)

    analise = @cliente.analisar(@cnpj)
    (@cliente.empresa(@cnpj) || {}).merge(analise.compact)
  end

  # Sem data, o cadastro não vence.
  def em_dia?(achada)
    return true if achada['vale_ate'].blank?

    Time.zone.parse(achada['vale_ate'].to_s)&.future? || false
  rescue ArgumentError
    false
  end

  # Em análise muda a qualquer momento: não fica guardada.
  def guardar(lidos)
    Rails.cache.write(chave, lidos, expires_in: VALIDADE) unless situacao_de(lidos) == :em_analise
  end

  def guardados
    Rails.cache.read(chave)
  end

  # O acesso entra na chave: outra corretora, ou outro login, tem outra lista.
  def chave
    "#{CACHE}#{@acesso.id}:#{@acesso.updated_at.to_i}:#{@cnpj}"
  end
end
