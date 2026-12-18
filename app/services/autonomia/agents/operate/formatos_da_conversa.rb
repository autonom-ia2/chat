# O QUE O AGENTE LÊ DO ARQUIVO QUE O CLIENTE MANDA NA CONVERSA (#3991, PR 2), para o `Operate::MessageMedia`.
#
# Todo agente Autonomia, fora a Lia (a regra da casa: o comportamento dela não muda; ela segue só com PDF), lê os mesmos formatos da
# base de conhecimento, pelo leitor da base de cada um (`Knowledge::Processors::Dispatcher::MAP`), sob os tetos do PDF
# (`Config::MAX_DOCUMENT_BYTES`, `MAX_DOCUMENTS_PER_MESSAGE`, `MAX_DOCUMENT_CHARS`). O content-type diz o formato; o genérico
# (`GENERICOS`: o "arquivo qualquer", o tipo da planilha antiga que o Windows usa também para CSV, os tipos do Office antigo e do
# zip que alguns celulares e e-mails põem no .docx, o texto puro) cede à extensão do nome, quando ela é de um formato desta lista.
# O leitor confere os bytes: o arquivo que não é o que diz ser não abre, e o agente recebe o aviso. `Config::DOCUMENT_CONTENT_TYPES`
# (só PDF) continua sendo o do leitor de mídia do CRM.
#
# O vídeo: a fala é transcrita pelo mesmo transcritor do áudio, que aceita mp4, webm e mpeg até
# `Crm::Ai::Config::TRANSCRIPTION_BYTE_LIMIT`, um por mensagem (cada um custa o mesmo que um áudio do tamanho dele). O .mov do iPhone
# (video/quicktime) e o 3gp o transcritor recusa: o agente recebe o aviso. A imagem do vídeo não é lida: tirar quadros pede o ffmpeg,
# que a imagem de produção não tem, e tempo que o turno de 120 s não tem; o cliente que quer mostrar algo manda foto, que o agente vê.
module Autonomia::Agents::Operate::FormatosDaConversa
  FORMATOS = {
    'application/pdf' => 'pdf',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document' => 'docx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' => 'xlsx',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation' => 'pptx',
    'text/csv' => 'csv',
    'application/csv' => 'csv',
    'text/comma-separated-values' => 'csv',
    'text/plain' => 'txt',
    'text/markdown' => 'md',
    'text/x-markdown' => 'md',
    'application/json' => 'json'
  }.freeze
  SO_PDF = { 'application/pdf' => 'pdf' }.freeze
  GENERICOS = %w[application/octet-stream application/vnd.ms-excel application/msword application/vnd.ms-powerpoint
                 application/zip application/x-zip-compressed text/plain].freeze
  VIDEOS = %w[video/mp4 video/webm video/mpeg].freeze
  # O que vem junto e não é documento do cliente: a assinatura do e-mail (smime.p7s) e o convite de calendário. Fica de fora, sem
  # aviso: senão o agente pede para reenviar em PDF uma assinatura digital.
  IGNORADOS = %w[application/pkcs7-signature application/x-pkcs7-signature text/calendar].freeze
  EXTENSOES_IGNORADAS = %w[p7s ics].freeze
  MAX_VIDEOS = 1
  TIPO_DA_LIA = 'insurance_quote'.freeze

  # O que o agente recebe no lugar do arquivo que não leu: o que aconteceu e o caminho até o que ele precisa, que ele oferece ao
  # cliente em uma frase. Nunca o erro técnico.
  AVISOS = {
    formato: '(Este arquivo chegou, mas o formato dele não abre aqui. Abrem PDF, Word (.docx), Excel (.xlsx), PowerPoint (.pptx), ' \
             'CSV, texto e foto; o Word antigo (.doc) e o Excel antigo (.xls) se salvam assim pelo próprio programa. Se precisar do ' \
             'que está nele, peça em uma frase o mesmo arquivo num desses formatos, ou uma foto da parte que importa.)',
    grande: '(Este arquivo chegou, mas passa do tamanho que abre na conversa. Se precisar do que está nele, peça em uma frase só as ' \
            'páginas que importam, em PDF ou foto.)',
    sem_texto: '(Este arquivo abriu, mas não tem texto para ler: parece escaneado ou só imagem. Se precisar do que está nele, peça ' \
               'em uma frase uma foto nítida das páginas que importam.)',
    nao_abriu: '(Este arquivo chegou, mas não abriu: pode ter senha ou estar corrompido. Se precisar do que está nele, peça em uma ' \
               'frase que o cliente mande de novo, sem senha, ou uma foto da parte que importa.)',
    nao_leu_agora: '(Este arquivo chegou, mas não deu para ler agora. Se precisar do que está nele, peça em uma frase uma foto da ' \
                   'parte que importa, ou que o cliente conte o que é.)',
    alem_do_teto: "(Este arquivo chegou junto com outros, e só os #{Autonomia::Agents::Config::MAX_DOCUMENTS_PER_MESSAGE} primeiros " \
                  'de cada mensagem abrem aqui. Se precisar do que está nele, peça em uma frase que o cliente mande este de novo, sozinho.)',
    video_sem_fala: '(O cliente mandou este vídeo. Aqui só dá para ouvir a fala do vídeo, e neste não deu para ouvir nenhuma. Se ' \
                    'precisar do que ele mostra, peça em uma frase uma foto ou que o cliente conte, em texto ou áudio, o que é.)',
    video_nao_ouvido: '(O cliente mandou este vídeo, e aqui não dá para ouvi-lo agora. Se precisar do que ele diz ou mostra, peça em ' \
                      'uma frase que o cliente conte, em texto ou áudio, o que é.)',
    video_alem_do_teto: '(O cliente mandou este vídeo junto com outro, e só um vídeo por mensagem é ouvido aqui. Se precisar do que ' \
                        'ele mostra, peça em uma frase que o cliente conte, em texto ou áudio, o que é.)',
    # #3998 — a foto que não chega ao modelo (grande demais, além do teto, num formato que ele não vê, ou que não baixou).
    foto_grande: '(O cliente mandou esta foto, mas ela passa do tamanho que dá para ver aqui. Se precisar do que ela mostra, peça em ' \
                 'uma frase a foto de novo, menor, ou só da parte que importa.)',
    foto_alem_do_teto: "(O cliente mandou mais de #{Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE} fotos de uma vez, e só as " \
                       "#{Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE} primeiras são vistas aqui; esta veio depois delas. Se " \
                       'precisar do que ela mostra, peça em uma frase que o cliente mande de novo, em outra mensagem, as fotos que ' \
                       "passaram das #{Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE} primeiras.)",
    foto_formato: '(O cliente mandou esta foto num formato que não abre aqui. Se precisar do que ela mostra, peça em uma frase que ' \
                  'o cliente mande de novo como foto comum, ou um print da tela.)',
    foto_nao_vista: '(O cliente mandou esta foto, mas não deu para vê-la aqui agora. Se precisar do que ela mostra, peça em uma ' \
                    'frase a foto de novo, ou que o cliente conte o que ela mostra.)'
  }.freeze
  FALA_DO_VIDEO = "Fala do vídeo que o cliente mandou, transcrita (a imagem do vídeo não chega aqui):\n%<texto>s".freeze

  module_function

  # O PONTO ÚNICO DA LIA (#3991): ela segue com PDF, foto e áudio, sem avisos e sem vídeo, até o Rodrigo decidir. Os formatos,
  # a foto mandada como documento, os avisos e o vídeo perguntam só aqui: para a Lia ganhar tudo, este método devolve false.
  def lia?(agent)
    agent&.agent_type.to_s == TIPO_DA_LIA
  end

  # O formato do leitor da base ('pdf', 'docx', ...), ou nil quando não abre aqui.
  def formato(blob, agent)
    return SO_PDF[tipo(blob)] if lia?(agent)

    extensao = blob.filename.extension_without_delimiter.to_s.downcase
    return extensao if GENERICOS.include?(tipo(blob)) && FORMATOS.value?(extensao)

    FORMATOS[tipo(blob)]
  end

  # A foto mandada como documento (o WhatsApp a entrega como arquivo): o leitor de foto a vê. A Lia, como antes, não.
  def foto?(blob, agent)
    !lia?(agent) && Autonomia::Agents::Config::IMAGE_CONTENT_TYPES.include?(tipo(blob))
  end

  # A assinatura do e-mail e o convite de calendário: nem documento, nem aviso.
  def ignorado?(blob)
    IGNORADOS.include?(tipo(blob)) || EXTENSOES_IGNORADAS.include?(blob.filename.extension_without_delimiter.to_s.downcase)
  end

  # O transcritor abre este vídeo, e ele cabe no teto?
  def video_que_se_ouve?(blob)
    VIDEOS.include?(tipo(blob)) && blob.byte_size <= ::Crm::Ai::Config::TRANSCRIPTION_BYTE_LIMIT
  end

  def tipo(blob)
    blob.content_type.to_s.downcase.split(';').first.to_s
  end
end
