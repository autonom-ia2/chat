# Cliente HTTP da API v2 da Justos para corretoras (#3273). Só transporte: entra com o acesso da corretora, faz a
# chamada (`Justos::Requisicao`, que traduz o status em um dos códigos de `Justos::Codigos::TODOS`) e devolve SÓ os
# campos que o agente usa (`Justos::Recortes`: a cotação traz comissão e o nome do dono do CPF). Quem decide o que fazer
# com o erro é quem chama.
#
# Entrar: o serviço do parceiro assina o token (`JUSTOS_TOKEN_URL`), e o login da corretora (`brokerId` + CNPJ) troca
# esse token pelo Bearer, que vale 60 min na Justos e fica guardado 50 min por conta. O 401/403 com o Bearer guardado
# não processou nada: o cliente apaga o guardado, entra de novo uma vez e repete a chamada (não é repetição de rede).
#
# O log tem uma linha por chamada (nome, status e ms) e nunca leva URL (a placa e o CPF vão no caminho), corpo,
# cabeçalho (o Bearer), credencial nem a mensagem de exceção. Os endereços que não são públicos vêm só do ambiente.
class Autonomia::Seguradoras::Justos::Cliente
  Codigos = Autonomia::Seguradoras::Justos::Codigos
  Requisicao = Autonomia::Seguradoras::Justos::Requisicao
  Recortes = Autonomia::Seguradoras::Justos::Recortes

  FORNECEDOR = 'justos'.freeze
  ANUAL = 'annual'.freeze
  VALIDADE_DO_BEARER = 50.minutes
  # Separação de domínio do resumo do acesso na chave do Bearer: a chave do HMAC é derivada só para isto.
  DOMINIO_DO_ACESSO = 'justos/acesso'.freeze
  CHAVE_DO_BEARER = 'autonomia:justos:bearer:v1:'.freeze
  # A lista de seguradoras (renovação) é a mesma para toda corretora: a chave não leva conta nem credencial.
  CHAVE_DAS_SEGURADORAS = 'autonomia:justos:seguradoras:v1'.freeze
  VALIDADE_DAS_SEGURADORAS = 1.day
  PDF_MAXIMO = 10.megabytes
  INICIO_DO_PDF = '%PDF-'.b.freeze

  # `status`: o status HTTP da resposta recusada (só no 4xx de pedido inválido), o código que a nota da equipe pode levar
  # sem dado pessoal; nil quando o pedido nem saiu ou a falha é de rede. `erro_da_seguradora`: o campo `error` do corpo
  # do mesmo 4xx, o código de máquina da Justos (`proposal_already_exists_for_chassis`), lido pelo campo e nunca pelo
  # texto; o `context` do corpo (traz chassi e dados do carro) nunca é guardado.
  class Erro < StandardError
    attr_reader :codigo, :mensagem_da_seguradora, :status, :erro_da_seguradora

    def initialize(codigo, mensagem_da_seguradora: nil, status: nil, erro_da_seguradora: nil)
      super(codigo)
      @codigo = codigo
      @mensagem_da_seguradora = mensagem_da_seguradora
      @status = status
      @erro_da_seguradora = erro_da_seguradora
    end
  end

  # O cliente do acesso gravado do agente: as colunas cifradas pelo mapa do fornecedor (`login` -> `broker_id`,
  # `senha` -> `cnpj`), com a conta para guardar o Bearer.
  def self.do_acesso(acesso)
    raise ArgumentError, 'acesso de outro fornecedor' unless acesso.seguradora == FORNECEDOR

    valores = Autonomia::Seguradoras::Fornecedores.campos(FORNECEDOR).to_h do |campo|
      [campo[:nome].to_sym, acesso.public_send(campo[:coluna])]
    end
    new(account_id: acesso.account_id, **valores)
  end

  # Sem `account_id` (a conferência do acesso na tela), o Bearer nunca é guardado.
  def initialize(broker_id:, cnpj:, account_id: nil, leitura: Requisicao::LEITURA)
    @account_id = account_id
    @broker_id = broker_id.to_s
    @cnpj = cnpj.to_s.upcase.delete('^A-Z0-9')
    @requisicao = Requisicao.new(leitura: leitura)
  end

  # -> o Bearer. `cache: false` força o login real (a conferência do acesso).
  def entrar(cache: true)
    guardar = cache && @account_id.present?
    guardado = guardar ? Rails.cache.read(chave_do_bearer) : nil
    @bearer_do_cache = guardado.present?
    return @bearer = guardado if @bearer_do_cache

    @bearer = novo_bearer
    Rails.cache.write(chave_do_bearer, @bearer, expires_in: VALIDADE_DO_BEARER) if guardar
    @bearer
  end

  # -> { 'manufacturing_year', 'model_year', 'brand', 'model', 'fipes_info' => [{ 'fipe_code', 'description',
  # 'fipe_price' }], 'identificadores' => { 'placa', 'chassi' } } (os dois só para `dados_pessoais`, `Recortes.veiculo`).
  # Placa ou chassi que a Justos não acha: `NAO_ENCONTRADO`.
  def veiculo_por_placa(placa)
    Recortes.veiculo(autenticada(:veiculo, :get, "/brokers/vehicle/plate/#{Requisicao.segmento!(placa)}", nao_encontrado: true))
  end

  def veiculo_por_chassi(chassi)
    Recortes.veiculo(autenticada(:veiculo, :get, "/brokers/vehicle/chassis/#{Requisicao.segmento!(chassi)}", nao_encontrado: true))
  end

  # -> { 'nome', 'nascimento' (Date ou nil), 'sexo' ('M', 'F' ou nil) }. CPF que a Justos não acha: `NAO_ENCONTRADO`.
  def pessoa(cpf)
    digitos = Requisicao.segmento!(cpf.to_s.delete('^0-9'))
    Recortes.pessoa(autenticada(:pessoa, :get, "/brokers/user/personal-information/#{digitos}", nao_encontrado: true))
  end

  # -> [{ 'codigo', 'nome' }]. Guardada por um dia; a falha levanta e não fica guardada, e a lista vazia conta como
  # falha, para um dia inteiro não responder "nenhuma seguradora".
  def seguradoras
    Rails.cache.fetch(CHAVE_DAS_SEGURADORAS, expires_in: VALIDADE_DAS_SEGURADORAS) do
      Recortes.seguradoras(autenticada(:seguradoras, :get, '/brokers/insurer'))
    end
  end

  # -> { 'quote_id', 'opcoes' => { peril => [{ 'slug', 'coverage_amount', 'deductible' }] }, 'plans' => [{ 'name',
  # 'coverages_selected' }], 'expiration_date' } (`Recortes.cotacao`).
  def cotar(corpo)
    Recortes.cotacao(autenticada(:cotar, :post, '/brokers/quote', corpo: corpo))
  end

  # Só lê (a Justos não grava nada): -> o anual fatiado `{ 'total', 'installments' => [{ 'months', 'amount',
  # 'total_amount' }] }`. Quem chama monta o preço (`SeguroAuto::Precos.de`).
  #
  # `reentrar: false` (os preços em paralelo, R-P22; T12 correção 1): só usa o Bearer de quem já entrou, na thread que
  # chamou `entrar`. Não apaga nem grava o guardado e não troca o Bearer deste cliente, então várias threads podem
  # chamar ao mesmo tempo; o 401/403 sobe como `ACESSO_RECUSADO` para quem chama decidir. Sem ter entrado antes é erro
  # de programação.
  def precificar(quote_id, selecao, reentrar: true)
    destino = "/brokers/quote/#{Requisicao.segmento!(quote_id)}/pricing"
    opcoes = { corpo: { 'coverages_selected' => selecao } }
    Recortes.preco_anual(reentrar ? autenticada(:precificar, :post, destino, **opcoes) : so_com_o_bearer(:precificar, :post, destino, opcoes))
  end

  # Grava o plano da cotação como ANUAL (sem `policy_type` a Justos grava mensal em silêncio). A resposta que não volta
  # anual é falha: o PDF e a proposta sairiam mensais.
  def gravar_anual(quote_id, selecao)
    resposta = Recortes.hash!(autenticada(:gravar, :put, "/brokers/quote/#{Requisicao.segmento!(quote_id)}/coverages",
                                          corpo: { 'coverages_selected' => selecao, 'policy_type' => ANUAL }))
    raise Erro, Codigos::INDISPONIVEL unless resposta['policy_type'] == ANUAL

    true
  end

  # -> os bytes do PDF da cotação (o último plano gravado). Sem plano gravado a Justos responde 500.
  def pdf_da_cotacao(quote_id)
    endereco = Requisicao.com_consulta(Requisicao.variavel!('JUSTOS_PDF_COTACAO_URL'), id: Requisicao.segmento!(quote_id))
    bytes = autenticada(:pdf, :get, endereco, formato: :pdf).to_s.b
    raise Erro, Codigos::INDISPONIVEL unless bytes.start_with?(INICIO_DO_PDF) && bytes.bytesize <= PDF_MAXIMO

    bytes
  end

  # A proposta (a Justos manda o PDF dela por e-mail). Só anual e com o número de parcelas inteiro: outra coisa é erro de
  # programação, recusado antes da chamada. O 2xx é a proposta feita: o corpo não é lido, para uma resposta estranha
  # não virar "falhou" depois de a proposta existir.
  def propor(corpo)
    raise ArgumentError, 'a proposta da Justos é só anual' unless corpo['policy_type'] == ANUAL
    raise ArgumentError, 'installments precisa ser inteiro' unless corpo['installments'].is_a?(Integer)

    autenticada(:propor, :post, '/brokers/quote/convert-formal-quote', corpo: corpo, formato: :bruto)
    true
  end

  # -> o link do aplicativo (`app_download_url`), só https. Antes da proposta a Justos responde 404.
  def link_do_app(quote_id)
    corpo = Recortes.hash!(autenticada(:link, :get, "/brokers/quote/#{Requisicao.segmento!(quote_id)}/checkout-link"))
    endereco = corpo['app_download_url'].to_s
    raise Erro, Codigos::INDISPONIVEL unless Requisicao.https?(endereco)

    endereco
  end

  private

  def novo_bearer
    endereco_do_token = Requisicao.com_consulta(Requisicao.variavel!('JUSTOS_TOKEN_URL'), iss: Requisicao.iss)
    token = Recortes.token!(@requisicao.parceiro(:token, endereco_do_token))
    corpo = { 'token' => token, 'brokerId' => @broker_id, 'cpf_cnpj' => @cnpj }
    Recortes.token!(@requisicao.pedir(:login, :post, Requisicao.da_api('/brokers/auth/api-token'), { corpo: corpo }))
  end

  # A chamada com o Bearer. `destino`: caminho da API ou URI pronta. O 401/403 com o Bearer guardado entra de novo uma
  # vez e repete; o segundo 401/403, ou o primeiro com Bearer novo, é `ACESSO_RECUSADO`. O 401/403 `invalid_partner` já
  # sai como `INDISPONIVEL` (#3277) e não entra de novo: o token do parceiro só vale no login, que falharia igual.
  def autenticada(nome, metodo, destino, **opcoes)
    entrar if @bearer.nil?
    pedir_com_bearer(nome, metodo, destino, opcoes)
  rescue Erro => e
    raise unless e.codigo == Codigos::ACESSO_RECUSADO && @bearer_do_cache

    Rails.cache.delete(chave_do_bearer)
    entrar
    pedir_com_bearer(nome, metodo, destino, opcoes)
  end

  def so_com_o_bearer(nome, metodo, destino, opcoes)
    raise ArgumentError, 'entre antes de chamar sem reentrar' if @bearer.nil?

    pedir_com_bearer(nome, metodo, destino, opcoes)
  end

  def pedir_com_bearer(nome, metodo, destino, opcoes)
    uri = destino.is_a?(URI::Generic) ? destino : Requisicao.da_api(destino)
    @requisicao.pedir(nome, metodo, uri, opcoes.merge(bearer: @bearer))
  end

  def chave_do_bearer
    chave = Rails.application.key_generator.generate_key(DOMINIO_DO_ACESSO)
    "#{CHAVE_DO_BEARER}#{@account_id}:#{OpenSSL::HMAC.hexdigest('SHA256', chave, "#{@broker_id}:#{@cnpj}").first(32)}"
  end
end
