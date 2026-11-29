# A GRAVAÇÃO ANUAL DE UM PLANO NA JUSTOS (#3273, T11): o PUT `coverages` com `policy_type: 'annual'` (o
# `Justos::Cliente#gravar_anual` recusa resposta que não volta anual) e, quando pedido, o PDF da cotação logo depois.
# Quem chama: `cotar_seguro_auto` e `escolher_plano_seguro_auto` (com PDF) e `gerar_proposta_seguro_auto` (sem PDF, antes
# do convert). Só anual: nenhum caminho daqui manda outro `policy_type`, e nenhum preço sai daqui (o preço é o do
# `POST /pricing`, guardado no plano).
#
# A REDE FICA FORA DE TRANSAÇÃO (T11 correção 1, R-P20): o PUT, o download e a subida do arquivo rodam sem lock e sem
# transação aberta aqui. Quem chama também não pode estar numa transação (o `gerar_proposta_seguro_auto` grava ANTES do
# lock dele e confere, sob o lock, a gravação devolvida): chamada numa transação levanta `ArgumentError` antes de
# qualquer rede (correção 2; a transação das fixtures do rspec não conta, ela não é `joinable`). Depois da rede, um lock
# curto numa cópia lida do banco (lição D4-31: `lock!` em registro sujo levanta) relê a linha e só grava `gravado`/`pdf`
# se a gravação não mudou desde a leitura (compare-and-set).
#
# A RESERVA DE GRAVAÇÃO (T14 correção 2, `ReservaDaGravacao`): antes da rede, sob a `TravaDaProposta` (conversa +
# agente), a proposta deste carro impede o PUT e, sem ela, uma reserva curta (`gravado['gravando']`, com dono e hora) é
# commitada; a escrita a tira, e o `ensure` a solta em qualquer falha antes. Nenhum PUT sai com a proposta reservada ou em
# convert, a não ser o da própria proposta (`reserva_da_proposta`).
#
# POR QUE A GRAVAÇÃO: a Justos devolve o PDF do ÚLTIMO plano gravado na cotação. Se outro PUT desta cotação entrou entre
# a leitura e a escrita daqui (conflito), não há como saber qual plano ficou por último na Justos, nem de qual plano é o
# PDF baixado: a gravação sobe sem plano (`incerto`), o `pdf` fica vazio (nenhum cartão anterior sai, `EntregaDaCotacao`),
# o PDF baixado aqui é apagado e a escrita é recusada como indisponível (tentar de novo grava de novo). Gravação sem PDF
# novo também esvazia o `pdf`: o PDF de um plano anterior nunca fica valendo. A exceção (correção 2) é a gravação sem
# pedido de PDF (`com_pdf` falso, a proposta) do MESMO plano da base (chave e selecao iguais, sem `incerto`): o PDF da
# base é o mesmo documento e segue valendo, com a gravação nova (quem chama troca o cartão).
#
# O PDF EM DUAS FASES (`EntregaDeArquivo#gravar_blob`): a linha do blob é salva sozinha e só então o arquivo sobe; nenhum
# arquivo fica no armazenamento sem a linha. O blob leva o nome achado pelo CPF (R-P18): vai com a finalidade da
# `EntregaDaCotacao`, e o que não virar mensagem é apagado pelo varredor em 30 min; o de conflito é apagado na hora.
#
# FALHAS: erro do cliente no PUT SOBE (quem chama trata em `FalhasDoAuto`; nada foi gravado aqui). Erro no PDF (o
# `Justos::Cliente::Erro` do download, já com a rede traduzida, ou o `ActiveStorage::Error` do armazenamento) não para a
# venda: `pdf: false`, o plano segue gravado e o log leva só ids, a classe e o código. Erro de banco ao salvar a linha do
# blob SOBE (C9). Erro do SDK do armazenamento fora de `ActiveStorage::Error` também sobe (risco aceito: a linha fica
# para o varredor). O lock curto que não vem a tempo (`QueryCanceled`, `LockWaitTimeout`) é indisponível, como o
# conflito.
module Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Reserva = Autonomia::Agents::Tools::Native::SeguroAuto::ReservaDaGravacao
  Cliente = Autonomia::Seguradoras::Justos::Cliente
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  FALHAS_DO_PDF = [Cliente::Erro, ActiveStorage::Error].freeze
  LOCK_NAO_VEIO = [ActiveRecord::QueryCanceled, ActiveRecord::LockWaitTimeout].freeze

  module_function

  # -> { cotacao: a cópia gravada, gravado: true, pdf: true|false }. `pdf` diz se a cópia devolvida tem PDF da gravação
  # nova (baixado agora ou, sem `com_pdf`, o do mesmo plano). `chave_do_plano` tem de existir na cotação (quem chama
  # confere antes e recusa com `plano_auto_inexistente`): plano ausente aqui é erro de programação, como a chamada numa
  # transação. Conflito ou lock que não veio: `Justos::Cliente::Erro` com `INDISPONIVEL`.
  # `reserva_da_proposta`: a chave da reserva da proposta que pede este PUT (só o `gerar_proposta_seguro_auto`); sem
  # ela, a proposta deste carro impede o PUT (`ReservaDaGravacao::Impedida`, correção 2 da T14).
  def gravar!(cliente:, cotacao:, chave_do_plano:, com_pdf:, reserva_da_proposta: nil)
    raise ArgumentError, 'Gravacao.gravar! roda fora de transação (R-P20)' if ActiveRecord::Base.connection.current_transaction.joinable?

    plano = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id).plano(chave_do_plano) ||
            raise(ArgumentError, "plano inexistente na cotação: #{chave_do_plano}")
    dono = SecureRandom.uuid
    lida = Reserva.reservar!(cotacao, dono, reserva_da_proposta)
    gravar_reservada!(cliente, lida, plano, com_pdf, dono)
  end

  # A rede, com a reserva commitada. Qualquer falha antes da escrita (inclusive exceção que não é do cliente) solta a
  # reserva no `ensure`; a escrita a tira junto com a gravação nova.
  def gravar_reservada!(cliente, lida, plano, com_pdf, dono)
    reservada = { lida: lida, base: gravacao_de(lida), dono: dono }
    cliente.gravar_anual(lida.quote_id, plano['selecao'])
    blob = com_pdf ? guardar_pdf(cliente, lida) : nil
    gravada = escrever!(reservada, plano, blob, com_pdf)
    { cotacao: gravada, gravado: true, pdf: gravada.pdf.present? }
  ensure
    Reserva.soltar(lida, dono) unless gravada # `soltar` não levanta erro de banco: o erro original do PUT é o que sobe.
  end

  def gravacao_de(cotacao)
    cotacao.gravado.to_h['gravacao'].to_i
  end

  # O lock curto, sem rede, sob a `TravaDaProposta`: relê a linha e grava se a gravação ainda é a `base` e a reserva
  # ainda é deste dono; senão marca o conflito. A reserva deste dono sai com a escrita; a de outro fica. -> a cópia
  # gravada. Conflito e lock que não veio: o PDF baixado vai para a limpeza e sobe `INDISPONIVEL`. `reservada`: a cópia
  # lida na reserva, a gravação dela (`base`) e o dono da reserva.
  def escrever!(reservada, plano, blob, com_pdf)
    lida, base, dono = reservada.values_at(:lida, :base, :dono)
    conflito = false
    travada = SeguroAuto::TravaDaProposta.com_cotacao(lida) do |linha|
      conflito = gravacao_de(linha) != base || !Reserva.minha?(linha, dono)
      novo = conflito ? incerto(linha) : { gravado: proximo_gravado(base, plano), pdf: pdf_de(linha, base, plano, blob, com_pdf) }
      linha.update!(novo.merge(gravado: Reserva.sem_a_minha(novo[:gravado], linha, dono)))
      linha
    end
    conflito ? indisponivel!(lida, blob, 'conflito') : travada
  rescue *LOCK_NAO_VEIO
    indisponivel!(lida, blob, 'lock')
  end

  # A gravação sobe a cada PUT: é por ela que o cartão do PDF sabe se ainda é o do último plano gravado.
  def proximo_gravado(base, plano)
    { 'chave' => plano['chave'], 'selecao' => plano['selecao'], 'gravacao' => base + 1, 'gravado_em' => Time.current.iso8601 }
  end

  # O PDF da gravação nova: o baixado agora; sem pedido de PDF e com o mesmo plano da base, o PDF da base com a gravação
  # nova. Senão vazio: o de um plano anterior não vale mais.
  def pdf_de(travada, base, plano, blob, com_pdf)
    return { 'blob_id' => blob.id, 'gravacao' => base + 1 } if blob
    return {} if com_pdf || !mesmo_plano_com_pdf?(travada, base, plano)

    travada.pdf.to_h.merge('gravacao' => base + 1)
  end

  # A base gravou este mesmo plano (chave e selecao), sem conflito, e o PDF guardado é o dela.
  def mesmo_plano_com_pdf?(travada, base, plano)
    anterior = travada.gravado.to_h
    pdf = travada.pdf.to_h
    anterior['incerto'].blank? && anterior.values_at('chave', 'selecao') == plano.values_at('chave', 'selecao') &&
      pdf['gravacao'].to_i == base && pdf['blob_id'].present?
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

  # -> o `ActiveStorage::Blob` do PDF, ou nil quando o download ou a subida falharam (já registrado; a linha que ficou
  # vai para a limpeza). Erro de banco na linha sobe.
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
