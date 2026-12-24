# O que as perguntas pagas sobre o PDF de um seguro têm em comum (#4030, #4146): a IA da conta, o registro de uso, a lista de
# falhas e a trava da conta são os da leitura dos dados (Carteira::Leitor::Campos). Cada filha tem a sua FEATURE, o seu texto
# (INSTRUCTIONS), o seu esquema (SCHEMA, com a lista em LISTA) e a conferência dela. A nova tentativa é a do job
# (Carteira::LerCoberturasJob), e só ela.
class Carteira::Coberturas::Pergunta
  include Carteira::Leitor::Reservado

  LEITURA = Carteira::Leitor::Campos
  TOKENS = Carteira::Leitor::Tokens
  # O dobro de páginas da leitura dos dados.
  TIMEOUT = 180
  MAX_OUTPUT_TOKENS = 24_000
  MAXIMO_DO_TRECHO = 600

  # A resposta não coube: tentar de novo daria o mesmo, e é paga.
  Cortada = Class.new(StandardError)

  FalhouPago = LEITURA::FalhouPago

  def initialize(account:, cliente: nil)
    @account = account
    @cliente = cliente
  end

  private

  # -> a resposta do modelo, no esquema. Levanta Cortada, ou Desligada, SemIa e Falhou (as de Carteira::Leitor::Campos).
  def resposta_do_modelo(paginas, documento)
    raise LEITURA::Desligada unless Carteira::Coberturas.liberada?(@account)

    @cliente ||= cliente_da_conta
    perguntar(paginas, documento)
  end

  def cliente_da_conta
    credencial = Autonomia::Prospecting::AiCredential.new(account: @account).resolve
    raise LEITURA::SemIa if credencial.blank?

    Crm::Ai::ResponsesClient.new(credential: credencial, feature: self.class::FEATURE, account: @account, max_retries: 0,
                                 log_so_tipo_e_status: true)
  end

  def perguntar(paginas, documento)
    resposta = JSON.parse(chamar(paginas, documento))
    resposta.is_a?(Hash) && resposta[self.class::LISTA].is_a?(Array) ? resposta : raise(FalhouPago, 'fora_do_esquema')
  rescue *LEITURA::FALHAS_DA_CHAMADA => e
    raise Cortada if e.try(:incomplete_reason).present?

    # Só a classe: a mensagem pode trazer o texto da apólice.
    raise LEITURA.falha(e), e.class.name
  end

  def chamar(paginas, documento)
    entrada = { segurado_documento: documento, paginas: paginas.map { |pagina| { numero: pagina.numero, texto: pagina.texto } } }.to_json
    saida = @cliente.create(model: LEITURA::MODEL, instructions: self.class::INSTRUCTIONS, input: entrada, schema: self.class::SCHEMA,
                            reasoning_effort: LEITURA::EFFORT, timeout: TIMEOUT, max_output_tokens: MAX_OUTPUT_TOKENS)
    raise Cortada if saida[:incomplete_reason].present?

    saida[:text].to_s
  end

  # { número da página => a conferência só dela }.
  def ancoras_de(paginas)
    paginas.to_h { |pagina| [pagina.numero, Carteira::Leitor::Ancora.new([pagina])] }
  end
end
