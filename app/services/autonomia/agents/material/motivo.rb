# #3532 — por que um material não está (ou está pela metade) no que o agente sabe, num código estável. A tela escolhe a
# frase e o passo por ele (i18n); daqui sai só o código. Lê o que já foi gravado: o `error` da leitura, o parecer do
# Revisor e a conferência. Nunca o texto do modelo. nil = nada a dizer (lendo, pronto sem aviso, mídia de envio).
#
# Leitura que falhou (status failed), pelo começo do `error` que os processors e o ProcessJob gravam:
#   site_fechado · site_nao_existe · site_fora_do_ar · site_sem_texto · site_nao_e_pagina
#   arquivo_sem_texto · grande_demais · arquivo_estragado · erro_nosso
# Lido e reprovado (needs_resend): ocr e sem_cabecalho (conferência, como em Material::Problemas) ou pouco_para_usar
# (o Revisor). Revisão que terminou sem parecer (IA fora): erro_nosso. Lido e aceito com rótulo "fraca": aceito_com_aviso
# (a tela soma o `faltou` do parecer).
module Autonomia::Agents::Material::Motivo
  module_function

  ERRO_DE_VAZIO = 'empty_extraction'.freeze
  GRANDE = %w[too_large docx_too_large pptx_too_large].freeze
  ESTRAGADO = %w[pdf_parse_failed docx_parse_failed xlsx_parse_failed pptx_parse_failed invalid_json docx_missing_document
                 pptx_missing_slides foto_invalida].freeze
  # HTTP que é recusa do site (login, bloqueio de robô, excesso de pedidos, censura) e não página que sumiu.
  NAO_EXISTE = [404, 410].freeze
  REPROVADOS_NA_CONFERENCIA = %w[ocr sem_cabecalho].freeze
  # Falhas que costumam passar sozinhas: o ProcessJob tenta de novo antes de pedir algo à pessoa.
  PASSAGEIROS = %w[site_fora_do_ar erro_nosso].freeze

  def de(source)
    return if source.blank? || !source.kind_knowledge?
    return do_erro(source.error, source.source_type) if source.failed?
    return unless source.ready?
    return do_parecer(source) if source.review_status == 'needs_resend'
    # A revisão terminou sem parecer (a IA não respondeu): reler revisa de novo.
    return 'erro_nosso' if source.review_status == 'needs_review' && source.reviewed_at.present?

    'aceito_com_aviso' if source.review_status == 'accepted' && source.review_label == 'fraca'
  end

  def passageiro?(erro, source_type)
    PASSAGEIROS.include?(do_erro(erro, source_type))
  end

  def do_erro(erro, source_type)
    prefixo, resto = erro.to_s.split(':', 2).map(&:strip)
    return vazio(source_type) if prefixo == ERRO_DE_VAZIO
    return 'grande_demais' if GRANDE.include?(prefixo)
    return 'arquivo_estragado' if ESTRAGADO.include?(prefixo)

    do_site(prefixo, resto) || formato(prefixo, resto) || 'erro_nosso'
  end

  def vazio(source_type)
    source_type == 'link' ? 'site_sem_texto' : 'arquivo_sem_texto'
  end

  def do_site(prefixo, resto)
    case prefixo
    when 'blocked_url' then 'site_fechado'
    when 'fetch_failed' then 'site_fora_do_ar'
    when 'unsupported_type' then 'site_nao_e_pagina'
    when 'http_error' then do_http(resto.to_s.split.first.to_i)
    end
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

  def do_parecer(source)
    problema = source.metadata.to_h.dig('conferencia', 'problema')
    REPROVADOS_NA_CONFERENCIA.include?(problema) ? problema : 'pouco_para_usar'
  end
end
