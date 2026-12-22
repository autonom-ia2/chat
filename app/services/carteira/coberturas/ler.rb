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
# Fica com a lista vazia o PDF que não abre, o que não tem texto, o que não é deste seguro e o longo demais para a resposta: o
# agente passa a pergunta para a equipe. Só é lido de novo se o PDF, o número, as datas ou o dono do seguro mudarem
# (Carteira::ComCoberturas). O que pode dar certo depois sobe para quem chama tentar de novo: a falha do modelo, contada
# quando pode ter sido cobrada, a do OCR (Carteira::Leitor::Campos::Falhou) e o arquivo que ainda está subindo
# (ActiveStorage::FileNotFoundError). Nada do PDF vai para log.
class Carteira::Coberturas::Ler
  # As coberturas ficam nas páginas depois da que traz o CPF: vão mais páginas que na leitura dos dados.
  PAGINAS = 12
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
    @apolice.with_lock { Carteira::Coberturas.gravar(@apolice, coberturas: lidas) if falta_ler? && quem_e == conferida_com }
  end

  private

  def quem_e = @apolice.slice(*Carteira::ComCoberturas::QUEM_E)

  def falta_ler?
    @apolice.pdf.attached? && [@apolice.pdf.blob_id, @apolice.coberturas_do_pdf].all?(@arquivo) && @apolice.coberturas.nil?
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

      return vazia('outro_pdf')
    end

    lidas = Carteira::Coberturas::Perguntar.new(account: @account, cliente: @cliente).call(escolhidas, documento: documento)
    unless mesma_apolice?(lidas, escolhidas)
      raise Carteira::Coberturas::Perguntar::FalhouPago, 'leitura_errada' if leitura_errada?(lidas, escolhidas)

      return vazia('outra_apolice')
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

  def deste_seguro?(paginas)
    ancora = Carteira::Leitor::Ancora.new(paginas)
    datas = [@apolice.inicio_vigencia, @apolice.fim_vigencia].compact
    datas.all? { |data| ancora.data(data.iso8601) } && (ancora.codigo(@apolice.numero) || ancora.documento(documento)).present?
  end

  def mesma_apolice?(lidas, paginas)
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

  def vazia(motivo)
    Rails.logger.warn("[carteira][coberturas] account_id=#{@account.id} apolice=#{@apolice.id} sem_leitura #{motivo}")
    VAZIA
  end
end
