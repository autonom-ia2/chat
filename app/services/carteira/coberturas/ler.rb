# Lê as coberturas do PDF guardado num seguro e guarda nele (#4030). Roda em job, com OCR para o PDF escaneado. Quem marcou
# o PDF foi Carteira::Coberturas.pedir; aqui só se lê o que está marcado e ainda não tem resposta, então rodar de novo não
# paga outra leitura.
#
# O PDF que não abre ou não tem texto fica com a lista vazia: ler de novo daria o mesmo. A falha da chamada ao modelo sobe
# (Carteira::Leitor::Campos::Falhou), e quem chama tenta de novo. Nada do PDF vai para log.
class Carteira::Coberturas::Ler
  # As coberturas ficam nas páginas depois da que traz o CPF: vão mais páginas que na leitura dos dados.
  PAGINAS = 12

  # cliente: troca o cliente do modelo (os specs); a trava da conta vale do mesmo jeito.
  def initialize(apolice, cliente: nil)
    @apolice = apolice
    @account = apolice.account
    @cliente = cliente
  end

  def call
    return unless Carteira::Coberturas.liberada?(@account) && falta_ler?

    arquivo = @apolice.pdf.blob_id
    lidas = ler
    @apolice.with_lock do
      # O PDF pode ter sido trocado enquanto o modelo lia: a resposta é do outro.
      next unless falta_ler? && @apolice.pdf.blob_id == arquivo

      @apolice.update_columns(coberturas: lidas) # rubocop:disable Rails/SkipsModelValidations
    end
  rescue Carteira::Leitor::Campos::SemIa
    # Sem a IA da conta não há leitura: a rotina pede de novo depois.
    Rails.logger.warn("[carteira][coberturas] account_id=#{@account.id} apolice=#{@apolice.id} sem_ia")
  end

  private

  def falta_ler?
    @apolice.pdf.attached? && @apolice.coberturas_do_pdf == @apolice.pdf.blob_id && @apolice.coberturas.nil?
  end

  def ler
    @apolice.pdf.open { |arquivo| perguntar(arquivo.path) }
  rescue Carteira::Leitor::Paginas::Ilegivel, ActiveStorage::FileNotFoundError => e
    Rails.logger.warn("[carteira][coberturas] account_id=#{@account.id} apolice=#{@apolice.id} nao_abriu #{e.class}")
    []
  end

  def perguntar(caminho)
    segurado = @apolice.company || @apolice.contact
    documento = @apolice.dono_documento || Relacionamentos::Documentos.new(@account).ler(segurado)&.valor
    paginas = Carteira::Leitor::Paginas.new(caminho, documento: documento, nome: segurado.name, ocr: true, maximo: PAGINAS, seguintes: true)
    return [] if paginas.escolhidas.empty?

    Carteira::Coberturas::Perguntar.new(account: @account, cliente: @cliente).call(paginas.escolhidas, documento: documento)
  end
end
