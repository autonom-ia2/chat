# QUEM PEDE A GARANTIA (#3967): o nome e o endereço que a Akad exige de quem vai receber a apólice. De órgão e empresa, os
# dados públicos do CNPJ (BrasilAPI, depois OpenCNPJ), que também dizem se é do setor público. De pessoa, só no recursal, o
# nome e o CEP que o cliente informou. Nada disto vai ao modelo, fora o nome.
class Autonomia::Agents::Tools::Native::SeguroGarantia::QuemPede
  ClienteHttp = Autonomia::FerramentasProntas::ClienteHttp
  Provedor = Autonomia::FerramentasProntas::Provedor
  EnderecoDoCep = Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep

  BRASIL_API = 'brasilapi.com.br'.freeze
  OPEN_CNPJ = 'api.opencnpj.org'.freeze
  PRAZO = 5
  PRAZO_TOTAL = 11
  # A checagem do órgão (#3991) é só um aviso, antes da seguradora: com as fontes lentas, desiste logo, e a cotação ainda tem a janela
  # da voz para buscar quem pede.
  PRAZO_DO_AVISO = 2
  PRAZO_TOTAL_DO_AVISO = 4
  VALIDADE = 1.day
  # v2 (#3991): com `administracao_publica`.
  CACHE = 'autonomia:garantia:quem_pede:v2:'.freeze
  SEM_NUMERO = 'SN'.freeze
  # A tabela de natureza jurídica da Receita: o grupo 1 é a administração pública; empresa pública e sociedade de economia
  # mista contratam por licitação.
  ADMINISTRACAO_PUBLICA = '1'.freeze
  ESTATAIS = %w[2011 2038].freeze
  OBRIGATORIOS = %w[nome cep logradouro bairro cidade uf].freeze

  # O CNPJ não existe nas fontes, ou veio sem o endereço.
  class NaoEncontrado < StandardError; end
  # As fontes não responderam.
  class Indisponivel < StandardError; end

  # "1131133000" -> "(11) 3113 3000", como a Akad documenta. Também é o formato do telefone de quem conversa na emissão (#4017).
  def self.telefone(valor)
    digitos = valor.to_s.delete('^0-9')
    return '' unless [10, 11].include?(digitos.length)

    "(#{digitos[0, 2]}) #{digitos[2..-5]} #{digitos[-4..]}"
  end

  # O número do WhatsApp da conversa, para o segurado sem telefone na Receita (#4017). Só o do Brasil (+55); outro sai vazio, e a
  # Akad recusa a emissão como antes.
  def self.da_conversa(conversa)
    digitos = conversa.contact&.phone_number.to_s.delete('^0-9')
    digitos.start_with?('55') && [12, 13].include?(digitos.length) ? telefone(digitos[2..]) : ''
  end

  # O CNPJ é de um órgão da administração pública (grupo 1 da natureza jurídica)? -> o nome dele, ou nil. Serve para perceber o CNPJ de
  # quem pede dado no lugar do da empresa que contrata (#3991): estatal não conta, porque ela também é contratada. É só um aviso: sem
  # resposta das fontes, nil, e a conversa segue sem ele.
  def self.orgao_publico(agent:, cnpj:)
    new(agent: agent, garantia: { 'documento_de_quem_pede' => cnpj }).orgao_publico
  end

  def initialize(agent:, garantia:)
    @agent = agent
    @garantia = garantia
  end

  # -> Hash: 'documento', 'nome', 'publico', 'cep', 'logradouro', 'numero', 'complemento', 'bairro', 'cidade', 'uf',
  # 'telefone'. Sem e-mail, de propósito: com ele, a Akad poderia escrever ao órgão.
  def buscar(pessoa:)
    dados = pessoa ? da_pessoa : do_cnpj
    raise NaoEncontrado if dados.values_at(*OBRIGATORIOS).any?(&:blank?)

    dados.merge('documento' => documento, 'cep' => "#{dados['cep'][0, 5]}-#{dados['cep'][5, 3]}",
                'numero' => dados['numero'].presence || SEM_NUMERO)
  end

  def orgao_publico
    dados = do_cnpj(prazo: PRAZO_DO_AVISO, total: PRAZO_TOTAL_DO_AVISO)
    dados['nome'] if dados['administracao_publica']
  rescue NaoEncontrado, Indisponivel
    nil
  end

  private

  def documento
    @garantia.fetch('documento_de_quem_pede')
  end

  def da_pessoa
    endereco = EnderecoDoCep.buscar(agent: @agent, cep: @garantia['cep_de_quem_pede'])
    raise NaoEncontrado if endereco.nil?

    # Cidade de CEP único vem sem rua nem bairro: a Akad exige os dois, e o nome da cidade é o que se sabe.
    { 'nome' => @garantia['nome_de_quem_pede'], 'publico' => false, 'cep' => @garantia['cep_de_quem_pede'],
      'logradouro' => endereco['logradouro'] || endereco['cidade'], 'bairro' => endereco['bairro'] || endereco['cidade'],
      'numero' => @garantia['numero_de_quem_pede'], 'cidade' => endereco['cidade'], 'uf' => endereco['uf'] }
  end

  def do_cnpj(prazo: PRAZO, total: PRAZO_TOTAL)
    Rails.cache.fetch("#{CACHE}#{documento}", expires_in: VALIDADE) { consultar(prazo, total) }
  end

  # A reserva também responde depois do "não encontrado": a primeira fonte pode estar atrasada.
  def consultar(prazo, total)
    cliente = ClienteHttp.new(hosts: [BRASIL_API, OPEN_CNPJ], prazo_final: ClienteHttp.agora + total, conta: @agent.account_id)
    achado, erro = tentar { da_brasil_api(cliente.get_json(BRASIL_API, "/api/cnpj/v1/#{documento}", prazo: prazo)) }
    achado, reserva = tentar { da_open_cnpj(cliente.get_json(OPEN_CNPJ, "/#{documento}", prazo: prazo)) } if achado.nil?
    return achado if achado

    raise [erro, reserva].any?(Provedor::NaoEncontrado) ? NaoEncontrado : Indisponivel
  end

  def tentar
    [yield, nil]
  rescue Provedor::Falha, Provedor::NaoEncontrado => e
    [nil, e]
  end

  def da_brasil_api(dado)
    comum(dado, tipo_da_rua: 'descricao_tipo_de_logradouro').merge('telefone' => self.class.telefone(dado['ddd_telefone_1']))
  end

  def da_open_cnpj(dado)
    comum(dado, tipo_da_rua: 'tipo_logradouro')
  end

  def comum(dado, tipo_da_rua:)
    raise Provedor::Falha, 'resposta_invalida' unless dado.is_a?(Hash) && dado['razao_social'].present?

    natureza = dado['codigo_natureza_juridica'].to_s.delete('^0-9')
    raise Provedor::Falha, 'resposta_invalida' if natureza.blank?

    orgao = natureza.start_with?(ADMINISTRACAO_PUBLICA)
    { 'nome' => dado['razao_social'].squish, 'publico' => orgao || ESTATAIS.include?(natureza), 'administracao_publica' => orgao,
      'logradouro' => [dado[tipo_da_rua], dado['logradouro']].compact_blank.join(' ') }.merge(endereco(dado))
  end

  def endereco(dado)
    { 'cep' => cep(dado['cep']), 'numero' => dado['numero'].to_s.squish,
      'complemento' => dado['complemento'].to_s.squish, 'bairro' => dado['bairro'].to_s.squish,
      'cidade' => dado['municipio'].to_s.squish, 'uf' => dado['uf'].to_s }
  end

  # A BrasilAPI às vezes manda número, sem o zero da frente. Sem CEP, fica vazio: a Akad não pode receber um inventado.
  def cep(valor)
    digitos = valor.to_s.delete('^0-9')
    digitos.empty? ? '' : digitos.rjust(8, '0')
  end
end
