# A leitura de documento com campos (#3707): a foto ou o PDF escaneado de uma CNH, um RG, um documento do carro (CRLV)
# ou um comprovante de endereço vira o tipo do documento e os campos que a venda precisa (nome, CPF, nascimento, placa,
# CEP...), cada um com o grau de certeza. É o que deixa o cliente mandar a foto em vez de ditar o número na ligação.
#
# Uma chamada de visão, no mesmo modelo da descrição de imagem, com saída estruturada (schema): quem lê o campo é o
# modelo, nunca uma lista de padrões. Depois, uma conferência que não depende dele:
#   - CPF com dígito verificador errado, CEP sem 8 dígitos e placa fora do formato caem para certeza baixa (a agente
#     pergunta em vez de conferir);
#   - foto de cartão ou dado bancário nunca tem campo, e nenhum valor que pareça número de cartão é guardado.
#
# O resultado fica no anexo (`meta['documento_lido']`) e é pago uma vez; nunca vai a log. Conta no teto de leituras de
# mídia do dia (Crm::Ai::TetoDaMidia). PDF com camada de texto não é lido aqui (o leitor de mídia já lê o texto); do
# escaneado, só a primeira página, rasterizada como no OCR da base de conhecimento.
class Crm::Ai::LeitorDeDocumento
  CHAVE = 'documento_lido'.freeze
  TIPOS = %w[cnh rg cpf crlv comprovante_de_endereco cartao_ou_dado_bancario outro_documento nao_e_documento].freeze
  CARTAO = 'cartao_ou_dado_bancario'.freeze
  NAO_E_DOCUMENTO = 'nao_e_documento'.freeze
  PROBLEMAS = %w[nenhum reflexo borrado cortado escuro falta_o_verso outro].freeze
  CAMPOS = %w[nome cpf data_nascimento rg numero_cnh validade_cnh placa chassi renavam marca_modelo ano_fabricacao ano_modelo
              cep logradouro numero complemento bairro cidade uf].freeze
  CERTEZAS = %w[alta media baixa].freeze
  BAIXA = 'baixa'.freeze
  MAX_VALOR = 120
  MAX_DESCRICAO = 400
  IMAGENS = %w[image/jpeg image/png image/webp].freeze
  # A página do PDF escaneado, para a visão: A4 a 150 DPI tem ~1240 x 1754 pontos, leve para mandar na ligação.
  DPI_DA_PAGINA = 150
  TIPO_PDF = 'application/pdf'.freeze
  # O cliente está na linha: cada leitura tem prazo curto (segundos), que vale para a página do PDF e para a visão juntas.
  PRAZO = 15

  INSTRUCOES = 'Você lê documentos brasileiros fotografados por clientes para uma corretora de seguros. Lê só o que ' \
               'está na imagem, nunca inventa nem completa.'.freeze
  PEDIDO = <<~PEDIDO.squish.freeze
    Diga que documento é esta imagem, descreva-a e leia os campos dele. Tipos: cnh, rg, cpf, crlv (documento do carro),
    comprovante_de_endereco (conta de luz, água, telefone, banco), cartao_ou_dado_bancario (cartão de crédito ou débito,
    dados de conta bancária, Pix), outro_documento, nao_e_documento (foto de pessoa, carro, paisagem, print qualquer).
    Se for cartao_ou_dado_bancario, devolva campos vazio: nunca leia número de cartão, código de segurança, validade nem
    dado de conta. Nos outros, um item por campo que aparece na imagem, só os da lista, sem repetir: CPF só com os 11
    dígitos; datas como DD/MM/AAAA; placa em maiúsculas, sem hífen; CEP só com os 8 dígitos; UF com duas letras.
    Certeza alta só quando todo caractere do valor está nítido; media quando um caractere pode ser outro; baixa quando
    você está adivinhando parte dele. Se não deu para ler, diga o problema: reflexo, borrado, cortado, escuro,
    falta_o_verso (os dados que faltam estão do outro lado) ou outro; deu para ler, nenhum. A descricao é uma frase
    curta, em português, do que a imagem mostra e do texto que ajuda a entender o pedido (valor, data, produto), sem
    copiar número de cartão, de documento, de conta, código de barras nem chave Pix.
  PEDIDO
  SCHEMA = {
    name: 'documento_lido',
    schema: {
      type: 'object', additionalProperties: false, required: %w[tipo descricao legivel problema campos],
      properties: {
        tipo: { type: 'string', enum: TIPOS },
        descricao: { type: 'string' },
        legivel: { type: 'boolean' },
        problema: { type: 'string', enum: PROBLEMAS },
        campos: {
          type: 'array',
          items: {
            type: 'object', additionalProperties: false, required: %w[nome valor certeza],
            properties: { nome: { type: 'string', enum: CAMPOS }, valor: { type: 'string' }, certeza: { type: 'string', enum: CERTEZAS } }
          }
        }
      }
    }
  }.freeze

  def initialize(account:)
    @account = account
  end

  # -> o documento lido (Hash com 'tipo', 'descricao', 'legivel', 'problema' e 'campos'), já guardado no anexo; nil quando não há o
  # que ler (outro tipo de arquivo, PDF com texto, sem chave, teto do dia) ou a leitura falhou. `prazo`: segundos para
  # tudo, até PRAZO.
  def ler(anexo, prazo: PRAZO)
    guardado = anexo.meta.to_h[CHAVE]
    return guardado if guardado.present?

    ate_em = prazo.seconds.from_now
    imagem = imagem_de(anexo, ate_em)
    return if imagem.nil? || resta(ate_em) < 1 || credencial.blank? || !cabe_no_dia?

    guardar(anexo, conferir(perguntar(imagem, resta(ate_em))))
  rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError, ActiveStorage::FileNotFoundError, ::PDF::Reader::MalformedPDFError,
         ::PDF::Reader::UnsupportedFeatureError, Autonomia::Agents::Knowledge::Processors::Base::ExtractionError,
         Autonomia::Agents::Knowledge::Processors::Rasterizacao::Falhou => e
    Rails.logger.warn("[crm][documento] leitura_falhou conta=#{@account.id} anexo=#{anexo.id} erro=#{e.class}")
    nil
  end

  # A conferência que não depende do modelo. Público para o spec.
  def conferir(lido)
    tipo = TIPOS.include?(lido['tipo']) ? lido['tipo'] : 'outro_documento'
    campos = tipo == CARTAO ? [] : campos_conferidos(Array(lido['campos']))
    { 'tipo' => tipo, 'descricao' => descricao(lido, tipo), 'legivel' => lido['legivel'] == true,
      'problema' => PROBLEMAS.include?(lido['problema']) ? lido['problema'] : 'outro', 'campos' => campos }
  end

  private

  # A descrição passa pela mesma trava da descrição de imagem (#3700); a do cartão não diz nada além do que ele é.
  def descricao(lido, tipo)
    return 'foto de um cartão ou de um dado bancário' if tipo == CARTAO

    Crm::Ai::NumerosSensiveis.ocultar(lido['descricao'].to_s.squish.first(MAX_DESCRICAO), cpf: true)
  end

  def campos_conferidos(campos)
    conhecidos = campos.select { |campo| campo.is_a?(Hash) && CAMPOS.include?(campo['nome']) }
    conhecidos.uniq { |campo| campo['nome'] }.filter_map { |campo| campo_conferido(campo) }
  end

  def campo_conferido(campo)
    valor = campo['valor'].to_s.squish.first(MAX_VALOR)
    return if valor.blank? || cartao?(valor)

    valor, confere = normalizado(campo['nome'], valor)
    certeza = confere && CERTEZAS.include?(campo['certeza']) ? campo['certeza'] : BAIXA
    { 'nome' => campo['nome'], 'valor' => valor, 'certeza' => certeza }
  end

  # -> [valor, confere?]
  def normalizado(nome, valor)
    case nome
    when 'cpf'
      digitos = digitos(valor)
      [digitos, digitos.size == 11 && Crm::Ai::NumerosSensiveis.cpf?(digitos)]
    when 'cep'
      digitos = digitos(valor)
      [digitos, digitos.size == 8]
    when 'placa'
      placa = valor.upcase.delete(' -')
      [placa, placa?(placa)]
    else
      [valor, true]
    end
  end

  def digitos(valor) = valor.each_char.select { |caractere| digito?(caractere) }.join

  def cartao?(valor)
    digitos = digitos(valor)
    Crm::Ai::NumerosSensiveis::CARTAO.cover?(digitos.size) && Crm::Ai::NumerosSensiveis.luhn?(digitos)
  end

  # Placa antiga (ABC1234) ou Mercosul (ABC1D23).
  def placa?(placa)
    placa.size == 7 && placa[0, 3].each_char.all? { |caractere| letra?(caractere) } && digito?(placa[3]) &&
      [letra?(placa[4]), digito?(placa[4])].any? && placa[5, 2].each_char.all? { |caractere| digito?(caractere) }
  end

  def letra?(caractere) = caractere.between?('A', 'Z')

  def digito?(caractere) = Crm::Ai::NumerosSensiveis.digito?(caractere)

  def perguntar(imagem, prazo)
    resposta = cliente.create(
      model: Crm::Ai::Config::VISION_MODEL, instructions: INSTRUCOES, schema: SCHEMA,
      input: [{ role: 'user', content: [{ type: 'input_text', text: PEDIDO }, { type: 'input_image', image_url: imagem }] }],
      reasoning_effort: Crm::Ai::Config::VISION_REASONING_EFFORT, timeout: prazo
    )
    JSON.parse(resposta[:text].to_s)
  end

  # Com a trava e o meta relido: o leitor de mídia pode ter gravado a descrição enquanto a visão respondia.
  def guardar(anexo, lido)
    anexo.with_lock { anexo.update!(meta: anexo.meta.to_h.merge(CHAVE => lido)) }
    lido
  end

  # A imagem como data URL: a foto como veio, ou a primeira página do PDF escaneado.
  def resta(ate_em) = (ate_em - Time.current).floor

  def imagem_de(anexo, ate_em)
    blob = anexo.file&.blob
    return if blob.nil? || blob.byte_size > Crm::Ai::Config::IMAGE_BYTE_LIMIT

    tipo = blob.content_type.to_s.downcase.split(';').first
    return data_url(tipo, blob.download) if IMAGENS.include?(tipo)

    primeira_pagina(anexo, blob, ate_em) if tipo == TIPO_PDF
  end

  def primeira_pagina(anexo, blob, ate_em)
    return if com_texto?(anexo) || resta(ate_em) < 1

    blob.open do |arquivo|
      Autonomia::Agents::Knowledge::Processors::Rasterizacao.pagina(arquivo.path, 0, tempo: resta(ate_em), dpi: DPI_DA_PAGINA) do |png|
        data_url('image/png', File.binread(png)) if File.size(png) <= Crm::Ai::Config::IMAGE_BYTE_LIMIT
      end
    end
  end

  # O PDF com camada de texto é do leitor de mídia (o texto); aqui só o escaneado. O texto já lido na chegada poupa a
  # extração.
  def com_texto?(anexo)
    return true if anexo.meta.to_h[Crm::Ai::LeitorDeMidia::CHAVE[:pdf]].to_s.strip.present?

    fonte = Autonomia::Agents::Operate::MessageMedia::SourceLike.new(anexo.file, anexo.file.blob.filename.to_s, 'pdf')
    Autonomia::Agents::Knowledge::Processors::Pdf.new(fonte, ocr: false).extract.to_s.strip.present?
  end

  def data_url(tipo, bytes) = "data:#{tipo};base64,#{Base64.strict_encode64(bytes)}"

  def cabe_no_dia?
    teto = Crm::Ai::TetoDaMidia.new(@account)
    return true if teto.somar <= Crm::Ai::LeitorDeMidia::MAX_LEITURAS_POR_DIA

    Rails.logger.warn("[crm][documento] teto_do_dia conta=#{@account.id}")
    false
  end

  def credencial = defined?(@credencial) ? @credencial : (@credencial = Crm::Ai::CredentialResolver.new(account: @account).resolve)

  # Na ligação o cliente espera: sem novas tentativas. O erro da API vai ao log só com tipo e status: o provedor pode
  # ecoar o pedido, e o pedido é um documento.
  def cliente
    Crm::Ai::ResponsesClient.new(credential: credencial, feature: 'documento', account: @account, max_retries: 0,
                                 log_so_tipo_e_status: true)
  end
end
