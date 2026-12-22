# Lê as coberturas do PDF guardado num seguro e guarda nele (#4030). Roda em job, com OCR para o PDF escaneado. Quem marcou
# o PDF foi Carteira::Coberturas.pedir; aqui só se lê o arquivo pedido, se ele ainda é o do seguro e não tem resposta. Rodar
# de novo não paga outra leitura.
#
# O PDF É DESTE SEGURO? (`deste_seguro?`) A tela aceita qualquer PDF, e o de outra apólice guardado por engano faria o agente
# dizer a cobertura de outra pessoa ou de outro carro. Só vai ao modelo o PDF que traz as datas do seguro e o número da
# apólice ou o documento do dono.
#
# Fica com a lista vazia, para sempre: o PDF que não abre, o que não tem texto, o que não é deste seguro e o longo demais
# para a resposta. O agente passa a pergunta para a equipe. O que pode dar certo depois sobe para quem chama tentar de novo:
# a falha do modelo e a do OCR (Carteira::Leitor::Campos::Falhou) e o arquivo que ainda está subindo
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

    lidas = ler
    # O PDF pode ter sido trocado enquanto o modelo lia: a resposta é do outro.
    @apolice.with_lock { Carteira::Coberturas.gravar(@apolice, coberturas: lidas) if falta_ler? }
  end

  private

  def falta_ler?
    @apolice.pdf.attached? && [@apolice.pdf.blob_id, @apolice.coberturas_do_pdf].all?(@arquivo) && @apolice.coberturas.nil?
  end

  def ler
    @apolice.pdf.open { |arquivo| perguntar(arquivo.path) }
  rescue Carteira::Leitor::Paginas::Ilegivel, Carteira::Coberturas::Perguntar::Cortada => e
    vazia(e.class.name)
  end

  def perguntar(caminho)
    segurado = @apolice.company || @apolice.contact
    documento = @apolice.dono_documento || Relacionamentos::Documentos.new(@account).ler(segurado)&.valor
    paginas = Carteira::Leitor::Paginas.new(caminho, documento: documento, nome: segurado.name, ocr: true, maximo: PAGINAS, seguintes: true)
    escolhidas = paginas.escolhidas
    unless deste_seguro?(escolhidas, documento)
      raise Carteira::Leitor::Campos::Falhou, 'ocr' if paginas.ocr_falhou?

      return vazia('outro_pdf')
    end

    lidas = Carteira::Coberturas::Perguntar.new(account: @account, cliente: @cliente).call(escolhidas, documento: documento)
    inteiro?(paginas) ? lidas : lidas.merge('incompleta' => true)
  end

  # As datas junto do número: a apólice da renovação cita o número da anterior e começa no dia em que ela termina.
  def deste_seguro?(paginas, documento)
    ancora = Carteira::Leitor::Ancora.new(paginas)
    datas = [@apolice.inicio_vigencia, @apolice.fim_vigencia].compact
    datas.all? { |data| ancora.data(data.iso8601) } && (ancora.codigo(@apolice.numero) || ancora.documento(documento)).present?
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
