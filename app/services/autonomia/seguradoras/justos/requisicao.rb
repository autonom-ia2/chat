# O transporte do `Justos::Cliente` (#3273): monta e executa a requisição, traduz o status em um dos códigos de
# `Justos::Codigos::TODOS` e escreve a linha de log. Não conhece o que cada chamada devolve (o `Cliente` recorta).
#
# Prazos: a conferência do acesso roda dentro da requisição da tela (Rack::Timeout de 15 s) e usa só o token do parceiro
# e o login, então o pior caso sem resposta é ABERTURA + token + ABERTURA + login (2 + 3 + 2 + 4 = 11 s). O
# `open_timeout` do Net::HTTP vale para a conexão TCP e o handshake SSL juntos; o `read_timeout` vale por leitura.
# `max_retries = 0` em todas: o Net::HTTP repetiria uma vez um GET ou PUT que estourou a leitura, dobrando a espera, e o
# PUT grava o plano. As outras chamadas rodam no turno do agente, em job.
class Autonomia::Seguradoras::Justos::Requisicao
  Codigos = Autonomia::Seguradoras::Justos::Codigos

  API_PADRAO = 'https://api.justos.com.br'.freeze
  ISS_PADRAO = 'hub2you'.freeze
  ABERTURA = 2
  LEITURA = { token: 3, login: 4, veiculo: 10, pessoa: 10, seguradoras: 10, cotar: 20, precificar: 8, gravar: 10,
              pdf: 20, propor: 30, link: 10 }.freeze
  METODOS = { get: Net::HTTP::Get, post: Net::HTTP::Post, put: Net::HTTP::Put }.freeze
  MENSAGEM_MAXIMA = 200
  STATUS_RECUSADO = [401, 403].freeze
  # O `error` do 401 quando a Justos recusa o token do parceiro (o nosso emissor), não o login da corretora (#3277).
  ERRO_DO_PARCEIRO = 'invalid_partner'.freeze
  STATUS_INVALIDO = [400, 404, 409, 422].freeze
  # `vehicle_has_modifications`: a Justos não segura carro modificado.
  STATUS_MODIFICADO = 450
  STATUS_NAO_ENCONTRADO = 404
  # A mesma lista de falhas de rede do cliente da Universal (regra do épico: rescue só de erro conhecido).
  FALHAS_DE_REDE = Autonomia::Seguradoras::Universal::Cliente::FALHAS_DE_REDE
  # O que pode ir num pedaço do caminho (placa, chassi, CPF, id da cotação): só letra e dígito ASCII e hífen.
  PERMITIDOS_NO_CAMINHO = [*'0'..'9', *'a'..'z', *'A'..'Z', '-'].to_set.freeze

  # O valor que vai no caminho, conferido antes da chamada; outra coisa é pedido inválido, sem chamar.
  def self.segmento!(valor)
    texto = valor.to_s
    return texto if !texto.empty? && texto.each_char.all? { |caractere| PERMITIDOS_NO_CAMINHO.include?(caractere) }

    raise Autonomia::Seguradoras::Justos::Cliente::Erro, Codigos::PEDIDO_INVALIDO
  end

  # O endereço de uma variável de ambiente obrigatória. Ausente ou que não é http(s): `INDISPONIVEL`, com log só do nome.
  # Query malformada já cai no `URI::InvalidURIError` do parse (o `decode_www_form` do `com_consulta` não levanta depois).
  def self.variavel!(nome)
    uri = URI.parse(ENV.fetch(nome, '').strip)
    return uri if uri.is_a?(URI::HTTP) && uri.host.present?

    ausente!(nome)
  rescue URI::InvalidURIError
    ausente!(nome)
  end

  def self.ausente!(nome)
    Rails.logger.warn("[autonomia][justos] configuracao_ausente nome=#{nome}")
    raise Autonomia::Seguradoras::Justos::Cliente::Erro, Codigos::INDISPONIVEL
  end

  def self.da_api(caminho)
    base = ENV.fetch('JUSTOS_API_URL', '').strip.present? ? variavel!('JUSTOS_API_URL') : URI.parse(API_PADRAO)
    URI.parse("#{base.to_s.delete_suffix('/')}#{caminho}")
  end

  def self.iss
    ENV.fetch('JUSTOS_ISS', '').strip.presence || ISS_PADRAO
  end

  # A URI com os `parametros` na query. O parâmetro que a variável de ambiente já traz com o mesmo nome é trocado, nunca
  # repetido (#3277): o endereço do token gravado com `?iss=hub2you` virava `iss` duplicado, e a Justos recusava o
  # login com `invalid_partner`. Os outros parâmetros da variável ficam.
  def self.com_consulta(uri, parametros)
    novos = parametros.to_h { |nome, valor| [nome.to_s, valor.to_s] }
    mantidos = URI.decode_www_form(uri.query.to_s).reject { |nome, _valor| novos.key?(nome) }
    com = uri.dup
    com.query = URI.encode_www_form(mantidos + novos.to_a)
    com
  end

  def self.https?(endereco)
    uri = URI.parse(endereco.to_s)
    uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def initialize(leitura: LEITURA)
    @leitura = LEITURA.merge(leitura)
  end

  # `opcoes`: `corpo` (vai como JSON), `bearer`, `nao_encontrado` (o 404 é `NAO_ENCONTRADO`, na consulta de veículo e
  # de pessoa, não pedido inválido) e `formato`: `:json` (padrão: o corpo lido), `:pdf` (os bytes) ou `:bruto` (nada:
  # só o status importa).
  def pedir(nome, metodo, uri, opcoes = {})
    formato = opcoes.fetch(:formato, :json)
    resposta = executar(nome, montar(metodo, uri, opcoes[:corpo], opcoes[:bearer], formato))
    conferir!(resposta, opcoes[:nao_encontrado])
    return resposta.body.to_s if formato == :pdf
    return nil if formato == :bruto

    lido(resposta.body)
  end

  # O serviço do parceiro que assina o token: qualquer recusa dele é configuração nossa, não o acesso da corretora,
  # então nunca vira `ACESSO_RECUSADO`.
  def parceiro(nome, uri)
    resposta = executar(nome, montar(:get, uri, nil, nil, :json))
    raise Autonomia::Seguradoras::Justos::Cliente::Erro, Codigos::INDISPONIVEL unless resposta.code.to_i.between?(200, 299)

    lido(resposta.body)
  end

  private

  def montar(metodo, uri, corpo, bearer, formato)
    requisicao = METODOS.fetch(metodo).new(uri)
    requisicao['Accept'] = formato == :pdf ? 'application/pdf' : 'application/json'
    requisicao['Authorization'] = "Bearer #{bearer}" if bearer
    unless corpo.nil?
      requisicao['Content-Type'] = 'application/json'
      requisicao.body = JSON.generate(corpo)
    end
    requisicao
  end

  def executar(nome, requisicao)
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    resposta = http(nome, requisicao.uri).request(requisicao)
    anotar(nome, resposta.code, inicio)
    resposta
  rescue *FALHAS_DE_REDE
    anotar(nome, 'sem_resposta', inicio)
    raise Autonomia::Seguradoras::Justos::Cliente::Erro, Codigos::INDISPONIVEL
  end

  def http(nome, uri)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = ABERTURA
    http.read_timeout = @leitura.fetch(nome)
    http.max_retries = 0
    http
  end

  def conferir!(resposta, nao_encontrado)
    status = resposta.code.to_i
    return if status.between?(200, 299)

    raise recusado(resposta.body) if STATUS_RECUSADO.include?(status)
    raise erro(Codigos::NAO_ENCONTRADO) if nao_encontrado && status == STATUS_NAO_ENCONTRADO
    raise erro(Codigos::VEICULO_MODIFICADO) if status == STATUS_MODIFICADO
    raise invalido(resposta.body, status) if STATUS_INVALIDO.include?(status)

    raise erro(Codigos::INDISPONIVEL)
  end

  # O 401/403. Com `invalid_partner` a configuração é nossa (o token do parceiro): `INDISPONIVEL`, com log, para a tela
  # nunca dizer à corretora que o ID e o CNPJ dela estão errados. Só o campo `error`, lido pelo nome.
  def recusado(texto)
    return erro(Codigos::ACESSO_RECUSADO) unless corpo_do(texto)['error'] == ERRO_DO_PARCEIRO

    Rails.logger.warn("[autonomia][justos] parceiro_recusado erro=#{ERRO_DO_PARCEIRO}")
    erro(Codigos::INDISPONIVEL)
  end

  def erro(codigo, mensagem = nil, status = nil)
    Autonomia::Seguradoras::Justos::Cliente::Erro.new(codigo, mensagem_da_seguradora: mensagem, status: status)
  end

  # O 4xx de pedido inválido: a mensagem curta e o código de máquina (`error`), só os dois campos do corpo.
  def invalido(texto, status)
    corpo = corpo_do(texto)
    Autonomia::Seguradoras::Justos::Cliente::Erro.new(
      Codigos::PEDIDO_INVALIDO, mensagem_da_seguradora: mensagem_do(corpo), status: status, erro_da_seguradora: texto_curto(corpo['error'])
    )
  end

  def lido(texto)
    JSON.parse(texto.to_s)
  rescue JSON::ParserError
    raise erro(Codigos::INDISPONIVEL)
  end

  # O corpo do 4xx como Hash; vazio quando não é JSON de objeto.
  def corpo_do(texto)
    corpo = JSON.parse(texto.to_s)
    corpo.is_a?(Hash) ? corpo : {}
  rescue JSON::ParserError
    {}
  end

  # A mensagem curta da Justos no 4xx (`message` ou `error`), para quem chama decidir se ela vai ao modelo.
  def mensagem_do(corpo)
    texto_curto(corpo['message']) || texto_curto(corpo['error'])
  end

  def texto_curto(valor)
    valor.first(MENSAGEM_MAXIMA) if valor.is_a?(String) && valor.present?
  end

  def anotar(nome, status, inicio)
    ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round
    Rails.logger.info("[autonomia][justos] chamada=#{nome} status=#{status} ms=#{ms}")
  end
end
