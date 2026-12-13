# O documento que o cliente mandou no WhatsApp durante a ligação, no GPT-Live (#3707): a foto e o PDF escaneado passam
# pelo leitor de documento (Crm::Ai::LeitorDeDocumento), e a voz recebe o tipo, os campos com a certeza de cada um e
# como usá-los: conferir ao contrário, nunca ler um número inteiro em voz alta, perguntar o que veio com certeza baixa.
# Não deu para ler: o motivo e o caminho. Cartão ou dado bancário: só que chegou, para não usar nem repetir. Foto que
# não é documento vai com a descrição curta que a mesma leitura traz (sem esperar a do leitor da chegada); sem
# leitura, segue o caminho de sempre (Voz::ChegouNaLigacao). As falas exatas são do roteiro de voz; aqui vai a regra
# mínima, junto do dado.
module Autonomia::Agents::Voz::DocumentoNaLigacao
  LEITURA = Autonomia::Agents::LinhaDoTempo::Escritas::LEITURA
  # Quantos anexos de uma mensagem passam pelo leitor de documento (frente e verso, mais um), e o prazo de todos juntos:
  # passado dele, o resto segue pelo caminho de sempre.
  MAX_DOCUMENTOS = 3
  PRAZO_DOS_DOCUMENTOS = 20.seconds
  # Os nomes aparecem no que a voz recebe e podem ir para a fala: palavras do cliente, sem sigla.
  DOCUMENTOS = { 'cnh' => 'carteira de motorista (CNH)', 'rg' => 'RG', 'cpf' => 'CPF', 'crlv' => 'documento do carro',
                 'comprovante_de_endereco' => 'comprovante de endereço', 'outro_documento' => 'documento' }.freeze
  NOMES_DOS_CAMPOS = { 'nome' => 'nome', 'cpf' => 'CPF', 'data_nascimento' => 'data de nascimento', 'rg' => 'RG',
                       'numero_cnh' => 'número da CNH', 'validade_cnh' => 'validade da CNH', 'placa' => 'placa', 'chassi' => 'chassi',
                       'renavam' => 'RENAVAM', 'marca_modelo' => 'marca e modelo', 'ano_fabricacao' => 'ano de fabricação',
                       'ano_modelo' => 'ano do modelo', 'cep' => 'CEP', 'logradouro' => 'rua', 'numero' => 'número',
                       'complemento' => 'complemento', 'bairro' => 'bairro', 'cidade' => 'cidade', 'uf' => 'estado' }.freeze
  PROBLEMAS = { 'reflexo' => 'tem um reflexo em cima dos dados', 'borrado' => 'a foto ficou tremida',
                'cortado' => 'a foto cortou uma parte do documento', 'escuro' => 'a foto ficou escura',
                'falta_o_verso' => 'veio só um lado, e o que falta está no verso', 'outro' => 'os dados não ficaram nítidos' }.freeze
  # O dado vai no aviso, entre aspas; a regra de usá-lo vai à parte, como instrução nossa (uma vez por mensagem). Texto
  # julgado pelo diretor de arte (#3707).
  REGRAS = {
    lido: 'O cliente mandou a foto de um documento e os dados estão no aviso. Fale como quem olhou a foto; nunca diga ' \
          '"certeza", "leitura" nem "sistema". Confira só o que a venda usa, um por vez: CPF e placa, peça os dois ' \
          'últimos dígitos (da placa, os dois últimos caracteres) e compare; o nome, diga o primeiro nome e pergunte se ' \
          'está certo. Se não bater, não discuta nem leia o que veio: diga que anota do jeito que ele falar, peça o ' \
          'número inteiro (ou o nome completo), devagar, e use o que ele disse. Chassi, RENAVAM e número da CNH, use sem pedir conferência. ' \
          'Nunca leia um número inteiro em voz alta. Dado com certeza baixa: não diga o que veio; peça que ele diga, ou, ' \
          'se for número longo, outra foto só dessa parte, uma vez só (se de novo não der, peça que ele leia o número ' \
          'em voz alta, devagar). Se não for o documento que você pediu, use o que serve e peça o que falta.',
    parcial: 'Só parte da foto do documento deu para ler (o que faltou vem no aviso). Use o que veio, conferindo como na ' \
             'regra do documento lido, e peça o que falta: o outro lado, se faltar o verso, ou que ele diga o dado. Ele ' \
             'pode mandar pelo WhatsApp sem desligar, que você espera na linha.',
    ilegivel: 'O cliente mandou a foto de um documento que não deu para ler. Diga o motivo em meia frase e ofereça dois ' \
              'caminhos: mandar outra foto agora pelo WhatsApp, sem desligar, que você espera na linha; ou dizer o dado na ' \
              'ligação. Para a foto: reflexo, sem flash e longe da lâmpada; tremida ou escura, perto da janela e com o ' \
              'celular firme; cortada, o documento inteiro na tela; falta o verso, o outro lado. Se já é a segunda foto que ' \
              'não deu, não peça outra: peça o dado falado.',
    sem_dado: 'O cliente mandou a foto de um documento que não traz o dado que a venda precisa. Agradeça, diga qual dado ' \
              'falta e peça que ele diga, ou que mande o documento certo pelo WhatsApp, sem desligar.',
    cartao: 'O cliente mandou a foto de um cartão ou de um dado bancário. Não use nem repita nada dele, sem bronca: diga ' \
            'que não precisa disso, que o pagamento é por um link seguro que você manda aqui no WhatsApp na hora de fechar, ' \
            'e siga de onde parou.',
    sem_leitura: 'O cliente mandou uma foto, um vídeo ou um arquivo que não abriu aqui agora. Diga que chegou mas não abriu ' \
                 'e, se ele mandou para não ditar um dado, peça que diga o dado na ligação. Não peça para mandar de novo.'
  }.freeze

  module_function

  # A foto e o PDF que chegaram: o leitor de documento devolve nil para o que não é foto nem PDF escaneado. Uma chamada
  # por anexo, sem novas tentativas. Ela já traz uma descrição curta, então a imagem lida não espera a do leitor da
  # chegada (que segue, para as outras IAs).
  def ler_documentos(mensagem, agent)
    return unless Autonomia::Agents::Config.operate_media_enabled?(agent) && Crm::Ai::LeitorDeMidia.ligada?(mensagem.account)

    leitor = Crm::Ai::LeitorDeDocumento.new(account: mensagem.account)
    anexos = mensagem.attachments.sort_by(&:id).select { |anexo| %w[image file].include?(anexo.file_type.to_s) }
    ate_em = PRAZO_DOS_DOCUMENTOS.from_now
    anexos.first(MAX_DOCUMENTOS).each do |anexo|
      resta = (ate_em - Time.current).floor
      ler_documento(leitor, anexo, [resta, Crm::Ai::LeitorDeDocumento::PRAZO].min) if resta >= 1
    end
  end

  # Uma falha aqui não pode calar o resto da mensagem: o anexo segue pelo caminho de sempre (descrição ou "arquivo que
  # você não consegue ver").
  def ler_documento(leitor, anexo, prazo)
    leitor.ler(anexo, prazo: prazo)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: anexo.account).capture_exception
    Rails.logger.warn("[voz] documento_falhou anexo=#{anexo.id} erro=#{e.class}")
  end

  # O que o leitor de documento viu, como dado para a voz, ou nil quando o anexo não passou por ele. O que não é
  # documento com campos (foto do carro, print de outra cotação) vai com a descrição curta dele, como uma imagem.
  def documento(anexo)
    lido = anexo.meta.to_h[Crm::Ai::LeitorDeDocumento::CHAVE]
    case tipo_do_documento(lido)
    when nil then nil
    when :cartao then '[foto de cartão ou de dado bancário]'
    when :ilegivel then "[#{nome_do_documento(lido)} que não deu para ler: #{problema(lido)}]"
    when :sem_dado then "[#{nome_do_documento(lido)} sem os dados que a venda usa]"
    when :lido, :parcial then campos_do_documento(lido)
    else descrito(anexo, lido)
    end
  end

  # :lido, :parcial (com campos, mas faltou parte), :ilegivel, :sem_dado (legível, sem o dado da venda), :cartao,
  # :descrito (não é documento: vale a descrição), ou nil.
  def tipo_do_documento(lido)
    return if lido.blank?
    return :cartao if lido['tipo'] == Crm::Ai::LeitorDeDocumento::CARTAO
    return(lido['problema'] == 'nenhum' ? :lido : :parcial) if Array(lido['campos']).any?
    return :descrito unless documento_da_venda?(lido['tipo'])

    lido['legivel'] == false ? :ilegivel : :sem_dado
  end

  def campos_do_documento(lido)
    falta = " (faltou: #{problema(lido)})" unless lido['problema'] == 'nenhum'
    "[#{nome_do_documento(lido)}: #{lido['campos'].map { |campo| campo_lido(campo) }.join('; ')}#{falta}]"
  end

  # Sem descrição, o anexo segue pelo caminho de sempre (a descrição do leitor da chegada, ou a imagem crua).
  def descrito(anexo, lido)
    descricao = lido['descricao'].to_s.squish
    "[#{LEITURA.fetch(anexo.file_type.to_s, ['arquivo']).first}: #{descricao}]" if descricao.present?
  end

  def documento_da_venda?(tipo) = DOCUMENTOS.key?(tipo) && tipo != 'outro_documento'

  def problema(lido) = PROBLEMAS.fetch(lido['problema'], PROBLEMAS['outro'])

  def nome_do_documento(lido) = DOCUMENTOS.fetch(lido['tipo'], DOCUMENTOS['outro_documento'])

  def campo_lido(campo)
    "#{NOMES_DOS_CAMPOS.fetch(campo['nome'], campo['nome'])} #{campo['valor']} (certeza #{campo['certeza']})"
  end

  # Uma regra por tipo de documento da mensagem, mais a do arquivo que não abriu (`sem_leitura`).
  def regras(mensagem, sem_leitura:)
    tipos = mensagem.attachments.sort_by(&:id).filter_map { |anexo| tipo_do_documento(anexo.meta.to_h[Crm::Ai::LeitorDeDocumento::CHAVE]) }
    # O parcial confere como o lido: a regra dele vai junto.
    tipos.unshift(:lido) if tipos.include?(:parcial)
    tipos << :sem_leitura if sem_leitura
    tipos.uniq.filter_map { |tipo| REGRAS[tipo] }
  end
end
