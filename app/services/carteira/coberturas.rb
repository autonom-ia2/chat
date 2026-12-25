# As coberturas, as franquias e o pagamento de um seguro, lidos do PDF que está guardado nele (#4030, #4146). É o que deixa o agente
# responder "cobre vidro?" e "quando vence minha parcela?" pelo que está escrito na apólice. A leitura é paga: acontece uma vez por
# PDF, fora da conversa (Carteira::LerCoberturasJob), só com quem use a resposta: um agente da conta que responda sobre o seguro
# (Autonomia::Agents::OpcaoDoSeguro), ou o cliente com o link de "Meus seguros" (`pode_ler?`), com a leitura de PDF liberada e a IA
# configurada.
#
# - Carteira::Coberturas::Ler: confere que o PDF é deste seguro, lê e guarda;
# - Carteira::Coberturas::Perguntar: a pergunta das coberturas ao modelo e a conferência do que ele devolveu;
# - Carteira::Coberturas::Pagamento: o mesmo para as parcelas, a forma de pagamento e o corretor;
# - Carteira::Coberturas::Diferenca: o que o PDF diz de diferente do cadastro, para a corretora conferir (#4066);
# - Carteira::Coberturas::Procura: a pergunta do cliente que a lista não responde, no texto inteiro do PDF (#4184).
#
# O que a coluna `coberturas` guarda, sempre do PDF de agora:
# - `linhas` (e `incompleta`): o PDF foi lido. `linhas` vazia: não deu para usar;
# - `pagamento`: as parcelas, a forma e o corretor já foram lidos. Vazio: a apólice não diz, ou não deu para usar;
# - `so_dele`: o PDF não traz a apólice de mais ninguém, e pode ir para o cliente (Carteira::Coberturas::Ler);
# - `diferente`: o PDF está diferente do cadastro, e a corretora ainda não conferiu. Com `mesmo_carro` dentro dele, é da mesma pessoa e
#   do mesmo carro, e responde ao cliente enquanto ela não confere (#4184); sem isso, `linhas` fica vazia e ele não responde nada;
# - `conferido`: ela já conferiu (Carteira::Pdf::Conferencia, Carteira::Pdf::Aceitar), e o PDF vale para este seguro mesmo
#   diferente. Sem `linhas`, falta ler. A marca fica quando a leitura é pedida e quando ela termina.
#
# - `e_apolice`: a IA disse que este PDF não é uma apólice, e a pessoa disse que é (Carteira::Coberturas::EApolice; #4222).
#
# Quem pede: a rotina (Carteira::CoberturasPendentesJob), antes de o cliente perguntar, e, para o PDF que chegou agora, a consulta do
# agente (Carteira::SegurosParaOAgente) e a página "Meus seguros" (Carteira::MeusSeguros::Seguros).
module Carteira::Coberturas
  # O que o cliente pode estar esperando desta leitura.
  COBERTURA = 'cobertura'.freeze
  PARCELA = 'parcela'.freeze
  PDF = 'pdf'.freeze
  # O que só o texto inteiro responde (Carteira::TextoDoPdf).
  TEXTO = 'texto'.freeze
  ASSUNTOS = [COBERTURA, PARCELA, PDF, TEXTO].freeze
  # Por que o PDF não vai para o cliente (`motivo_do_pdf`): não há; ainda não foi lido; está diferente do cadastro; a leitura não
  # garante que é só dele; o mesmo arquivo está no seguro de outra pessoa.
  SEM_PDF = 'sem_pdf'.freeze
  PDF_NAO_LIDO = 'pdf_nao_lido'.freeze
  PDF_DIFERENTE = 'pdf_diferente'.freeze
  PDF_NAO_CONFIRMADO = 'pdf_nao_confirmado'.freeze
  PDF_DE_OUTRA_PESSOA = 'pdf_de_outra_pessoa'.freeze
  MOTIVOS_DO_PDF = [SEM_PDF, PDF_NAO_LIDO, PDF_DIFERENTE, PDF_NAO_CONFIRMADO, PDF_DE_OUTRA_PESSOA].freeze
  # A leitura que não terminou neste prazo se perdeu (ou a IA estava fora do ar) e pode ser pedida de novo. Depois de
  # INSISTE falhas que podem ter sido cobradas, só de mês em mês. A conta sem crédito e a IA fora do ar não contam: quando
  # voltam, os PDFs que ficaram para trás são lidos no dia seguinte.
  PERDIDA = 24.hours
  INSISTE = 3
  PERDIDA_DE_VEZ = 30.days
  # Com o cliente perguntando, a leitura que não terminou neste prazo é pedida de novo, e ele não espera mais do que isto.
  NA_HORA = 10.minutes

  module_function

  # A conta inteira pode ser lida, também pela rotina: há um agente que responde sobre o seguro.
  def liberada?(account)
    confere?(account) && Autonomia::Agents::OpcaoDoSeguro.em_uso?(account)
  end

  # A leitura paga deste seguro. Sem agente, só o de quem tem um link de "Meus seguros" que abre (#4145): é o cliente que usa.
  def pode_ler?(apolice)
    liberada?(apolice.account) || (confere?(apolice.account) && Carteira::LinkDosSeguros.que_valem.exists?(contact_id: apolice.contact_id))
  end

  # Conferir se o PDF que a corretora guarda é deste seguro, e de quem ele é. Vale antes de ela ligar o agente: o dono errado
  # guardado hoje entregaria o seguro a outra pessoa no dia em que ela ligar.
  def confere?(account)
    Autonomia::Agents::Tools::Native::SegurosDoCliente.ligada?(account) && Carteira::Leitor::Liberado.para?(account) &&
      Autonomia::Prospecting::AiCredential.new(account: account).configured?
  end

  # -> { 'linhas' => [...], 'incompleta' => true } do PDF que está no seguro agora; nil quando ele ainda não foi lido.
  def de(apolice)
    apolice.coberturas if lidas?(apolice) && apolice.pdf.attached? && apolice.coberturas_do_pdf == apolice.pdf.blob_id
  end

  def lidas?(apolice) = apolice.coberturas.to_h.key?('linhas')

  # -> { 'parcelas', 'quantidade', 'valor_de_cada_centavos', 'forma', 'corretor', 'incompleta' } do PDF de agora, sem o que ele não
  # diz; nil quando o pagamento ainda não foi lido.
  def pagamento_de(apolice)
    lidas = de(apolice)
    lidas && (lidas['pagamento'] || ({} if parado?(lidas)))
  end

  # O pagamento sem o corretor, que não é resposta para o cliente. Vazio: a apólice não diz as parcelas.
  def parcelas_de(apolice) = pagamento_de(apolice)&.except('corretor')

  # Já dá para responder deste assunto pelo PDF de agora, nem que seja para dizer que a apólice não diz?
  def pronta?(apolice, assunto)
    return false if de(apolice).blank?
    # O arquivo que espera a corretora não sai, seja qual for o carro.
    return parado?(de(apolice)) || completa?(apolice) if assunto == PDF

    !falta_ver_o_carro?(apolice) && responde_ja?(apolice, assunto)
  end

  def responde_ja?(apolice, assunto)
    case assunto
    when COBERTURA then true
    when TEXTO then parado?(de(apolice)) || Carteira::TextoDoPdf.tem?(apolice)
    else completa?(apolice)
    end
  end
  private_class_method :responde_ja?

  # A apólice responde deste assunto.
  def serve?(apolice, assunto)
    case assunto
    when COBERTURA then de(apolice).to_h['linhas'].present?
    when PARCELA then parcelas_de(apolice).present?
    when TEXTO then de(apolice).present? && !parado?(de(apolice)) && Carteira::TextoDoPdf.serve?(apolice)
    else pdf_reconhecido?(apolice)
    end
  end

  # O PDF que espera a corretora conferir e pode ser de outra pessoa ou de outro carro: nada dele responde ao cliente. lidas: o que a
  # coluna guarda.
  def parado?(lidas) = lidas.to_h.key?('diferente') && lidas['diferente'].to_h['mesmo_carro'] != true

  # O aviso é da mesma pessoa, e ninguém olhou ainda se a placa está no PDF: o que o anexar guardou, ou o de antes da #4184. Vale ler, uma
  # vez, quando o cliente pergunta (Carteira::Coberturas::Ler).
  def falta_ver_o_carro?(apolice)
    aviso = apolice.coberturas.to_h['diferente']
    Carteira::Coberturas::Diferenca.da_mesma_pessoa?(aviso) && !aviso.key?('mesmo_carro')
  end

  # O PDF foi lido, é deste seguro, até onde se sabe, e o texto dele pode responder.
  def pode_procurar?(apolice) = de(apolice).present? && !parado?(apolice.coberturas) && liberada?(apolice.account)

  # A leitura garantiu que o PDF é deste seguro? A lista vazia, sozinha, não diz.
  def confirmado?(apolice)
    lidas = de(apolice).to_h
    lidas.key?('conferido') || lidas['so_dele'] == true || lidas.dig('diferente', 'mesmo_carro') == true ||
      lidas.values_at('linhas', 'pagamento').any?(&:present?)
  end

  def falta_o_pagamento?(apolice) = !apolice.coberturas.to_h.key?('pagamento') && !parado?(apolice.coberturas)

  def so_falta_o_pagamento?(apolice) = lidas?(apolice) && falta_o_pagamento?(apolice)

  # Não falta perguntar nada deste PDF.
  def completa?(apolice) = lidas?(apolice) && !falta_o_pagamento?(apolice) && !falta_ver_o_carro?(apolice)

  # O PDF foi lido, e o texto inteiro dele ainda não foi guardado (#4184).
  def falta_o_texto?(apolice)
    completa?(apolice) && de(apolice).present? && !parado?(apolice.coberturas) && !Carteira::TextoDoPdf.tem?(apolice)
  end

  def falta_algo?(apolice) = !completa?(apolice) || falta_o_texto?(apolice)

  # O PDF guardado pode ir para o cliente: a leitura confirmou que é deste seguro e que não traz a apólice de mais ninguém (`so_dele`,
  # em Carteira::Coberturas::Ler). O arquivo único com a apólice de várias pessoas levaria os dados de uma para a outra, e na dúvida
  # quem manda é a equipe.
  def pdf_reconhecido?(apolice) = motivo_do_pdf(apolice).nil?

  # Por que ele não vai, para a equipe resolver: um de MOTIVOS_DO_PDF. nil: pode ir.
  def motivo_do_pdf(apolice)
    return SEM_PDF unless apolice.pdf.attached?

    lidas = de(apolice).to_h
    return PDF_DIFERENTE if lidas.key?('diferente')
    return (lidas.key?('pagamento') ? PDF_NAO_CONFIRMADO : PDF_NAO_LIDO) unless lidas['so_dele'] == true

    PDF_DE_OUTRA_PESSOA if tambem_de_outra_pessoa?(apolice)
  end

  # O mesmo arquivo está guardado no seguro de outro CPF ou CNPJ desta conta, ou no de outra ficha sem documento, que pode ser outra
  # pessoa. Não depende da leitura; só para o seguro com PDF. Falso não prova que o PDF é dele: quem confirma isso é `pdf_reconhecido?`.
  def tambem_de_outra_pessoa?(apolice)
    da_conta = Carteira::Apolice.where(account_id: apolice.account_id)
    dos_outros = da_conta.where.not(dono_documento: apolice.dono_documento)
                         .or(da_conta.where(dono_documento: nil).where.not(contact_id: apolice.contact_id))
    ActiveStorage::Attachment.joins(:blob).exists?(record_type: Carteira::Apolice.name, name: 'pdf', record_id: dos_outros.select(:id),
                                                   active_storage_blobs: { checksum: apolice.pdf.blob.checksum })
  end

  # As colunas do PDF que espera a corretora conferir. aviso: o de Carteira::Coberturas::Diferenca. lidas: o que já foi lido dele.
  def a_conferir(arquivo, aviso, lidas = {})
    { coberturas: { 'linhas' => [], **lidas, 'diferente' => aviso }, coberturas_do_pdf: arquivo }
  end

  # As colunas do PDF que ela conferiu: falta ler, e a leitura pode ser pedida já.
  def conferido(arquivo, marca)
    { coberturas: { 'conferido' => marca }, coberturas_do_pdf: arquivo, coberturas_pedidas_em: nil, coberturas_falhas: 0 }
  end

  # Põe a leitura na fila, uma vez por PDF. -> true quando pôs. `agora`: o cliente está perguntando, e a leitura passa na
  # frente das da rotina.
  def pedir(apolice, agora: false)
    return false unless apolice.pdf.attached? && pode_ler?(apolice)

    prazo, fila = agora ? [NA_HORA, AgentToolsQueue::LEITURAS_AGORA] : [PERDIDA, AgentToolsQueue::LEITURAS]
    pediu = apolice.with_lock { marcar(apolice, prazo) }
    na_frente = agora && na_frente?(apolice)
    enfileirar(apolice, fila) if pediu || na_frente
    pediu
  end

  # A corretora abriu o seguro que tem as coberturas lidas e o pagamento não (#4146): é aí que ele é lido, uma vez por PDF. A leitura
  # que falhou espera o prazo da rotina (PERDIDA): a gaveta pergunta de novo enquanto está aberta, e cada pergunta não pode ser outro
  # pedido. Do seguro que já acabou, nada se lê: a leitura é paga.
  def pedir_o_pagamento(apolice)
    return unless so_falta_o_pagamento?(apolice) && apolice.pdf.attached? && liberada?(apolice.account)
    return if apolice.cancelado_em || apolice.fim_vigencia < Carteira::Selo.hoje(apolice.account)

    enfileirar(apolice, AgentToolsQueue::LEITURAS_AGORA) if apolice.with_lock { marcar(apolice, PERDIDA) }
  end

  def enfileirar(apolice, fila)
    Carteira::LerCoberturasJob.set(queue: fila).perform_later(apolice.id, apolice.coberturas_do_pdf, apolice.coberturas_pedidas_em.to_i)
  end
  private_class_method :enfileirar

  # Com o cliente perguntando, a leitura que a rotina já tinha pedido também passa na frente, uma vez por pedido. As duas não leem
  # ao mesmo tempo (Carteira::LerCoberturasJob), e a que chega depois encontra tudo lido.
  def na_frente?(apolice)
    return false unless lendo?(apolice) && apolice.coberturas_falhas.to_i < INSISTE

    chave = "carteira:coberturas:agora:#{apolice.id}:#{apolice.coberturas_pedidas_em.to_i}"
    Redis::Alfred.set(chave, 1, nx: true, ex: NA_HORA.to_i).present?
  end
  private_class_method :na_frente?

  # Pedida há pouco e ainda sem resposta: dá para dizer ao cliente que ela já vem.
  def lendo?(apolice)
    apolice.pdf.attached? && falta_algo?(apolice) && apolice.coberturas_do_pdf == apolice.pdf.blob_id &&
      apolice.coberturas_pedidas_em&.after?(NA_HORA.ago) == true && !desistiu?(apolice) && pode_ler?(apolice)
  end

  # As tentativas deste pedido acabaram (Carteira::LerCoberturasJob): ninguém mais espera por ele, e o cliente que perguntar agora
  # abre outro.
  def desistiu!(apolice)
    Redis::Alfred.set(chave_da_desistencia(apolice), 1, ex: PERDIDA.to_i)
  end

  def desistiu?(apolice) = Redis::Alfred.exists?(chave_da_desistencia(apolice))

  def chave_da_desistencia(apolice) = "carteira:coberturas:desistiu:#{apolice.id}:#{apolice.coberturas_pedidas_em.to_i}"
  private_class_method :chave_da_desistencia

  # O PDF saiu do seguro: o que foi lido dele sai junto.
  def esquecer(apolice)
    gravar(apolice, coberturas: nil, coberturas_do_pdf: nil, coberturas_pedidas_em: nil, coberturas_falhas: nil)
  end

  # `update_columns`: não é mudança do seguro, e não pode esbarrar na validação de um campo antigo.
  def gravar(apolice, **colunas)
    apolice.update_columns(colunas) # rubocop:disable Rails/SkipsModelValidations
  end

  def marcar(apolice, prazo)
    arquivo = apolice.pdf.blob_id
    mesmo = apolice.coberturas_do_pdf == arquivo
    return false if arquivo.nil? || (mesmo && !perdida?(apolice, prazo))

    # Do mesmo PDF fica o que já se sabe: a marca de que a corretora o conferiu, e as coberturas quando só falta o pagamento.
    gravar(apolice, coberturas: (apolice.coberturas if mesmo), coberturas_do_pdf: arquivo, coberturas_pedidas_em: Time.current,
                    coberturas_falhas: mesmo ? apolice.coberturas_falhas.to_i : 0)
  end
  private_class_method :marcar

  # O texto que falta só é pedido com o cliente perguntando.
  def perdida?(apolice, prazo)
    return false unless prazo == NA_HORA ? falta_algo?(apolice) : !completa?(apolice)
    return true if apolice.coberturas_pedidas_em.nil?
    return apolice.coberturas_pedidas_em < PERDIDA_DE_VEZ.ago if apolice.coberturas_falhas.to_i >= INSISTE

    apolice.coberturas_pedidas_em < prazo.ago || (prazo == NA_HORA && desistiu?(apolice))
  end
  private_class_method :perdida?
end
