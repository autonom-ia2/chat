# #3532 — por que um material não está (ou está pela metade) no que o agente sabe, num código estável. A tela escolhe a
# frase e o passo por ele (i18n); daqui sai só o código. Lê o que já foi gravado: o `error` da leitura, o parecer do
# Revisor e a conferência. Nunca o texto do modelo. nil = nada a dizer (lendo, pronto sem aviso, mídia de envio).
#
# Leitura que falhou (status failed), pelo começo do `error` que os processors e o ProcessJob gravam:
#   site_fechado · site_nao_existe · site_fora_do_ar · site_sem_texto · site_nao_e_pagina
#   arquivo_sem_texto · grande_demais · arquivo_estragado · pdf_protegido · erro_nosso
# Releitura que falhou num material já aceito: ficou_a_anterior (o mark_failed! devolveu o parecer de antes e o agente
# segue usando a versão anterior; Source.servable).
# Lido e reprovado (needs_resend): ocr e sem_cabecalho (conferência, como em Material::Problemas), pouco_para_usar
# (o Revisor) ou cobre_pouco (legível e "fraca", reprovado pela regra antiga da Lia e dos contratados, até o #3579: só
# material revisado antes dela, até ser lido de novo). Revisão que
# terminou sem parecer (IA fora): revisao_incompleta (não há tentativa sozinha: reler revisa de novo). Lido e aceito com
# rótulo "fraca": aceito_com_aviso (a tela soma o `faltou` do parecer).
module Autonomia::Agents::Material::Motivo
  module_function

  ERRO_DE_VAZIO = 'empty_extraction'.freeze
  LIDOS_PELAS_LETRAS = %w[pdf foto].freeze
  GRANDE = %w[too_large docx_too_large pptx_too_large xlsx_too_large].freeze
  # #3542 — o PDF com senha (Processors::Pdf).
  PROTEGIDO = 'pdf_protegido'.freeze
  ESTRAGADO = %w[pdf_parse_failed docx_parse_failed xlsx_parse_failed pptx_parse_failed invalid_json csv_parse_failed docx_missing_document
                 pptx_missing_slides foto_invalida].freeze
  # HTTP que é recusa do site (login, bloqueio de robô, excesso de pedidos, censura) e não página que sumiu.
  NAO_EXISTE = [404, 410].freeze
  # Códigos do UrlGuard (o resto do `blocked_url`) que são endereço errado, não site que recusa.
  ENDERECO_ERRADO = %w[host_not_found invalid_url].freeze
  REPROVADOS_NA_CONFERENCIA = %w[ocr sem_cabecalho].freeze
  # Falha de site que costuma passar sozinha: o ProcessJob tenta de novo antes de pedir algo à pessoa. Do nosso lado, só o
  # provedor de embeddings fora (EmbeddingService::Passageira, decidido pela classe no ProcessJob); erro desconhecido não.
  PASSAGEIROS = %w[site_fora_do_ar].freeze
  # O mesmo motivo nas palavras que o Construtor usa na conversa da criação (contexto interno, nunca vai à tela como está):
  # o que aconteceu e o único passo que cabe ao usuário.
  PARA_O_CONSTRUTOR = {
    'site_fechado' => 'o site bloqueia a leitura automática; peça que abra o site, copie o texto e cole na conversa',
    'site_nao_existe' => 'a página não existe (endereço errado ou removido); peça que confira o endereço',
    'site_fora_do_ar' => 'o site não respondeu; peça que copie o texto do site e cole na conversa',
    'site_sem_texto' => 'o site só mostra o conteúdo no navegador e não deu para ler daqui; peça que copie o texto e cole na conversa',
    'site_nao_e_pagina' => 'o endereço leva a um vídeo, foto ou arquivo para baixar; peça o arquivo ou o texto colado na conversa',
    'arquivo_sem_texto' => 'não deu para ler as letras (foto ou escaneado escuro ou borrado); peça outra foto ou o arquivo original',
    'arquivo_vazio' => 'o arquivo veio sem nada escrito; peça que confira se é o arquivo certo e mande de novo',
    'grande_demais' => 'o arquivo passa do tamanho que dá para ler; peça que conte na conversa o que importa, como preços e regras',
    'arquivo_estragado' => 'o arquivo não abriu; peça que salve de novo como PDF e mande',
    'pdf_protegido' => 'o PDF tem senha; peça uma cópia sem senha (no computador: abrir com a senha, Imprimir, Salvar como PDF; ' \
                       'se não der, pedir a cópia a quem mandou o PDF) ou que conte na conversa o que importa nele',
    'erro_nosso' => 'deu um problema do nosso lado ao ler; diga que o problema é nosso e peça que conte na conversa o que tem nele',
    'ficou_a_anterior' => 'a versão nova não abriu e o agente continua com a que já tinha; se algo mudou, peça que conte na conversa',
    'revisao_incompleta' => 'li, mas não terminei de conferir (problema nosso); peça que conte na conversa o que tem nele',
    'ia_sem_credito' => 'a chave da OpenAI da conta ficou sem crédito; peça que coloque crédito na OpenAI e mande o material de novo',
    'ocr' => 'li, mas as letras saíram ruins; peça o arquivo original ou o texto colado na conversa',
    'sem_cabecalho' => 'li, mas a tabela veio sem os nomes das colunas; peça a tabela com os títulos',
    'pouco_para_usar' => 'li, mas quase nada dá para usar; peça o arquivo original ou o texto colado na conversa',
    'cobre_pouco' => 'dá para ler, mas fala pouco do que o cliente pergunta; peça um material mais completo'
  }.freeze
  FALTOU_PARA_O_CONSTRUTOR = { 'precos' => 'preço', 'pagamento' => 'forma de pagamento', 'prazos' => 'prazos',
                               'regras' => 'regras', 'produtos' => 'produtos', 'horarios' => 'horário',
                               'contato' => 'contato' }.freeze

  def de(source)
    return if source.blank? || !source.kind_knowledge?
    return do_falha(source) if source.failed?

    do_lido(source) if source.ready?
  end

  def do_lido(source)
    return do_parecer(source) if source.review_status == 'needs_resend'
    # A revisão terminou sem parecer (a IA não respondeu) ou parou além do teto (o worker caiu no meio): confere de novo.
    return 'revisao_incompleta' if source.review_status == 'needs_review' && revisao_terminou_ou_parou?(source)

    'aceito_com_aviso' if source.review_status == 'accepted' && source.review_label == 'fraca'
  end

  def revisao_terminou_ou_parou?(source)
    source.reviewed_at.present? || source.updated_at.to_i < Autonomia::Agents::Source::TETO_DA_RELEITURA.ago.to_i
  end

  def do_falha(source)
    source.accepted? ? 'ficou_a_anterior' : do_erro(source.error, source.source_type)
  end

  def passageiro?(erro, source_type)
    PASSAGEIROS.include?(do_erro(erro, source_type))
  end

  def do_erro(erro, source_type)
    prefixo, resto = erro.to_s.split(':', 2).map(&:strip)
    return vazio(source_type, resto) if prefixo == ERRO_DE_VAZIO

    do_arquivo(prefixo) || do_site(prefixo, resto) || formato(prefixo, resto) || do_nosso(prefixo)
  end

  def do_arquivo(prefixo)
    return 'grande_demais' if GRANDE.include?(prefixo)
    return 'arquivo_estragado' if ESTRAGADO.include?(prefixo)

    'pdf_protegido' if prefixo == PROTEGIDO
  end

  # A chave da OpenAI da conta sem crédito (#3202) é um passo do cliente; o resto do nosso lado é problema nosso.
  def do_nosso(prefixo)
    prefixo == Autonomia::Agents::EmbeddingService::SEM_CREDITO ? 'ia_sem_credito' : 'erro_nosso'
  end

  # Só a foto e o PDF (escaneado) são lidos pelas letras; o Word, a planilha ou o texto vazio veio sem nada escrito. O link
  # que levou a um arquivo grava o tipo lido depois do prefixo ("empty_extraction: pdf", #3541) e é julgado como o arquivo.
  def vazio(source_type, tipo_do_arquivo = nil)
    tipo = tipo_do_arquivo.presence || source_type
    return 'site_sem_texto' if tipo == 'link'

    LIDOS_PELAS_LETRAS.include?(tipo) ? 'arquivo_sem_texto' : 'arquivo_vazio'
  end

  def do_site(prefixo, resto)
    case prefixo
    when 'blocked_url' then do_bloqueio(resto)
    when 'fetch_failed' then 'site_fora_do_ar'
    when 'unsupported_type' then 'site_nao_e_pagina'
    when 'http_error' then do_http(resto.to_s.split.first.to_i)
    end
  end

  # Endereço que não existe (domínio que não resolve) ou mal escrito: a pessoa confere o endereço. O resto é recusa.
  def do_bloqueio(codigo)
    ENDERECO_ERRADO.include?(codigo) ? 'site_nao_existe' : 'site_fechado'
  end

  def do_http(status)
    return 'site_nao_existe' if NAO_EXISTE.include?(status)
    return 'site_fora_do_ar' if status >= 500 || status.zero?

    'site_fechado'
  end

  # "unsupported_format: pdf_support_unavailable" é biblioteca que falta no nosso servidor, não o arquivo da pessoa.
  def formato(prefixo, resto)
    return unless prefixo == 'unsupported_format'

    resto.to_s.end_with?('_unavailable') ? 'erro_nosso' : 'arquivo_estragado'
  end

  # Legível e "fraca" que o modelo aceitou, mas a regra antiga reprovou (Lia e contratados, `instrucao_mantida?`, até o
  # #3579): cobre pouco, não veio embaralhado. Parecer novo não cai mais aqui; fica para o material revisado antes.
  def do_parecer(source)
    metadata = source.metadata.to_h
    problema = metadata.dig('conferencia', 'problema')
    return problema if REPROVADOS_NA_CONFERENCIA.include?(problema)
    return 'cobre_pouco' if cobre_pouco?(source, metadata)

    'pouco_para_usar'
  end

  # Só o que deu para ler: com confiança baixa, o "aceitar" do modelo não vale e o material é pouco ou embaralhado.
  def cobre_pouco?(source, metadata)
    source.review_label == 'fraca' && source.confidence.present? && source.confidence != 'baixa' &&
      metadata[Autonomia::Agents::Source::RECOMENDACAO] == 'aceitar'
  end
end
