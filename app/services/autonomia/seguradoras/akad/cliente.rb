# Cliente HTTP do seguro garantia da Akad (#3967). Só transporte: entra com o usuário e a senha da corretora, faz a chamada
# (`Akad::Requisicao`) e devolve só os campos que o agente usa (`Akad::Recortes`). Quem decide o que fazer com o erro
# (`Akad::Erro`) é quem chama.
#
# O Bearer do login fica guardado por conta até um minuto antes de vencer (`expires_in` do login; sem esse prazo, não é
# guardado). O 401/403 com o Bearer guardado não processou nada: o cliente entra de novo uma vez e repete a
# chamada, menos na emissão, que nunca é repetida.
class Autonomia::Seguradoras::Akad::Cliente
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  Erro = Autonomia::Seguradoras::Akad::Erro
  Requisicao = Autonomia::Seguradoras::Akad::Requisicao
  Recortes = Autonomia::Seguradoras::Akad::Recortes
  PedidoDeEmissao = Autonomia::Seguradoras::Akad::PedidoDeEmissao

  FORNECEDOR = 'akad'.freeze
  CORRETORA = '/partyadmin/api/brokeragefirm'.freeze
  COTACOES = '/quotation/api/quotation/all-limited'.freeze
  EMPRESAS = '/partyAdmin/api/obligee/listTakerByUserLogged'.freeze
  ANALISE = '/rating/api/enterprise-legal-data/brokerage-firm-taker-analysis'.freeze
  COTACAO = '/quotation/api/quotation'.freeze
  PROPOSTA = '/quotation/api/proposal'.freeze
  EMISSAO = '/checkout/api/checkout'.freeze
  APOLICES = '/reports/api/policies/getall'.freeze
  BOLETOS = '/reports/api/policies/installments/NoAut'.freeze
  PARCELAS_MAXIMAS = 12
  COTACOES_POR_PAGINA = 45
  PAGINAS_MAXIMAS = 5
  # Separação de domínio do resumo do acesso na chave do Bearer: a chave do HMAC é derivada só para isto.
  DOMINIO_DO_ACESSO = 'akad/acesso'.freeze
  CHAVE_DO_BEARER = 'autonomia:akad:bearer:v1:'.freeze
  FOLGA_DO_BEARER = 1.minute
  VALIDADE_MAXIMA = 50.minutes
  # Quem entrou, escrito no próprio Bearer.
  USUARIO_NO_BEARER = %w[partyAdminIdentity preferred_username].freeze

  def self.do_acesso(acesso)
    raise ArgumentError, 'acesso de outro fornecedor' unless acesso.seguradora == FORNECEDOR

    new(account_id: acesso.account_id, usuario: acesso.login, senha: acesso.senha)
  end

  # Sem `account_id` (a conferência do acesso na tela), o Bearer nunca é guardado.
  def initialize(usuario:, senha:, account_id: nil)
    @usuario = usuario.to_s.strip
    @senha = senha.to_s
    @account_id = account_id
    @requisicao = Requisicao.new
  end

  # -> o Bearer. `cache: false` força o login real (a conferência do acesso).
  def entrar(cache: true)
    @instalacao = Requisicao.instalacao
    guardar = cache && @account_id.present?
    guardado = guardar ? Rails.cache.read(chave_do_bearer) : nil
    @bearer_do_cache = guardado.present?
    return @bearer = guardado if @bearer_do_cache

    corpo = @requisicao.login(@usuario, @senha)
    @bearer = Recortes.token!(corpo)
    validade = validade_do_bearer(corpo['expires_in'])
    Rails.cache.write(chave_do_bearer, @bearer, expires_in: validade) if guardar && validade.positive?
    @bearer
  end

  # -> a corretora da cotação: `{ 'id', 'nome', 'susep', 'usuario' }`. O número dela na Akad vem do ambiente
  # (`AKAD_CORRETORA_ID`): em homologação só existe a de teste. Antes da produção, com mais de uma corretora, precisa vir do
  # acesso de cada uma (#3967).
  def corretora
    numero = Requisicao.variavel!('AKAD_CORRETORA_ID')
    Recortes.corretora(autenticada(:corretora, :get, "#{CORRETORA}/#{ERB::Util.url_encode(numero)}")).merge('usuario' => usuario_do_bearer)
  end

  # -> a empresa que contrata a garantia, como está no cadastro da corretora na Akad (`Recortes.empresa`), ou nil.
  def empresa(cnpj)
    documento = documento!(cnpj)
    Recortes.empresa(autenticada(:empresas, :get, EMPRESAS), documento)
  end

  # Cadastra a empresa e pede a análise de crédito. -> `{ 'nome', 'situacao', 'motivos' }` (`Recortes.analise`).
  def analisar(cnpj)
    Recortes.analise(autenticada(:analise, :post, ANALISE, corpo: { 'takerIdentity' => documento!(cnpj) }))
  end

  # `corpo`: o pedido no formato da Akad. -> [a cotação recortada, sem a comissão (`Recortes.cotacao`); os dados que a
  # proposta e a emissão devolvem à Akad (`Recortes.para_emitir`)]. O segundo tem dado pessoal: só coluna cifrada.
  def cotar(corpo)
    resposta = autenticada(:cotar, :post, COTACAO, corpo: corpo, tipo: Requisicao::JSON_V2)
    [Recortes.cotacao(resposta), Recortes.para_emitir(resposta)]
  end

  # -> os bytes do PDF da minuta, o rascunho da apólice. `id`: o número inteiro da cotação.
  def minuta(id)
    raise ArgumentError, 'id da cotação precisa ser inteiro' unless id.is_a?(Integer)

    @requisicao.pdf(Recortes.endereco_da_minuta(autenticada(:minuta, :get, "#{COTACAO}/#{id}/quotation-document")))
  end

  # O passo antes da emissão: ainda não contrata nada. `dados`: o `para_emitir` da cotação. -> `{ 'preco', 'parcelas',
  # 'situacao', 'pendente' }`: preço ou parcela que mudou, ou `pendente`, não pode seguir para a emissão.
  def propor(dados, email:, telefone:)
    Recortes.proposta(autenticada(:propor, :post, PROPOSTA, corpo: PedidoDeEmissao.proposta(dados, { email: email, telefone: telefone })))
  end

  # EMITE a apólice e gera a dívida do boleto; a Akad não documenta como desfazer. -> o número do certificado. Uma
  # chamada só, sem nova tentativa nem com o Bearer recusado (o `propor`, logo antes, já o renovou). Com
  # `Erro#pode_ter_feito?` ou `JA_EMITIDA`, a apólice pode existir e o certificado não veio: as consultas abaixo precisam
  # dele, então é a equipe que confere na Akad. Nunca cotar e emitir de novo por cima.
  def emitir(dados, parcelas:, email:, telefone:)
    raise ArgumentError, 'parcelas precisa ser inteiro' unless parcelas.is_a?(Integer) && parcelas.positive?

    corpo = PedidoDeEmissao.emissao(dados, parcelas, { email: email, telefone: telefone })
    entrar if @bearer.nil?
    Recortes.certificado!(@requisicao.pedir(:emitir, :post, EMISSAO, @bearer, { corpo: corpo, tipo: Requisicao::JSON_V2 }))
  rescue Erro => e
    esquecer_bearer if e.codigo == Codigos::SEM_PERMISSAO
    raise
  end

  # -> o número do certificado da cotação que já virou apólice, ou nil. É a saída para a emissão que a Akad não confirmou: a lista
  # não filtra pelo identificador, então lê as cotações da modalidade entre as duas datas, com um dia de folga de cada lado.
  def certificado_da_cotacao(identificador, operacao:, desde:, ate:)
    raise ArgumentError, 'identificador precisa ser texto preenchido' unless identificador.is_a?(String) && identificador.present?

    filtro = { operationCode: operacao, startDate: desde - 1, endDate: ate + 1, take: COTACOES_POR_PAGINA }
    PAGINAS_MAXIMAS.times do |pagina|
      consulta = URI.encode_www_form(filtro.merge(skip: pagina * COTACOES_POR_PAGINA))
      lista = Recortes.lista(autenticada(:garantias, :get, "#{COTACOES}?#{consulta}", tipo: Requisicao::JSON_V3))
      achada = lista.find { |item| item['identifier'] == identificador }
      return Recortes.certificado_emitido(achada) if achada
      return nil if lista.size < COTACOES_POR_PAGINA
    end
    nil
  end

  # -> `{ 'numero', 'situacao', 'arquivo' }` ou nil (`Recortes.apolice`).
  def apolice(certificado)
    Recortes.apolice(autenticada(:apolice, :get, "#{APOLICES}?#{filtro('ByNumber', certificado)}"), certificado)
  end

  # -> `[{ 'parcela', 'valor', 'vencimento', 'situacao', 'arquivo' }]` (`Recortes.boletos`).
  def boletos(certificado)
    Recortes.boletos(autenticada(:boletos, :get, "#{BOLETOS}?#{filtro('number', certificado)}&take=#{PARCELAS_MAXIMAS}"), certificado)
  end

  # -> os bytes do PDF da apólice ou do boleto, pelo `arquivo` de uma das duas consultas acima.
  def arquivo(endereco)
    @requisicao.pdf(endereco)
  end

  private

  # Sem o certificado a lista viria sem filtro, com garantia de outro cliente.
  def filtro(campo, certificado)
    raise ArgumentError, 'certificado precisa ser texto preenchido' unless certificado.is_a?(String) && certificado.present?

    URI.encode_www_form(campo => certificado)
  end

  def autenticada(nome, metodo, caminho, **opcoes)
    entrar if @bearer.nil?
    @requisicao.pedir(nome, metodo, caminho, @bearer, opcoes)
  rescue Erro => e
    raise unless e.codigo == Codigos::SEM_PERMISSAO && @bearer_do_cache

    esquecer_bearer
    entrar
    @requisicao.pedir(nome, metodo, caminho, @bearer, opcoes)
  end

  # A assinatura não é conferida: o Bearer veio do login, por TLS, e daqui só sai quem a Akad diz que entrou.
  def usuario_do_bearer
    dados = JWT.decode(@bearer, nil, false).first
    dados.values_at(*USUARIO_NO_BEARER).find(&:present?) || Recortes.indisponivel!
  rescue JWT::DecodeError
    Recortes.indisponivel!
  end

  def esquecer_bearer
    Rails.cache.delete(chave_do_bearer)
    @bearer = nil
  end

  # Só letras maiúsculas e dígitos: desde julho de 2026 a Receita emite CNPJ com letras. A empresa de teste da Akad em
  # homologação tem CPF, então os dois tamanhos valem.
  def documento!(valor)
    texto = valor.to_s.upcase.delete('^A-Z0-9')
    raise Erro.new(Codigos::PEDIDO_INVALIDO, campos: ['cnpj']) unless [11, 14].include?(texto.length)

    texto
  end

  def validade_do_bearer(segundos)
    return 0.seconds unless segundos.is_a?(Integer)

    [segundos.seconds - FOLGA_DO_BEARER, VALIDADE_MAXIMA].min
  end

  def chave_do_bearer
    chave = Rails.application.key_generator.generate_key(DOMINIO_DO_ACESSO)
    "#{CHAVE_DO_BEARER}#{@account_id}:#{OpenSSL::HMAC.hexdigest('SHA256', chave, JSON.generate([*@instalacao, @usuario, @senha])).first(32)}"
  end
end
