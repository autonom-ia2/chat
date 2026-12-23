# Lê as coberturas do PDF guardado num seguro e guarda nele (#4030). Roda em job, com OCR para o PDF escaneado. Quem marcou
# o PDF foi Carteira::Coberturas.pedir; aqui só se lê o arquivo pedido, se ele ainda é o do seguro e não tem resposta. Rodar
# de novo não paga outra leitura.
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
# conferências.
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
  VAZIA = { 'linhas' => [] }.freeze

  # arquivo: o id do PDF que foi pedido. cliente: troca o cliente do modelo (os specs).
  def initialize(apolice, arquivo, cliente: nil)
    @apolice = apolice
    @arquivo = arquivo
    @account = apolice.account
    @cliente = cliente
  end

  def call
    return unless Carteira::Coberturas.liberada?(@account) && falta_ler?

    conferida_com = quem_e
    lidas = ler
    # Enquanto o modelo lia, o PDF pode ter sido trocado, ou o seguro corrigido: a resposta é do que havia antes.
    @apolice.with_lock do
      # O que havia era, no máximo, a marca de que a corretora conferiu o PDF: ela fica.
      Carteira::Coberturas.gravar(@apolice, coberturas: lidas.merge(@apolice.coberturas.to_h)) if falta_ler? && quem_e == conferida_com
    end
  end

  private

  def quem_e = @apolice.slice(*@apolice.quem_diz_que_e)

  def falta_ler?
    @apolice.pdf.attached? && [@apolice.pdf.blob_id, @apolice.coberturas_do_pdf].all?(@arquivo) && !Carteira::Coberturas.lidas?(@apolice)
  end

  def ler
    @apolice.pdf.open { |arquivo| perguntar(arquivo.path) }
  rescue Carteira::Leitor::Paginas::Ilegivel, Carteira::Coberturas::Perguntar::Cortada => e
    vazia(e.class.name)
  rescue Carteira::Coberturas::Perguntar::FalhouPago
    Carteira::Coberturas.gravar(@apolice, coberturas_falhas: @apolice.coberturas_falhas.to_i + 1)
    raise
  end

  def perguntar(caminho)
    paginas = paginas_do(caminho)
    escolhidas = paginas.escolhidas
    unless deste_seguro?(escolhidas)
      raise Carteira::Leitor::Campos::Falhou, 'ocr' if paginas.ocr_falhou?

      return diferente('outro_pdf')
    end

    lidas = Carteira::Coberturas::Perguntar.new(account: @account, cliente: @cliente).call(escolhidas, documento: documento_do_pdf)
    unless mesma_apolice?(lidas, escolhidas)
      raise Carteira::Coberturas::Perguntar::FalhouPago, 'leitura_errada' if leitura_errada?(lidas, escolhidas)

      return diferente('outra_apolice')
    end

    inteiro?(paginas) ? lidas.slice('linhas', 'incompleta') : lidas.slice('linhas').merge('incompleta' => true)
  end

  def paginas_do(caminho)
    Carteira::Leitor::Paginas.new(caminho, documento: documento, nome: segurado.name, ocr: true, maximo: PAGINAS, seguintes: true)
  end

  def segurado = @apolice.company || @apolice.contact

  def documento
    @documento ||= @apolice.dono_documento || Relacionamentos::Documentos.new(@account).ler(segurado)&.valor
  end

  # A corretora conferiu este PDF. -> a marca, ou nil.
  def conferido = @apolice.coberturas.to_h['conferido']

  # O PDF conferido pode ter outro documento: com o do seguro, a IA ignoraria as páginas dele.
  def documento_do_pdf = (documento unless conferido.to_h['outro_documento'])

  def deste_seguro?(paginas)
    return true if conferido

    ancora = Carteira::Leitor::Ancora.new(paginas)
    datas = [@apolice.inicio_vigencia, @apolice.fim_vigencia].compact
    datas.all? { |data| ancora.data(data.iso8601) } && (ancora.codigo(@apolice.numero) || ancora.documento(documento)).present?
  end

  def mesma_apolice?(lidas, paginas)
    return true if conferido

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

  def inteiro?(paginas)
    escolhidas = paginas.escolhidas
    paginas.total == escolhidas.size && escolhidas.none? { |pagina| pagina.texto.length >= Carteira::Leitor::Paginas::MAXIMO_POR_PAGINA }
  end

  # A IA que falhou aqui sobe para tentar de novo, como na leitura das coberturas. O PDF que não dá para ler fica sem aviso.
  def diferente(motivo)
    lido = Carteira::Leitor::DoSeguro.new(@apolice, cliente: @cliente).call
    # Em `outra_apolice`, a pergunta das coberturas já foi paga, e a nova tentativa paga de novo.
    pago = lido.motivo == :modelo_falhou || motivo == 'outra_apolice'
    raise (pago ? Carteira::Coberturas::Perguntar::FalhouPago : Carteira::Leitor::Campos::Falhou), 'diferenca' if FALHAS.include?(lido.motivo)

    vazia(motivo).merge({ 'diferente' => Carteira::Coberturas::Diferenca.do_resultado(@apolice, lido) }.compact)
  end

  def vazia(motivo)
    Rails.logger.warn("[carteira][coberturas] account_id=#{@account.id} apolice=#{@apolice.id} sem_leitura #{motivo}")
    VAZIA
  end
end
