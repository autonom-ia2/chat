# O transporte do `Akad::Cliente` (#3967): monta e executa a requisição, traduz a resposta em um dos códigos de
# `Akad::Codigos::TODOS` e escreve a linha de log. Não conhece o que cada chamada devolve (o `Cliente` recorta).
#
# O endereço (homologação ou produção) e as chaves da integração são da instalação e vêm só do ambiente; sem eles nada é
# chamado. O usuário e a senha são da corretora. O log leva nome, status e ms: nunca URL, corpo, cabeçalho nem a mensagem
# da exceção. A recusa (4xx) leva também o `traceId` e o código, o campo e a mensagem de cada erro, com os dígitos mascarados e
# o texto cortado (#4017): sem isso, o 400 da emissão não diz o que faltou.
#
# A conferência do acesso roda dentro da requisição da tela (Rack::Timeout de 15 s) e só faz o login: no pior caso,
# 2 x ABERTURA + ENVIO + login (2 + 2 + 2 + 8 = 14 s: o `open_timeout` vale uma vez para o TCP e outra para o TLS). `max_retries = 0`:
# o Net::HTTP repetiria sozinho um GET que estourou a leitura.
class Autonomia::Seguradoras::Akad::Requisicao
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  Erro = Autonomia::Seguradoras::Akad::Erro
  Universal = Autonomia::Seguradoras::Universal::Cliente

  # As duas primeiras distinguem a instalação (`instalacao`).
  CONFIGURACAO = %w[AKAD_API_URL AKAD_CLIENT_ID AKAD_CLIENT_SECRET AKAD_CHAVE_DE_ASSINATURA].freeze

  ABERTURA = 2
  ENVIO = 2
  # Em homologação (16/12/2026): login 1 s, lista de empresas e análise 6 a 7 s, cotação 2 a 5 s, minuta 4 s,
  # emissão 10 a 11 s. A emissão espera bem mais que isso: desistir cedo deixa sem saber se a apólice saiu.
  LEITURA = { login: 8, corretora: 15, empresas: 25, analise: 30, cotar: 30, minuta: 20, arquivo: 20,
              propor: 20, emitir: 60, apolice: 15, boletos: 15, garantias: 25 }.freeze
  METODOS = { get: Net::HTTP::Get, post: Net::HTTP::Post }.freeze
  JSON_SIMPLES = 'application/json; charset=UTF-8'.freeze
  # A cotação e a emissão pedem a versão 2.0; o cadastro da empresa recusa essa mesma versão.
  JSON_V2 = 'application/json;v=2.0'.freeze
  # A lista de cotações, que é uma consulta sem corpo, também pede a versão no Content-Type.
  JSON_V3 = 'application/json;v=3.0'.freeze
  CHAVE_DA_ASSINATURA = 'Ocp-Apim-Subscription-Key'.freeze
  CLIENTE_DA_AKAD = 'digital_argo'.freeze
  STATUS_SEM_PERMISSAO = [401, 403].freeze
  STATUS_INVALIDO = [400, 404, 409, 422].freeze
  # O `error` do 400 do login (OAuth 2.0): usuário ou senha errados. Os outros são configuração nossa.
  LOGIN_RECUSADO = 'invalid_grant'.freeze
  CAMPO_DO_CNPJ = 'PersonalData.Identity'.freeze
  CODIGO_DO_SEGURADO = 202
  CODIGO_JA_EMITIDA = 14
  # O tamanho máximo de cada mensagem de erro no log da recusa.
  MOTIVO = 160
  CONFLITO = 409
  # Toda falha que a rede ou a leitura da resposta pode dar. Escapar daqui esconderia de quem chama que o pedido pode ter sido feito.
  # `ArgumentError` é o cabeçalho de resposta malformado (um CR solto), que sai assim do Net::HTTP.
  FALHAS = [*Universal::FALHAS_DE_REDE, SystemCallError, IOError, OpenSSL::SSL::SSLError, Zlib::Error, Net::WriteTimeout,
            Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, ArgumentError].uniq.freeze
  # Onde a Akad guarda os PDFs. Outro endereço não é baixado.
  ARMAZENAMENTO = '.blob.core.windows.net'.freeze
  ARQUIVO_MAXIMO = 10.megabytes

  def self.variavel!(nome)
    valor = ENV.fetch(nome, '').strip
    return valor unless valor.empty?

    Rails.logger.warn("[autonomia][akad] configuracao_ausente nome=#{nome}")
    raise Erro, Codigos::INDISPONIVEL
  end

  # Confere tudo o que a instalação precisa ter, mesmo com o Bearer guardado: sem as chaves, nada é chamado. -> o que distingue
  # esta instalação de outra, para o Bearer da homologação nunca ir para a produção.
  def self.instalacao
    CONFIGURACAO.map { |nome| variavel!(nome) }.first(2)
  end

  def self.da_api(caminho)
    uri = URI.parse("#{variavel!('AKAD_API_URL').delete_suffix('/')}#{caminho}")
    return uri if uri.is_a?(URI::HTTPS) && uri.host.present?

    Rails.logger.warn('[autonomia][akad] configuracao_invalida nome=AKAD_API_URL')
    raise Erro, Codigos::INDISPONIVEL
  rescue URI::InvalidURIError
    Rails.logger.warn('[autonomia][akad] configuracao_invalida nome=AKAD_API_URL')
    raise Erro, Codigos::INDISPONIVEL
  end

  # -> o corpo do login. A recusa do usuário ou da senha é `ACESSO_RECUSADO`; qualquer outra é `INDISPONIVEL`, para a tela
  # nunca dizer à corretora que a senha dela está errada por causa da nossa configuração. Nunca sai `pode_ter_feito?`: o login
  # acontece no meio de outra chamada, e a falha dele quer dizer que ela nem saiu.
  def login(usuario, senha)
    requisicao = Net::HTTP::Post.new(self.class.da_api('/security/connect/token'))
    requisicao[CHAVE_DA_ASSINATURA] = self.class.variavel!('AKAD_CHAVE_DE_ASSINATURA')
    requisicao.set_form_data('grant_type' => 'password', 'username' => usuario, 'password' => senha,
                             'client_id' => self.class.variavel!('AKAD_CLIENT_ID'),
                             'client_secret' => self.class.variavel!('AKAD_CLIENT_SECRET'))
    resposta = executar(:login, requisicao)
    return lido(resposta.body) if sucesso?(resposta)
    raise Erro, Codigos::ACESSO_RECUSADO if corpo_do(resposta.body)['error'] == LOGIN_RECUSADO

    raise Erro, Codigos::INDISPONIVEL
  rescue Erro => e
    raise Erro, e.codigo
  end

  # `opcoes`: `corpo` (vai como JSON) e `tipo` (o Content-Type; sem ele, `JSON_SIMPLES`).
  def pedir(nome, metodo, caminho, bearer, opcoes = {})
    requisicao = METODOS.fetch(metodo).new(self.class.da_api(caminho))
    requisicao[CHAVE_DA_ASSINATURA] = self.class.variavel!('AKAD_CHAVE_DE_ASSINATURA')
    requisicao['Authorization'] = "Bearer #{bearer}"
    requisicao['Client-Id'] = CLIENTE_DA_AKAD
    requisicao['Accept'] = 'application/json'
    requisicao['Content-Type'] = opcoes.fetch(:tipo, JSON_SIMPLES) if opcoes.any?
    requisicao.body = JSON.generate(opcoes[:corpo]) if opcoes.key?(:corpo)
    resposta = executar(nome, requisicao)
    conferir!(nome, resposta)
    lido(resposta.body)
  end

  # -> os bytes do PDF. O endereço vem na resposta da Akad: só https no armazenamento dela, sem levar o login junto. Lê em
  # pedaços e para no teto, para um arquivo enorme não ocupar a memória do worker.
  def pdf(endereco)
    uri = do_armazenamento!(endereco)
    bytes = ''.b
    resposta = executar(:arquivo, Net::HTTP::Get.new(uri)) do |chegando|
      chegando.read_body do |pedaco|
        bytes << pedaco
        raise Erro, Codigos::INDISPONIVEL if bytes.bytesize > ARQUIVO_MAXIMO
      end
    end
    return bytes if sucesso?(resposta) && bytes.start_with?('%PDF-'.b)

    raise Erro, Codigos::INDISPONIVEL
  end

  private

  def do_armazenamento!(endereco)
    uri = URI.parse(endereco.to_s)
    return uri if uri.is_a?(URI::HTTPS) && uri.host.to_s.end_with?(ARMAZENAMENTO)

    raise Erro, Codigos::INDISPONIVEL
  rescue URI::InvalidURIError
    raise Erro.new(Codigos::INDISPONIVEL), cause: nil
  end

  # Quem diz se o pedido pode ter chegado é a FASE, não o tipo do erro: o TLS também falha na leitura, com o pedido já
  # entregue. Com a conexão aberta, qualquer falha é `pode_ter_feito`. `cause: nil`: a mensagem de uma resposta ou de um cabeçalho
  # malformado cita a linha recebida, e a causa de um erro vai junto para o Sentry.
  def executar(nome, requisicao, &)
    inicio = Time.current
    aberta = false
    resposta = http(nome, requisicao.uri).start do |conexao|
      aberta = true
      conexao.request(requisicao, &)
    end
    anotar(nome, resposta.code, inicio)
    resposta
  rescue *FALHAS
    anotar(nome, 'sem_resposta', inicio)
    raise Erro.new(Codigos::INDISPONIVEL, pode_ter_feito: aberta), cause: nil
  end

  def http(nome, uri)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = ABERTURA
    http.write_timeout = ENVIO
    http.read_timeout = LEITURA.fetch(nome)
    http.max_retries = 0
    # O padrão aceita a resposta cortada no meio, e o cliente receberia uma apólice ou um boleto pela metade.
    http.ignore_eof = false
    http
  end

  def sucesso?(resposta)
    resposta.code.to_i.between?(200, 299)
  end

  def conferir!(nome, resposta)
    return if sucesso?(resposta)

    status = resposta.code.to_i
    raise Erro, Codigos::SEM_PERMISSAO if STATUS_SEM_PERMISSAO.include?(status)
    raise recusa(nome, status, resposta.body) if STATUS_INVALIDO.include?(status)

    raise Erro.new(Codigos::INDISPONIVEL, pode_ter_feito: true)
  end

  # O 4xx de pedido inválido, decidido pelo campo e pelo código que a Akad aponta, nunca pelo texto da mensagem. O 409 e o
  # 4xx sem motivo legível não provam que nada foi feito. Na emissão só prova a recusa de quem pede a garantia, sozinha: a Akad
  # também manda erro interno dela como 400 com `errors` preenchido, até no campo do CNPJ.
  def recusa(nome, status, texto)
    corpo = corpo_do(texto)
    erros = corpo['errors']
    erros = erros.is_a?(Array) ? erros.grep(Hash) : []
    anotar_recusa(nome, status, corpo['traceId'], erros)
    codigo = codigo_da_recusa(nome, erros)
    duvidosa = nome == :emitir && erros.pluck('code').uniq != [CODIGO_DO_SEGURADO]
    Erro.new(codigo, campos: erros.filter_map { |erro| erro['field'].presence },
                     pode_ter_feito: status == CONFLITO || erros.empty? || duvidosa)
  end

  # O código 14 só foi visto na emissão; em outra chamada ele pode querer dizer outra coisa.
  def codigo_da_recusa(nome, erros)
    codigos = erros.pluck('code')
    return Codigos::JA_EMITIDA if nome == :emitir && codigos.include?(CODIGO_JA_EMITIDA)
    return Codigos::SEGURADO_NAO_ACEITO if codigos.include?(CODIGO_DO_SEGURADO)
    return Codigos::CNPJ_NAO_ENCONTRADO if erros.pluck('field').include?(CAMPO_DO_CNPJ)

    Codigos::PEDIDO_INVALIDO
  end

  # `cause: nil`: a mensagem do parser traz um pedaço da resposta, e a causa de um erro vai junto para o Sentry.
  def lido(texto)
    JSON.parse(em_utf8!(texto))
  rescue JSON::ParserError
    raise Erro.new(Codigos::INDISPONIVEL, pode_ter_feito: true), cause: nil
  end

  def corpo_do(texto)
    corpo = JSON.parse(em_utf8!(texto))
    corpo.is_a?(Hash) ? corpo : {}
  rescue JSON::ParserError
    {}
  end

  # O byte inválido passaria pelo parser e estouraria depois, longe daqui.
  def em_utf8!(texto)
    corpo = texto.to_s.dup.force_encoding(Encoding::UTF_8)
    corpo.valid_encoding? ? corpo : raise(JSON::ParserError)
  end

  def anotar_recusa(nome, status, rastro, erros)
    motivos = erros.map { |erro| "#{limpo(erro['code'])}/#{limpo(erro['field'])}: #{limpo(erro['message'].to_s.tr('0-9', '#'))}" }
    Rails.logger.warn("[autonomia][akad] recusa chamada=#{nome} status=#{status} trace=#{limpo(rastro)} " \
                      "erros=#{motivos.join(' | ').presence || 'nenhum'}")
  end

  # Numa linha só e curto: o que vem da Akad não abre linha nova no log.
  def limpo(valor)
    valor.to_s.squish.truncate(MOTIVO)
  end

  def anotar(nome, status, inicio)
    ms = ((Time.current - inicio) * 1000).round
    Rails.logger.info("[autonomia][akad] chamada=#{nome} status=#{status} ms=#{ms}")
  end
end
