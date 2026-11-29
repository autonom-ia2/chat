# A GRAVAÇÃO ANUAL DE UM PLANO NA JUSTOS (#3273, T11): o PUT `coverages` com `policy_type: 'annual'` (o
# `Justos::Cliente#gravar_anual` recusa resposta que não volta anual) e, quando pedido, o PDF da cotação logo depois.
# Quem chama: `cotar_seguro_auto` e `escolher_plano_seguro_auto` (com PDF) e `gerar_proposta_seguro_auto` (sem PDF, antes
# do convert). Só anual: nenhum caminho daqui manda outro `policy_type`, e nenhum preço sai daqui (o preço é o do
# `POST /pricing`, guardado no plano).
#
# SOB O LOCK DE UMA CÓPIA LIDA DO BANCO (lição D4-31, R-P20): `lock!` em registro sujo levanta, então a cópia de quem
# chama nunca é travada. Dentro do lock do `gerar_proposta_seguro_auto` (que trava a mesma linha), o lock daqui é
# reentrante: a mesma transação, a mesma linha. Quem chama segue com a cópia devolvida (`:cotacao`).
#
# O PDF É BAIXADO DENTRO DO LOCK (~2 s): a Justos devolve o PDF do ÚLTIMO plano gravado na cotação, e o lock garante que
# nenhum outro PUT desta cotação entra entre o PUT e o download. O blob leva o nome achado pelo CPF (R-P18): vai com a
# finalidade da `EntregaDaCotacao`, e o que não virar mensagem é apagado pelo varredor em 30 min.
#
# FALHAS: erro do cliente no PUT SOBE (quem chama trata em `FalhasDoAuto`; nada foi gravado aqui). Erro no PDF (o
# `Justos::Cliente::Erro` do download, já com a rede traduzida, ou o armazenamento) não para a venda: `pdf: false`, o
# plano segue gravado e o log leva só ids, a classe e o código.
module Autonomia::Agents::Tools::Native::SeguroAuto::Gravacao
  Cliente = Autonomia::Seguradoras::Justos::Cliente
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  FALHAS_DO_PDF = [Cliente::Erro, ActiveStorage::Error].freeze

  module_function

  # -> { cotacao: a cópia gravada, gravado: true, pdf: true|false }. `chave_do_plano` tem de existir na cotação (quem
  # chama confere antes e recusa com `plano_auto_inexistente`): plano ausente aqui é erro de programação.
  def gravar!(cliente:, cotacao:, chave_do_plano:, com_pdf:)
    travada = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    pdf = false
    travada.with_lock do
      plano = travada.plano(chave_do_plano) || raise(ArgumentError, "plano inexistente na cotação: #{chave_do_plano}")
      cliente.gravar_anual(travada.quote_id, plano['selecao'])
      gravado = proximo_gravado(travada, plano)
      blob = com_pdf ? baixar_pdf(cliente, travada) : nil
      pdf = blob.present?
      travada.update!(gravado: gravado, **(pdf ? { pdf: { 'blob_id' => blob.id, 'gravacao' => gravado['gravacao'] } } : {}))
    end
    { cotacao: travada, gravado: true, pdf: pdf }
  end

  # A gravação sobe a cada PUT: é por ela que o cartão do PDF sabe se ainda é o do último plano gravado.
  def proximo_gravado(travada, plano)
    { 'chave' => plano['chave'], 'selecao' => plano['selecao'], 'gravacao' => travada.gravado.to_h['gravacao'].to_i + 1,
      'gravado_em' => Time.current.iso8601 }
  end

  # -> o `ActiveStorage::Blob` do PDF, ou nil quando o download ou o armazenamento falharam (já registrado).
  def baixar_pdf(cliente, travada)
    bytes = cliente.pdf_da_cotacao(travada.quote_id)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: Entrega::NOME_DO_ARQUIVO, content_type: 'application/pdf',
                                           identify: false, metadata: marca)
  rescue *FALHAS_DO_PDF => e
    pdf_nao_saiu(travada, e)
  end

  def marca
    Autonomia::Agents::Tools::EntregaDeArquivo.marca(run_id: nil, finalidade: Entrega::FINALIDADE)
  end

  # Rastreio do PDF que não saiu (não é recusa, R-P9): só ids, a classe e o código fechado do cliente. -> nil.
  def pdf_nao_saiu(travada, erro)
    codigo = erro.respond_to?(:codigo) ? erro.codigo : 'armazenamento'
    Rails.logger.warn("[autonomia][seguro_auto] pdf_nao_saiu conv=#{travada.conversation_id} cotacao=#{travada.id} " \
                      "classe=#{erro.class.name} codigo=#{codigo}")
    nil
  end
end
