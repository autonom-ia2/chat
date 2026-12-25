# Lê as coberturas e o pagamento do PDF guardado num seguro e guarda nele (#4030, #4146). Roda em job, com OCR para o PDF
# escaneado. Quem marcou o PDF foi Carteira::Coberturas.pedir; aqui só se lê o arquivo pedido, se ele ainda é o do seguro e falta
# alguma resposta. Rodar de novo não paga outra leitura.
#
# SÃO DUAS PERGUNTAS PAGAS, cada uma guardada assim que chega: as coberturas primeiro, porque é com elas que se sabe que o PDF é
# deste seguro, e o pagamento depois. O seguro que já tinha as coberturas lidas paga só a do pagamento. Antes de cada uma, confere se
# ainda há quem use a resposta (Carteira::Coberturas.pode_ler?).
#
# O PDF É DESTE SEGURO? (`deste_seguro?`) A tela aceita qualquer PDF, e o de outra apólice guardado por engano faria o agente
# dizer a cobertura de outra pessoa ou de outro carro. São duas conferências:
# - antes de pagar: as datas do seguro e o número da apólice, ou o documento do dono, têm de estar escritos nele;
# - com a resposta (`mesma_apolice?`): o fim da vigência que o modelo leu é o do seguro, e o número também, quando o seguro
#   tem número. É o que separa os dois carros da mesma pessoa, com as mesmas datas, e a renovação, que cita o número antigo. A
#   data ou o número que o modelo leu e não está escrito no PDF é erro de leitura, e não outra apólice: sobe para tentar de novo.
#
# Quando não é, o que ele diz de diferente fica guardado para a corretora conferir (Carteira::Coberturas::Diferenca; #4066). É
# mais uma leitura paga, a dos dados (Carteira::Leitor::DoSeguro), uma vez só. O PDF que ela já conferiu não passa pelas duas
# conferências. O da mesma pessoa e do mesmo carro, só com o número ou as datas diferentes, também não (`mesmo_carro?`, #4184): o
# agente responde por ele, e a corretora acerta a diferença depois.
#
# A pessoa que disse "é a apólice" (`e_apolice`, #4222) já respondeu se o papel é uma: basta o dono do seguro estar escrito nele. O que
# tem o número de outro seguro da conta continua sem servir.
#
# O PDF É SÓ DELE? (`so_dele?`) O arquivo pode trazer a apólice de várias pessoas, e o agente manda o arquivo inteiro. Só com a
# confirmação guardada aqui (`so_dele`) ele sai: o modelo não viu outro segurado nas páginas que leu, e no arquivo inteiro, com o que
# está escaneado, não há CPF nem CNPJ que não esteja nas lidas. Sem a confirmação, nada se relê: quem manda o PDF é a equipe.
#
# Fica com a lista vazia o PDF que não abre, o que não tem texto, o que não é deste seguro e o longo demais para a resposta: o
# agente passa a pergunta para a equipe. Só é lido de novo se o PDF, o número, as datas ou o dono do seguro mudarem
# (Carteira::ComCoberturas). O que pode dar certo depois sobe para quem chama tentar de novo: a falha do modelo, contada
# quando pode ter sido cobrada, a do OCR (Carteira::Leitor::Campos::Falhou) e o arquivo que ainda está subindo
# (ActiveStorage::FileNotFoundError). Nada do PDF vai para log.
class Carteira::Coberturas::Ler
  # As coberturas ficam nas páginas depois da que traz o CPF: vão mais páginas que na leitura dos dados.
  PAGINAS = 12
  # Os motivos do leitor em que a IA falhou.
  FALHAS = %i[modelo_falhou ia_fora_do_ar].freeze
  # Do PDF que não se lê ou não é deste seguro, nada serve. Do longo demais para a resposta das coberturas, o pagamento ainda pode
  # ser lido.
  LONGA = { 'linhas' => [] }.freeze
  VAZIA = { **LONGA, 'pagamento' => {} }.freeze

  # arquivo: o id do PDF que foi pedido. cliente: troca o cliente do modelo (os specs).
  def initialize(apolice, arquivo, cliente: nil)
    @apolice = apolice
    @arquivo = arquivo
    @account = apolice.account
    @cliente = cliente
  end

  def call
    return unless Carteira::Coberturas.pode_ler?(@apolice) && falta_ler?

    @conferida_com = quem_e
    guardar_as_coberturas if !Carteira::Coberturas.lidas?(@apolice) || falta_ver_o_carro?
    guardar { pagamento } if falta_o_pagamento?
  end

  private

  # Continua sem se saber do carro: a folha da placa pode ser a que o OCR não leu. A nova tentativa só olha a placa, sem pagar de novo.
  def guardar_as_coberturas
    guardar { coberturas }
    raise Carteira::Leitor::Campos::Falhou, 'ocr' if falta_ver_o_carro?
  end

  def falta_ver_o_carro? = Carteira::Coberturas.falta_ver_o_carro?(@apolice)

  # A primeira pergunta demora: o link de quem ia usar a resposta pode ter acabado no meio.
  def falta_o_pagamento?
    o_mesmo? && Carteira::Coberturas.falta_o_pagamento?(@apolice) && Carteira::Coberturas.pode_ler?(@apolice)
  end

  def quem_e = @apolice.slice(*@apolice.quem_diz_que_e)

  def falta_ler?
    @apolice.pdf.attached? && [@apolice.pdf.blob_id, @apolice.coberturas_do_pdf].all?(@arquivo) && !Carteira::Coberturas.completa?(@apolice)
  end

  # Enquanto o modelo lia, o PDF pode ter sido trocado, ou o seguro corrigido: a resposta é do que havia antes.
  def o_mesmo? = falta_ler? && quem_e == @conferida_com

  # O bloco lê, fora do lock. O que já estava guardado (a marca de que a corretora conferiu o PDF, ou as coberturas) fica.
  def guardar
    lidas = yield
    @apolice.with_lock do
      Carteira::Coberturas.gravar(@apolice, coberturas: lidas.merge(o_que_fica), coberturas_falhas: 0) if o_mesmo?
    end
  rescue Carteira::Coberturas::Pergunta::FalhouPago
    Carteira::Coberturas.gravar(@apolice, coberturas_falhas: @apolice.coberturas_falhas.to_i + 1)
    raise
  end

  # Do PDF em que só agora se viu a placa, nada do que havia vale.
  def o_que_fica = falta_ver_o_carro? ? @apolice.coberturas.except(*VAZIA.keys, 'diferente') : @apolice.coberturas.to_h

  def coberturas
    return ver_o_carro if falta_ver_o_carro?
    return diferente('outro_pdf') unless deste_seguro?

    lidas = perguntar(Carteira::Coberturas::Perguntar)
    return diferente('outra_apolice', lidas) unless desta_apolice?(lidas)

    da_lista(lidas)
  rescue Carteira::Leitor::Paginas::Ilegivel => e
    vazia(e.class.name)
  rescue Carteira::Coberturas::Pergunta::Cortada => e
    vazia(e.class.name, LONGA)
  end

  def da_lista(lidas)
    inteiro? ? lidas.slice('linhas', 'incompleta') : lidas.slice('linhas').merge('incompleta' => true)
  end

  # O PDF em que nem as datas do seguro estão não é perguntado: as coberturas dele já tinham ficado vazias.
  def pagamento
    lido = perguntar(Carteira::Coberturas::Pagamento) if deste_seguro?
    return { 'pagamento' => {} } unless lido && desta_apolice?(lido)

    { 'pagamento' => do_que_foi_lido(lido), 'so_dele' => (true if so_dele?(lido)) }.compact
  rescue Carteira::Leitor::Paginas::Ilegivel, Carteira::Coberturas::Pergunta::Cortada => e
    vazia(e.class.name, { 'pagamento' => {} })
  end

  # A lista das parcelas pode continuar na página ao lado, que não foi lida: ficam os vencimentos, com o aviso de que pode faltar.
  def do_que_foi_lido(lido)
    primeira, ultima = lido['contadas']
    return lido['pagamento'] if primeira.nil? || ([primeira - 1, 1].max..[ultima + 1, paginas.total].min).all? { |numero| paginas.lida?(numero) }

    { **lido['pagamento'].except('quantidade'), 'incompleta' => true }
  end

  def perguntar(pergunta)
    pergunta.new(account: @account, cliente: @cliente).call(escolhidas, documento: documento_do_pdf)
  end

  def desta_apolice?(lidas)
    return true if mesma_apolice?(lidas, escolhidas)
    raise Carteira::Coberturas::Pergunta::FalhouPago, 'leitura_errada' if leitura_errada?(lidas, escolhidas)

    false
  end

  # Uma vez para as duas perguntas: no PDF escaneado, são até PAGINAS de OCR. O que depende do arquivo aberto é visto aqui.
  def paginas
    @paginas ||= @apolice.pdf.open { |arquivo| paginas_do(arquivo.path).tap(&:sem_documento_de_fora?) }
  end

  def escolhidas = paginas.escolhidas

  def paginas_do(caminho)
    Carteira::Leitor::Paginas.new(caminho, documento: documento, nome: segurado.name, ocr: true, maximo: PAGINAS, seguintes: true)
  end

  def segurado = @apolice.company || @apolice.contact

  def documento
    @documento ||= @apolice.dono_documento || Relacionamentos::Documentos.new(@account).ler(segurado)&.valor
  end

  # A corretora conferiu este PDF. -> a marca, ou nil.
  def conferido = @apolice.coberturas.to_h['conferido']

  # A diferença não muda de quem é o seguro nem qual é o carro (`diferente`).
  def vale_mesmo_diferente? = conferido.present? || @apolice.coberturas.to_h.dig('diferente', 'mesmo_carro') == true

  # A pessoa disse que é a apólice, e quem é o dono deste seguro está escrito no papel: o CPF ou o CNPJ; sem ele no cadastro, o nome.
  def e_a_apolice_do_dono?
    return false unless Carteira::Coberturas::EApolice.dita?(@apolice)

    ancora = Carteira::Leitor::Ancora.new(escolhidas)
    (documento ? ancora.documento(documento) : ancora.escrito(segurado.name)).present?
  end

  # O número que foi lido já é de outro seguro da conta. -> o aviso, ou nil.
  def aviso_do_numero(lidas)
    aviso = Carteira::Coberturas::Diferenca.new(@apolice, lidas.to_h.slice('numero', 'fim_vigencia')).call
    aviso if aviso.to_h['caso'] == Carteira::Coberturas::Diferenca::NUMERO
  end

  # O PDF conferido pode ter outro documento: com o do seguro, a IA ignoraria as páginas dele.
  def documento_do_pdf = (documento unless conferido.to_h['outro_documento'])

  def deste_seguro?
    return true if vale_mesmo_diferente? || escrito_nele? || e_a_apolice_do_dono?
    raise Carteira::Leitor::Campos::Falhou, 'ocr' if paginas.ocr_falhou?

    false
  end

  def escrito_nele?
    ancora = Carteira::Leitor::Ancora.new(escolhidas)
    datas = [@apolice.inicio_vigencia, @apolice.fim_vigencia].compact
    datas.all? { |data| ancora.data(data.iso8601) } && (ancora.codigo(@apolice.numero) || ancora.documento(documento)).present?
  end

  def mesma_apolice?(lidas, paginas)
    return true if vale_mesmo_diferente?
    return aviso_do_numero(lidas).nil? if e_a_apolice_do_dono?

    mesmo_fim?(lidas) && (mesmo_numero?(lidas) || (lidas['numero'].blank? && Carteira::Leitor::Ancora.new(paginas).codigo(@apolice.numero).present?))
  end

  def mesmo_fim?(lidas)
    lidas['fim_vigencia'] == @apolice.fim_vigencia.iso8601
  end

  def mesmo_numero?(lidas)
    @apolice.numero_chave.blank? || Carteira::Chave.numero(lidas['numero']) == @apolice.numero_chave
  end

  # O que o modelo leu diferente do seguro não está escrito no PDF: é erro dele, e não outra apólice. Vale ler de novo. Basta um
  # dos dois estar escrito e ser outro para a apólice ser outra.
  def leitura_errada?(lidas, paginas)
    ancora = Carteira::Leitor::Ancora.new(paginas)
    escritos = []
    escritos << ancora.data(lidas['fim_vigencia']) unless lidas['fim_vigencia'].blank? || mesmo_fim?(lidas)
    escritos << ancora.codigo(lidas['numero']) unless lidas['numero'].blank? || mesmo_numero?(lidas)
    escritos.any?(&:nil?) && escritos.none?
  end

  def so_dele?(lido) = lido['outros_segurados'] == false && paginas.sem_documento_de_fora?

  def inteiro?
    paginas.total == escolhidas.size && escolhidas.none? { |pagina| pagina.texto.length >= Carteira::Leitor::Paginas::MAXIMO_POR_PAGINA }
  end

  # A IA que falhou aqui sobe para tentar de novo, como na leitura das coberturas. O PDF que não dá para ler fica sem aviso. lidas: as
  # coberturas, quando já foram perguntadas.
  def diferente(motivo, lidas = nil)
    lido = Carteira::Leitor::DoSeguro.new(@apolice, cliente: @cliente).call
    # Em `outra_apolice`, a pergunta das coberturas já foi paga, e a nova tentativa paga de novo.
    pago = lido.motivo == :modelo_falhou || motivo == 'outra_apolice'
    raise (pago ? Carteira::Coberturas::Pergunta::FalhouPago : Carteira::Leitor::Campos::Falhou), 'diferenca' if FALHAS.include?(lido.motivo)

    aviso = aviso_de(lido, lidas)
    return vazia(motivo).merge({ 'diferente' => aviso }.compact) unless Carteira::Coberturas::Diferenca.da_mesma_pessoa?(aviso)

    return do_mesmo_carro(aviso, lidas) if mesmo_carro?

    vazia(motivo).merge(paginas.ocr_falhou? ? { 'diferente' => aviso } : de_outro_carro(aviso))
  end

  # Com a palavra da pessoa, o "não é uma apólice" da IA cai, e o número de outro seguro, já lido nas coberturas, continua avisado.
  def aviso_de(lido, lidas)
    aviso = Carteira::Coberturas::Diferenca.do_resultado(@apolice, lido)
    return aviso unless aviso.to_h['caso'] == Carteira::Coberturas::Diferenca::NAO_E_APOLICE && e_apolice?

    aviso_do_numero(lidas) if Carteira::Coberturas::EApolice.dita?(@apolice)
  end

  # Alguém disse que é, ou o papel traz o número, as datas e o segurado deste seguro (#4222).
  def e_apolice?
    Carteira::Coberturas::EApolice.dita?(@apolice) || Carteira::Leitor::DoCadastro.do_seguro(@apolice).campos(escolhidas).present?
  end

  # O aviso já estava guardado: só falta a placa, que não custa. A folha que o OCR não leu pode ser a que a tem.
  def ver_o_carro
    aviso = @apolice.coberturas['diferente']
    return do_mesmo_carro(aviso) if mesmo_carro?
    raise Carteira::Leitor::Campos::Falhou, 'ocr' if paginas.ocr_falhou?

    { **LONGA, **de_outro_carro(aviso) }
  rescue Carteira::Leitor::Paginas::Ilegivel => e
    vazia(e.class.name, { **LONGA, **de_outro_carro(aviso) })
  end

  def de_outro_carro(aviso) = { 'diferente' => aviso.merge('mesmo_carro' => false) }

  def mesmo_carro?
    ancora = Carteira::Leitor::Ancora.new(escolhidas)
    Carteira::BemSemPlaca.new(@apolice).placas.any? { |placa| ancora.com_a_placa?(placa) }
  end

  def do_mesmo_carro(aviso, lidas = nil)
    { **da_lista(lidas || perguntar(Carteira::Coberturas::Perguntar)), 'diferente' => aviso.merge('mesmo_carro' => true) }
  rescue Carteira::Coberturas::Pergunta::Cortada => e
    vazia(e.class.name, { **LONGA, 'diferente' => aviso.merge('mesmo_carro' => true) })
  end

  def vazia(motivo, resposta = VAZIA)
    Rails.logger.warn("[carteira][coberturas] account_id=#{@account.id} apolice=#{@apolice.id} sem_leitura #{motivo}")
    resposta
  end
end
