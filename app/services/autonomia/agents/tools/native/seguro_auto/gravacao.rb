# A GRAVAÇÃO ANUAL DE UM PLANO NA JUSTOS (#3273, T11): o PUT `coverages` com `policy_type: 'annual'` (o
# `Justos::Cliente#gravar_anual` recusa resposta que não volta anual) e, quando pedido, o PDF da cotação logo depois.
# Quem chama: `cotar_seguro_auto` e `escolher_plano_seguro_auto` (com PDF) e `gerar_proposta_seguro_auto` (sem PDF, antes
# do convert). Só anual: nenhum caminho daqui manda outro `policy_type`, e nenhum preço sai daqui (o preço é o do
# `POST /pricing`, guardado no plano).
#
# A REDE FICA FORA DE TRANSAÇÃO (T11 correção 1, R-P20): o PUT, o download e a subida do arquivo rodam sem lock e sem
# transação aberta aqui. Quem chama também não pode estar numa transação (o `gerar_proposta_seguro_auto` grava ANTES do
# lock dele e confere, sob o lock, a gravação devolvida). Depois da rede, um lock curto numa cópia lida do banco (lição
# D4-31: `lock!` em registro sujo levanta) relê a linha e só grava `gravado`/`pdf` se a gravação não mudou desde a
# leitura (compare-and-set).
#
# POR QUE A GRAVAÇÃO: a Justos devolve o PDF do ÚLTIMO plano gravado na cotação. Se outro PUT desta cotação entrou entre
# a leitura e a escrita daqui (conflito), não há como saber qual plano ficou por último na Justos, nem de qual plano é o
# PDF baixado: a gravação sobe sem plano (`incerto`), o `pdf` fica vazio (nenhum cartão anterior sai, `EntregaDaCotacao`),
# o PDF baixado aqui é apagado e a escrita é recusada como indisponível (tentar de novo grava de novo). Gravação sem PDF
# novo também esvazia o `pdf`: o PDF de um plano anterior nunca fica valendo.
#
# O PDF EM DUAS FASES (`EntregaDeArquivo#gravar_blob`): a linha do blob é salva sozinha e só então o arquivo sobe; nenhum
# arquivo fica no armazenamento sem a linha. O blob leva o nome achado pelo CPF (R-P18): vai com a finalidade da
# `EntregaDaCotacao`, e o que não virar mensagem é apagado pelo varredor em 30 min; o de conflito é apagado na hora.
#
# FALHAS: erro do cliente no PUT SOBE (quem chama trata em `FalhasDoAuto`; nada foi gravado aqui). Erro no PDF (o
# `Justos::Cliente::Erro` do download, já com a rede traduzida, o armazenamento ou a linha do blob) não para a venda:
# `pdf: false`, o plano segue gravado e o log leva só ids, a classe e o código. O lock curto que não vem a tempo
# (`QueryCanceled`, `LockWaitTimeout`) é indisponível, como o conflito.
module Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao
  Cliente = Autonomia::Seguradoras::Justos::Cliente
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  FALHAS_DO_PDF = [Cliente::Erro, ActiveStorage::Error, ActiveRecord::ActiveRecordError].freeze
  LOCK_NAO_VEIO = [ActiveRecord::QueryCanceled, ActiveRecord::LockWaitTimeout].freeze

  module_function

  # -> { cotacao: a cópia gravada, gravado: true, pdf: true|false }. `chave_do_plano` tem de existir na cotação (quem
  # chama confere antes e recusa com `plano_auto_inexistente`): plano ausente aqui é erro de programação. Conflito ou
  # lock que não veio: `Justos::Cliente::Erro` com `INDISPONIVEL`.
  def gravar!(cliente:, cotacao:, chave_do_plano:, com_pdf:)
    lida = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    plano = lida.plano(chave_do_plano) || raise(ArgumentError, "plano inexistente na cotação: #{chave_do_plano}")
    base = gravacao_de(lida)
    cliente.gravar_anual(lida.quote_id, plano['selecao'])
    blob = com_pdf ? guardar_pdf(cliente, lida) : nil
    { cotacao: escrever!(lida, base, plano, blob), gravado: true, pdf: blob.present? }
  end

  def gravacao_de(cotacao)
    cotacao.gravado.to_h['gravacao'].to_i
  end

  # O lock curto, sem rede: relê a linha e grava se a gravação ainda é a `base`; senão marca o conflito. -> a cópia
  # gravada. Conflito e lock que não veio: o PDF baixado vai para a limpeza e sobe `INDISPONIVEL`.
  def escrever!(lida, base, plano, blob)
    travada = Autonomia::Agents::CotacaoDeAuto.find(lida.id)
    conflito = false
    travada.with_lock do
      conflito = gravacao_de(travada) != base
      travada.update!(conflito ? incerto(travada) : { gravado: proximo_gravado(base, plano), pdf: pdf_de(blob, base) })
    end
    conflito ? indisponivel!(lida, blob, 'conflito') : travada
  rescue *LOCK_NAO_VEIO
    indisponivel!(lida, blob, 'lock')
  end

  # A gravação sobe a cada PUT: é por ela que o cartão do PDF sabe se ainda é o do último plano gravado.
  def proximo_gravado(base, plano)
    { 'chave' => plano['chave'], 'selecao' => plano['selecao'], 'gravacao' => base + 1, 'gravado_em' => Time.current.iso8601 }
  end

  # Sem PDF novo, o `pdf` fica vazio: o de um plano anterior não vale mais.
  def pdf_de(blob, base)
    blob ? { 'blob_id' => blob.id, 'gravacao' => base + 1 } : {}
  end

  # O conflito: a gravação sobe sem plano (quem vier depois grava de novo) e nenhum PDF vale.
  def incerto(travada)
    { gravado: { 'gravacao' => gravacao_de(travada) + 1, 'incerto' => true, 'gravado_em' => Time.current.iso8601 }, pdf: {} }
  end

  # Rastreio (só ids e o rótulo) e a recusa como indisponível; o PDF baixado não vai a ninguém.
  def indisponivel!(lida, blob, motivo)
    descartar(blob)
    Rails.logger.warn("[autonomia][seguro_auto] gravacao_recusada conv=#{lida.conversation_id} cotacao=#{lida.id} motivo=#{motivo}")
    raise Cliente::Erro, Cliente::Codigos::INDISPONIVEL
  end

  # -> o `ActiveStorage::Blob` do PDF, ou nil quando o download, a linha ou a subida falharam (já registrado; a linha
  # que ficou vai para a limpeza).
  def guardar_pdf(cliente, lida)
    io = StringIO.new(cliente.pdf_da_cotacao(lida.quote_id))
    blob = ActiveStorage::Blob.build_after_unfurling(io: io, filename: Entrega::NOME_DO_ARQUIVO, content_type: 'application/pdf',
                                                     identify: false, metadata: marca)
    blob.save!
    blob.upload_without_unfurling(io)
    blob
  rescue *FALHAS_DO_PDF => e
    descartar(blob)
    pdf_nao_saiu(lida, e)
  end

  def descartar(blob)
    Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'gravacao_auto') if blob&.persisted?
  end

  def marca
    Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: Entrega::FINALIDADE)
  end

  # Rastreio do PDF que não saiu (não é recusa, R-P9): só ids, a classe e o código fechado do cliente. -> nil.
  def pdf_nao_saiu(lida, erro)
    codigo = erro.respond_to?(:codigo) ? erro.codigo : 'armazenamento'
    Rails.logger.warn("[autonomia][seguro_auto] pdf_nao_saiu conv=#{lida.conversation_id} cotacao=#{lida.id} " \
                      "classe=#{erro.class.name} codigo=#{codigo}")
    nil
  end
end
